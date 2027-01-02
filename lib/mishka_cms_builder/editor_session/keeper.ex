# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.EditorSession.Keeper do
  @moduledoc """
  Writes the edits an editing session holds and no draft does — on every change, on the way out of
  the editor, and before a reopened session is moved off its draft.

  ## Why the session, and not the LiveView

  An edit lands in the session first: `MishkaCmsBuilder.EditorSession` stores it in ETS, where it
  outlives the LiveView that made it. It reaches a draft row a moment later, when the chrome writes
  it — and that moment used to belong to the LiveView. The write ran in a task linked to it, and
  what the write settled (the draft it made, the revision it carried) was recorded by the LiveView
  when the answer came back. A tab closed, a page left or a socket dropped inside that moment took
  the write down with the LiveView, and the next visit detached the session from its draft and threw
  the unwritten edit away with the tree it replaced. A drop followed by closing the tab at once was
  enough.

  So a write here:

    * runs in a process of its own under `MishkaCmsCore.Runtime.TaskSupervisor`, linked to nobody,
      so the caller exiting does not stop it;
    * records what it wrote on the session itself — `EditorSession.mark_saved/2` with the draft and
      the revision it serialized — so the session knows its draft even when no LiveView is left to
      hear the answer;
    * waits its turn: one write per session at a time, and each reads the session as stored when its
      turn comes. A write asked for on the way out therefore follows the one already running and
      writes only what that one did not carry, and an older document never lands over a newer one.

  A session with nothing unwritten is left alone, so asking costs one ETS read.

  ## Any session

  The page editor's session is the default. An editor kind's `MishkaCmsBuilder.DocumentSession`
  is kept the same way, passed as `session`: its `write` answers what the kind's `save/2` answered
  (`{:ok, %{saved_at:, problems:}}`, with the record's new `stamp` when the kind keeps one), and
  `DocumentSession.mark_saved/2` records it with the revision it carried.

  ## Taking over

  A page that takes over another session's document reads it with `fetch/2`, which waits for the
  write running for that session, so it starts from what the write settled (its stamp included),
  not from the moment before. A page that comes back to its own session reads the record again in
  `turn/2` when the two differ, for the same reason.
  """

  alias MishkaCmsBuilder.EditorSession
  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Runtime.Authoring.Drafts
  alias MishkaCmsCore.Runtime.Authoring.Tree
  alias MishkaCmsCore.Runtime.Authoring.Tree.Serializer

  @supervisor MishkaCmsCore.Runtime.TaskSupervisor

  @typedoc "What a keep did: wrote, found nothing to write, or did not write."
  @type outcome ::
          {:ok, struct(), EditorSession.t()}
          | {:clean, EditorSession.t()}
          | :running
          | :error
          | term()

  @doc """
  Writes `token`'s session with `write` when it holds edits no draft has, and marks it saved as of
  the revision written.

  `write` receives the session as stored when this write's turn comes, and answers `{:ok, draft}` for
  a draft it wrote; anything else is a write that did not happen and is answered as it came.

  Answers `{:ok, draft, session}` with the session as marked, `{:clean, session}` when there was
  nothing to write, `:error` when there is no such session, `{:error, {:exit, reason}}` when the write
  crashed, and `:running` when `timeout` passed first — the write then goes on without the caller,
  and still records what it wrote.
  """
  @spec keep(String.t(), (struct() -> {:ok, term()} | term()), timeout(), module()) :: outcome()
  def keep(token, write, timeout \\ :infinity, session \\ EditorSession)
      when is_binary(token) and is_function(write, 1) do
    work = MishkaGervaz.Messages.in_caller_locale(fn -> in_turn(token, write, session) end)
    task = Task.Supervisor.async_nolink(@supervisor, work)

    case Task.yield(task, timeout) do
      {:ok, outcome} -> outcome
      {:exit, reason} -> {:error, {:exit, reason}}
      nil -> running(task)
    end
  end

  @doc """
  Writes what is on the canvas of a session whose draft is gone
  (`MishkaCmsBuilder.EditorSession.lose_draft/2`) with `write`, changed since or not, in the session's turn
  and in the caller's own process. Answers as `keep/4` does, and `{:clean, session}` when another page of
  the session has answered already.
  """
  @spec keep_lost(String.t(), (struct() -> {:ok, term()} | term())) :: outcome()
  def keep_lost(token, write) when is_binary(token) and is_function(write, 1) do
    turn(token, fn ->
      case EditorSession.fetch(token) do
        {:ok, %{lost_draft: %{}} = session} ->
          session |> write.() |> settled(token, session.revision, EditorSession)

        {:ok, session} ->
          {:clean, session}

        :error ->
          :error
      end
    end)
  end

  @doc """
  Reads `token`'s session once the write running for it, if any, is over: the next turn of the
  session's lock, the one `keep/4` writes in.
  """
  @spec fetch(String.t(), module()) :: {:ok, struct()} | :error
  def fetch(token, session \\ EditorSession) when is_binary(token),
    do: turn(token, fn -> session.fetch(token) end)

  @doc """
  Runs `work` in the session's next turn: after the write running for it, if any, and before the
  next one. What `work` reads of the session and of its record is then one state, never the record
  from before a write beside the session from after it.
  """
  @spec turn(String.t(), (-> result)) :: result when result: term()
  def turn(token, work) when is_binary(token) and is_function(work, 0),
    do: :global.trans({{__MODULE__, token}, self()}, work, [node()])

  @doc """
  The write `keep/4` runs for a page editor's session: the session as stored, written into its
  draft as a save writes it (`Tree.saved/2`, so a draft's preview draws a per-visitor block for the
  person who looks, as the published page will), through `save_draft/7`.

  `label` names the draft when the session has none yet; a draft the session already writes keeps
  its own name. `who` is the id of the person the write is announced for.

  A session whose draft is gone (`MishkaCmsBuilder.EditorSession.lose_draft/2`) is written into a new one
  under the same name, made from the one that is gone, so its settings come back with the markup. So is
  one whose draft was published while no page had the session open to hear of it. A new draft made from a
  published one is in step with the document as `record` has it.
  """
  @spec write_draft(EditorSession.t(), String.t(), map(), map() | nil, String.t() | nil, term()) ::
          {:ok, struct()} | :unsupported | {:error, term()}
  def write_draft(editor, section, record, actor, label, who) do
    case editor.tree |> Tree.saved(editor.components || []) |> Serializer.to_heex() do
      {:ok, heex} ->
        save_draft(section, record, heex, actor, editor, name(editor) || label, who)

      _unserializable ->
        {:error, :unserializable}
    end
  end

  defp name(%{lost_draft: %{label: label}}), do: label
  defp name(%{draft_label: label}), do: label

  @doc """
  Writes `heex` into the draft `editor` writes to (`MishkaCmsCore.Runtime.Authoring.Drafts.autosave/8`),
  with the element CSS the session holds beside it.

  A draft is a write, so an extension gets the same say over it that it has over a save
  (`builder:draft:before_save`, which may refuse it with a sentence) and hears about it afterwards
  (`builder:draft:after_save`), which is what a backup or a sync integration needs.
  """
  @spec save_draft(
          String.t(),
          map(),
          String.t(),
          map() | nil,
          EditorSession.t(),
          String.t() | nil,
          term()
        ) ::
          {:ok, struct()} | :unsupported | {:error, term()}
  def save_draft(section, record, heex, actor, editor, label, who) do
    payload = %{
      section: section,
      resource_id: record.id,
      draft_id: editor.draft_id,
      label: label,
      serialized: heex,
      site_id: editor.site_id,
      actor_id: who
    }

    case Events.before_draft_save(payload) do
      :ok ->
        result = put_draft(section, record, heex, actor, editor, label)
        announce_draft(result, payload)
        result

      {:error, message} ->
        {:error, message}
    end
  end

  defp put_draft(section, record, heex, actor, %{lost_draft: %{} = lost} = editor, label),
    do:
      Drafts.save_as(
        section,
        record,
        lost |> held(editor) |> in_step(section, record),
        heex,
        actor,
        nil,
        label || Drafts.autosave_label(),
        editor.status
      )

  defp put_draft(section, record, heex, actor, editor, label) do
    opts = [element_css: editor.staged_element_css]

    case Drafts.autosave(
           section,
           record,
           heex,
           actor,
           editor.draft_id,
           label,
           editor.status,
           opts
         ) do
      {:ok, %{status: :published} = published} ->
        put_draft(section, record, heex, actor, %{editor | lost_draft: published}, label)

      written ->
        written
    end
  end

  defp in_step(%{status: :published} = source, section, record),
    do: %{source | source_hash: Drafts.hash(section, record)}

  defp in_step(source, _section, _record), do: source

  defp held(source, %{staged_element_css: nil}), do: source
  defp held(source, %{staged_element_css: held}), do: Map.put(source, :element_css, held)

  defp announce_draft({:ok, draft}, payload),
    do: Events.after_draft_save(%{payload | draft_id: Map.get(draft, :id, payload.draft_id)})

  defp announce_draft(_other, _payload), do: :ok

  # LEFT TO FINISH, not stopped. The caller is usually a LiveView on its way out and cannot wait any
  # longer; the write it asked for is the one thing that must still happen.
  defp running(task) do
    Task.ignore(task)
    :running
  end

  # ONE WRITER PER SESSION. The lock is the session's, so the chrome's write, the one asked for on
  # the way out and the one a reopen asks for queue behind each other instead of racing to the row.
  defp in_turn(token, write, module), do: turn(token, fn -> now(token, write, module) end)

  # READ AFTER THE TURN COMES, so whatever the previous writer carried is already marked and only
  # the rest is written.
  defp now(token, write, module) do
    case module.fetch(token) do
      {:ok, %{dirty?: false} = session} -> {:clean, session}
      {:ok, session} -> session |> write.() |> settled(token, session.revision, module)
      :error -> :error
    end
  end

  defp settled({:ok, %{id: id} = draft}, token, revision, EditorSession) do
    case EditorSession.mark_saved(token,
           stage: :draft,
           draft_id: id,
           draft_label: Map.get(draft, :label),
           as_of: revision
         ) do
      {:ok, session} -> {:ok, draft, session}
      _gone -> :error
    end
  end

  defp settled({:ok, saved}, token, revision, module) when module != EditorSession do
    case module.mark_saved(token, as_of: revision, saved: saved) do
      {:ok, session} -> {:ok, saved, session}
      _gone -> :error
    end
  end

  defp settled(unwritten, _token, _revision, _module), do: unwritten
end
