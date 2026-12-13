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

  `seen/3` is a cast: the agent's call never waits on this process, and a slow presence update
  never slows an edit.
  """
  use GenServer

  alias MishkaCmsBuilder.Presence

  @default_idle :timer.minutes(2)

  @doc false
  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc """
  The agent `name`, working as `actor`, was just seen on the document `record_key`
  (`MishkaCmsBuilder.Presence.record/2`). Tracks it there on the first call and keeps it another
  `idle` on every call after.
  """
  @spec seen(String.t(), String.t(), map()) :: :ok
  def seen(record_key, name, actor) when is_binary(record_key) and is_binary(name),
    do: GenServer.cast(__MODULE__, {:seen, record_key, Presence.agent_entry(name, actor)})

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

  defp track(%{seen: seen} = state, key, _record_key, _entry) when is_map_key(seen, key),
    do: state

  defp track(state, _key, record_key, entry) do
    Presence.track_agent(self(), record_key, entry)
    state
  end

  defp start_timer(%{seen: seen, idle: idle} = state, key) do
    ref = make_ref()
    timer = Process.send_after(self(), {:idle, key, ref}, idle)
    %{state | seen: Map.put(seen, key, %{ref: ref, timer: timer})}
  end

  defp idle, do: Application.get_env(:mishka_cms_builder, :agent_presence_idle, @default_idle)
end
