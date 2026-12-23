# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.EditorSession.Journal.Stack do
  @moduledoc """
  The undo stack's mechanics, for any document: where an entry goes, when two entries are one
  gesture, what falls off the far end, and how to walk back to an earlier version.

  It knows nothing about what a document is. Every function that builds, applies or weighs a patch
  takes the document module (`MishkaCmsBuilder.Document`) that does. What an entry SAYS — its label,
  its target, its note — is the caller's: `MishkaCmsBuilder.EditorSession.Journal` for a page.

  An entry is a map with at least `:id`, `:kind`, `:node_id`, `:field`, `:ref` and `:monotonic`.
  The stack it lives on is a session map with `:token`, `:past`, `:future`, `:last_entry`,
  `:step_run` and `:pending`.
  """
  alias MishkaCmsBuilder.States.EditorHistoryState

  @coalesce_ms Application.compile_env(:mishka_cms_builder, :coalesce_ms, 600)

  @doc """
  The past with `entry` on top, after the change from `current` to `next`.

  Two adjacent entries that are one gesture merge: the older one's id and what it remembered are
  kept, its patch rebuilt from `next`, under the new entry's reference. `within` is how many
  milliseconds apart two edits of one field may be and still be one gesture (600 by default).
  """
  @spec push(map(), term(), map(), term(), module(), pos_integer()) :: [map()]
  def push(session, current, entry, next, document, within \\ @coalesce_ms) do
    case coalesce?(session.last_entry, entry, within) do
      true ->
        top = hd(session.past)
        ref = recoalesce(session.token, current, top, entry.ref, next, document)
        [%{entry | ref: ref, id: top.id} | tl(session.past)]

      false ->
        EditorHistoryState.put(session.token, entry.ref, current, next, document)
        trim([entry | session.past], session.token)
    end
  end

  defp recoalesce(token, current, top, ref, next, document) do
    case EditorHistoryState.fetch(token, top.ref) do
      {:ok, {:patch, patch}} ->
        EditorHistoryState.put(token, ref, document.apply_patch(current, patch), next, document)

      _standalone ->
        top.ref
    end
  end

  @doc """
  Drops entries from the far end until the session is inside its memory budget. A single entry
  bigger than the whole budget is kept. What the dropped entries remembered is not deleted here.
  """
  @spec trim([map()], String.t()) :: [map()]
  def trim(entries, token), do: trim(entries, token, EditorHistoryState.bytes(token))

  defp trim(entries, token, bytes) do
    case bytes > EditorHistoryState.max_bytes() do
      true -> drop_oldest(entries, token, bytes)
      false -> entries
    end
  end

  defp drop_oldest([_only] = entries, _token, _bytes), do: entries

  defp drop_oldest(entries, token, bytes) do
    {kept, [oldest]} = Enum.split(entries, length(entries) - 1)
    trim(kept, token, bytes - EditorHistoryState.bytes(token, oldest.ref))
  end

  @doc """
  Whether `entry` is the same gesture as `previous`: same kind, node and field, at most `within`
  milliseconds after it, or a change the site's assistant made for the same `:ask`
  (`MishkaCmsBuilder.Assistant.ask/3`), however long it worked.
  """
  @spec coalesce?(map() | nil, map(), pos_integer()) :: boolean()
  def coalesce?(previous, entry, within \\ @coalesce_ms)

  def coalesce?(nil, _entry, _within), do: false

  def coalesce?(%{ask: ask}, %{ask: ask}, _within) when is_binary(ask), do: true

  def coalesce?(
        %{kind: kind, node_id: id, field: field, monotonic: was},
        %{kind: kind, node_id: id, field: field, monotonic: now},
        within
      )
      when not is_nil(id) and (not is_nil(field) or kind == :set_text),
      do: now - was <= within

  def coalesce?(_previous, _entry, _within), do: false

  @doc "The entry as it stands after coalescing, waiting to be written."
  @spec queue(map() | nil, map()) :: map()
  def queue(pending, entry), do: Map.put(pending || %{}, entry.id, entry)

  @doc """
  The run a step of undo or redo belongs to, as `{net_steps, base}`: a pending step row keeps its
  id and its start time, so five taps update one row instead of writing five.
  """
  @spec step_run(map(), :undo | :redo) :: {integer(), map()}
  def step_run(session, direction) do
    delta = if direction == :undo, do: -1, else: 1

    case session.step_run do
      nil -> {delta, %{id: Ecto.UUID.generate(), at: DateTime.utc_now()}}
      previous -> {(previous[:steps] || 0) + delta, previous}
    end
  end

  @doc """
  The entries between where the document is now and the version `ref` names, or `nil` when it is
  on neither stack.
  """
  @spec steps_to(map(), reference()) :: [map()] | nil
  def steps_to(session, ref) do
    Enum.find_value([session.past, session.future], fn entries ->
      case Enum.find_index(entries, &(&1.ref == ref)) do
        nil -> nil
        index -> Enum.take(entries, index + 1)
      end
    end)
  end

  @doc "The document `steps` back from `current`, or `:error` when a step is gone."
  @spec walk_back(String.t(), term(), [map()] | nil, module()) :: {:ok, term()} | :error
  def walk_back(_token, _current, nil, _document), do: :error

  def walk_back(token, current, steps, document) do
    Enum.reduce_while(steps, {:ok, current}, fn %{ref: ref}, {:ok, acc} ->
      case EditorHistoryState.fetch(token, ref) do
        {:ok, {:patch, patch}} -> {:cont, {:ok, document.apply_patch(acc, patch)}}
        {:ok, {:document, kept}} -> {:halt, {:ok, kept}}
        :error -> {:halt, :error}
      end
    end)
  end
end
