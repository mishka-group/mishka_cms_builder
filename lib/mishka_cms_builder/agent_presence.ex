# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.AgentPresence do
  @moduledoc """
  Keeps an agent in `MishkaCmsBuilder.Presence` on the document it works on, so everyone with the
  document open sees it beside the people: its own avatar in the top bar, and a line in the
  Assistant tab's list of who is connected.

  An agent has no page open. Each of its calls is a request that ends, and a presence tracked by
  that request would leave with it. So this one process tracks it instead, for as long as the
  agent keeps calling: every call resets a timer, and the agent leaves when `idle` passes with no
  call (`config :mishka_cms_builder, :agent_presence_idle`, in milliseconds, two minutes by
  default).

  `seen/4` and `did/5` are casts: the agent's call never waits on this process, and a slow
  presence update never slows an edit.

  ## What it is doing

  `did/5` puts the agent's last change on its entry, `last: %{label, at}`, with the label the
  change is named by in History, and `via` says which MCP it came through. A change of either is a
  `Phoenix.Presence` update, which reaches everyone with the document open as the presence diff
  they already follow, so the editor's activity line (`MishkaCmsBuilderWeb.Live.PageAgents`) needs
  no topic of its own.
  """
  use GenServer

  alias MishkaCmsBuilder.Presence

  @default_idle :timer.minutes(2)

  @doc false
  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc """
  The agent `name`, working as `actor` through the MCP `via` (`nil` for none), was just seen on
  the document `record_key` (`MishkaCmsBuilder.Presence.record/2`). Tracks it there on the first
  call and keeps it another `idle` on every call after.
  """
  @spec seen(String.t(), String.t(), map(), String.t() | nil) :: :ok
  def seen(record_key, name, actor, via \\ nil) when is_binary(record_key) and is_binary(name),
    do: GenServer.cast(__MODULE__, {:seen, record_key, Presence.agent_entry(name, actor, via)})

  @doc """
  The agent made a change on `record_key`, named `label` (the History row's label): kept on its
  entry as `last`, with the time, as `seen/4` keeps the agent.
  """
  @spec did(String.t(), String.t(), map(), String.t() | nil, String.t()) :: :ok
  def did(record_key, name, actor, via, label)
      when is_binary(record_key) and is_binary(name) and is_binary(label) do
    entry =
      name
      |> Presence.agent_entry(actor, via)
      |> Map.put(:last, %{label: label, at: DateTime.utc_now()})

    GenServer.cast(__MODULE__, {:seen, record_key, entry})
  end

  @impl true
  def init(opts),
    do: {:ok, %{idle: Keyword.get(opts, :idle, idle()), seen: %{}}}

  @impl true
  def handle_cast({:seen, record_key, entry}, state) do
    key = {record_key, entry.id}

    new_state =
      state
      |> forget_timer(key)
      |> track(key, record_key, entry)
      |> start_timer(key)

    {:noreply, new_state}
  end

  @impl true
  def handle_info({:idle, key, ref}, %{seen: seen} = state) do
    case Map.get(seen, key) do
      %{ref: ^ref} ->
        {record_key, id} = key
        Presence.leave(self(), record_key, id)
        {:noreply, %{state | seen: Map.delete(seen, key)}}

      _newer ->
        {:noreply, state}
    end
  end

  defp forget_timer(%{seen: seen} = state, key) do
    case Map.get(seen, key) do
      %{timer: timer} -> Process.cancel_timer(timer)
      nil -> :ok
    end

    state
  end

  # THE FIRST CALL TRACKS, a later one that brings news updates: a new `via` or a new `last`. A
  # read (no `last`) keeps the change the entry already shows, and one with nothing new sends
  # nobody anything.
  defp track(%{seen: seen} = state, key, record_key, entry) do
    case Map.get(seen, key) do
      nil ->
        Presence.track_agent(self(), record_key, entry)
        put_entry(state, key, entry)

      %{entry: kept} ->
        updated(state, key, record_key, kept, %{entry | last: entry.last || kept.last})
    end
  end

  defp updated(state, _key, _record_key, kept, %{via: via, last: last})
       when kept.via == via and kept.last == last,
       do: state

  defp updated(state, key, record_key, kept, entry) do
    news = %{entry | at: kept.at}
    Presence.update_agent(self(), record_key, news)
    put_entry(state, key, news)
  end

  defp put_entry(%{seen: seen} = state, key, entry),
    do: %{state | seen: Map.update(seen, key, %{entry: entry}, &Map.put(&1, :entry, entry))}

  defp start_timer(%{seen: seen, idle: idle} = state, key) do
    ref = make_ref()
    timer = Process.send_after(self(), {:idle, key, ref}, idle)
    %{state | seen: Map.update!(seen, key, &Map.merge(&1, %{ref: ref, timer: timer}))}
  end

  defp idle, do: Application.get_env(:mishka_cms_builder, :agent_presence_idle, @default_idle)
end
