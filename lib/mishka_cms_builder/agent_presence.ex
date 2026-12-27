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

  `seen/5` and `did/6` are casts: the agent's call never waits on this process, and a slow
  presence update never slows an edit.

  ## What it is doing

  `did/6` puts the agent's last change on its entry, `last: %{label, entry, at}`, with the label
  the change is named by in History and the id of its History row (`nil` when it has none), and `via` says which MCP it came through. A change of either is a
  `Phoenix.Presence` update, which reaches everyone with the document open as the presence diff
  they already follow, so the editor's activity line (`MishkaCmsBuilderWeb.Live.PageAgents`) needs
  no topic of its own. A read changes nothing but `busy_at`, the time of the last call, which is
  sent on at most every `busy_every/0` so the line can say the agent is working while it reads.

  ## Taken away at once

  `forget_client/1` takes every entry of one key or sign-in off every document now, such as when
  the key is revoked: nobody waits for `idle` to see it go.
  """
  use GenServer

  alias MishkaCmsBuilder.Presence

  @default_idle :timer.minutes(2)
  @busy_every 3_000

  @doc false
  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc """
  The agent `name`, working as `actor` through the MCP `via` (`nil` for none), was just seen on
  the document `record_key` (`MishkaCmsBuilder.Presence.record/2`). Tracks it there on the first
  call and keeps it another `idle` on every call after.
  """
  @spec seen(String.t(), String.t(), map(), String.t() | nil, map()) :: :ok
  def seen(record_key, name, actor, via \\ nil, client \\ %{})
      when is_binary(record_key) and is_binary(name),
      do:
        GenServer.cast(
          __MODULE__,
          {:seen, record_key, Presence.agent_entry(name, actor, via, client)}
        )

  @doc """
  The agent made a change on `record_key`: kept on its entry as `last`, with the time, as `seen/5`
  keeps the agent. `change` is the History row's label, or `%{label: label, entry: id}` with the id
  of that History row (of its step, for an editor kind), which the editor's Recent line opens.
  """
  @spec did(
          String.t(),
          String.t(),
          map(),
          String.t() | nil,
          String.t() | %{required(:label) => String.t(), optional(:entry) => String.t() | nil},
          map()
        ) :: :ok
  def did(record_key, name, actor, via, change, client \\ %{})

  def did(record_key, name, actor, via, label, client) when is_binary(label),
    do: did(record_key, name, actor, via, %{label: label}, client)

  def did(record_key, name, actor, via, %{label: label} = change, client)
      when is_binary(record_key) and is_binary(name) and is_binary(label) do
    entry =
      name
      |> Presence.agent_entry(actor, via, client)
      |> Map.put(:last, %{label: label, entry: change[:entry], at: DateTime.utc_now()})

    GenServer.cast(__MODULE__, {:seen, record_key, entry})
  end

  @doc """
  Takes every entry of the key or sign-in `client_id` (`MishkaCmsBuilder.Presence.agent_entry/4`'s
  `client_id`) off every document at once.
  """
  @spec forget_client(String.t()) :: :ok
  def forget_client(client_id) when is_binary(client_id),
    do: GenServer.cast(__MODULE__, {:forget_client, client_id})

  @doc "How often at most a read's `busy_at` is sent on, in milliseconds."
  @spec busy_every() :: pos_integer()
  def busy_every, do: @busy_every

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

  def handle_cast({:forget_client, client_id}, %{seen: seen} = state) do
    gone = for {key, %{entry: %{client_id: ^client_id}}} <- seen, do: key

    Enum.each(gone, fn {record_key, id} = key ->
      seen |> Map.fetch!(key) |> Map.get(:timer) |> cancel()
      Presence.leave(self(), record_key, id)
    end)

    {:noreply, %{state | seen: Map.drop(seen, gone)}}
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

  defp cancel(nil), do: :ok
  defp cancel(timer), do: Process.cancel_timer(timer)

  defp forget_timer(%{seen: seen} = state, key) do
    case Map.get(seen, key) do
      %{timer: timer} -> Process.cancel_timer(timer)
      nil -> :ok
    end

    state
  end

  # THE FIRST CALL TRACKS, a later one that brings news updates: a new `via` or a new `last`. A
  # read (no `last`) keeps the change the entry already shows, and one with nothing new sends
  # nobody anything, unless its `busy_at` is `busy_every/0` newer than the one sent.
  defp track(%{seen: seen} = state, key, record_key, entry) do
    case Map.get(seen, key) do
      nil ->
        Presence.track_agent(self(), record_key, entry)
        put_entry(state, key, entry)

      %{entry: kept} ->
        updated(state, key, record_key, kept, %{entry | last: entry.last || kept.last})
    end
  end

  defp updated(state, key, record_key, kept, %{via: via, last: last} = entry)
       when kept.via == via and kept.last == last do
    case DateTime.diff(entry.busy_at, kept.busy_at, :millisecond) >= @busy_every do
      true -> sent(state, key, record_key, kept, entry)
      false -> state
    end
  end

  defp updated(state, key, record_key, kept, entry), do: sent(state, key, record_key, kept, entry)

  defp sent(state, key, record_key, kept, entry) do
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
