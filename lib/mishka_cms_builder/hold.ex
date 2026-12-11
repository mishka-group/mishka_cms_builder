# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Hold do
  @moduledoc """
  Who holds a record a `:single` editor kind edits (`MishkaCmsCore.Builder.Kind`, `editing
  :single`): one admin edits it, everyone else who has it open watches.

  The hold is the holder's editor process, registered under the record in a unique `Registry`
  (this module's name) with `%{actor_id:, token:}` as its value: who holds it, and the session a
  watcher follows to see the holder's changes as they are made. Nothing else keeps it: the hold
  goes when that process ends, or when it lets go. Asking who holds a record is a local read
  (`Registry.lookup/2`), claiming is one register call; neither goes through a process of ours.

  Every change is broadcast on the record's topic (`topic/2`) as `{:builder_hold, summary}` and
  announced on `builder:hold:after_change` (`MishkaCmsCore.Builder.Events.hold_changed/1`), with
  `reason` one of `:claimed`, `:expired` (the holder was idle for the kind's `hold_idle`) or
  `:released` (the holder left or let go). A watcher's editor monitors the holder's process too,
  so a holder that ends without a word still frees the record.

  The registry is the node's own: on several nodes each node has its holder.
  """

  alias MishkaCmsCore.Builder.Events

  @typedoc "What a hold change says: the record, who holds it now and who did before."
  @type summary :: %{
          section: String.t(),
          resource_id: String.t() | nil,
          site_id: String.t() | nil,
          holder_id: String.t() | nil,
          previous_id: String.t() | nil,
          reason: :claimed | :expired | :released
        }

  @doc "The child spec of the hold registry, for the builder's application."
  @spec child_spec(term()) :: Supervisor.child_spec()
  def child_spec(_arg), do: Registry.child_spec(keys: :unique, name: __MODULE__)

  @doc "The PubSub topic a record's hold changes are broadcast on."
  @spec topic(String.t(), String.t() | nil) :: String.t()
  def topic(section, resource_id), do: "builder:hold:#{section}:#{resource_id}"

  @typedoc """
  Who holds a record, the session they edit it in and, when the page says so, since when (Unix
  seconds), which "Who has this draft open" shows.
  """
  @type holder :: %{
          required(:actor_id) => String.t() | nil,
          required(:token) => String.t(),
          optional(:since) => integer()
        }

  @doc "Who holds the record: `{pid, holder}`, or `nil`."
  @spec holder(String.t(), String.t() | nil) :: {pid(), holder()} | nil
  def holder(section, resource_id) do
    case Registry.lookup(__MODULE__, {section, resource_id}) do
      [{pid, holder}] -> {pid, holder}
      [] -> nil
    end
  end

  @doc """
  The calling process takes the record for `holder` when nobody holds it. Answers `:ok` when it
  holds it now (also when it already did), or `{:held, pid, holder}` naming the one who does.
  """
  @spec claim(String.t(), String.t() | nil, holder(), String.t() | nil) ::
          :ok | {:held, pid(), holder()}
  def claim(section, resource_id, holder, site_id \\ nil) do
    case Registry.register(__MODULE__, {section, resource_id}, holder) do
      {:ok, _owner} ->
        changed(section, resource_id, site_id, holder.actor_id, nil, :claimed)

      {:error, {:already_registered, pid}} when pid == self() ->
        :ok

      {:error, {:already_registered, pid}} ->
        case holder(section, resource_id) do
          {^pid, current} -> {:held, pid, current}
          _gone -> claim(section, resource_id, holder, site_id)
        end
    end
  end

  @doc """
  The calling process lets the record go to another page of the same admin, without announcing
  it: that page claims it next, and its `:claimed` is the one change the others hear. Answers
  `:ok` whether or not the caller held it.
  """
  @spec yield(String.t(), String.t() | nil) :: :ok
  def yield(section, resource_id) do
    case holder(section, resource_id) do
      {pid, _holder} when pid == self() -> Registry.unregister(__MODULE__, {section, resource_id})
      _other -> :ok
    end
  end

  @doc "The calling process lets the record go, for `reason` (`:released` or `:expired`)."
  @spec release(String.t(), String.t() | nil, String.t() | nil, atom(), String.t() | nil) :: :ok
  def release(section, resource_id, actor_id, reason \\ :released, site_id \\ nil) do
    case holder(section, resource_id) do
      {pid, _holder_id} when pid == self() ->
        Registry.unregister(__MODULE__, {section, resource_id})
        changed(section, resource_id, site_id, nil, actor_id, reason)

      _other ->
        :ok
    end
  end

  @doc """
  The calling process, which holds the record, offers it to the person `to` (an actor id): every
  page with the record open hears `{:builder_hold_offer, %{to:, from:, from_id:}}` on its topic,
  and a page of `to` that only watches asks its person whether to take it. Taking it is a message
  back to `from`, which hands the record over as it does to its own admin's newer page.
  """
  @spec offer(String.t(), String.t() | nil, String.t(), String.t() | nil) :: :ok
  def offer(section, resource_id, to, from_id) do
    Phoenix.PubSub.broadcast(
      MishkaCmsCore.PubSub,
      topic(section, resource_id),
      {:builder_hold_offer, %{to: to, from: self(), from_id: from_id}}
    )
  end

  defp changed(section, resource_id, site_id, holder_id, previous_id, reason) do
    summary = %{
      section: section,
      resource_id: resource_id,
      site_id: site_id,
      holder_id: holder_id,
      previous_id: previous_id,
      reason: reason
    }

    Phoenix.PubSub.broadcast(
      MishkaCmsCore.PubSub,
      topic(section, resource_id),
      {:builder_hold, summary}
    )

    Events.hold_changed(summary)
  end
end
