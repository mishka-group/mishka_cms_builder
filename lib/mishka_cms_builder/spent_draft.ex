# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.SpentDraft do
  @moduledoc """
  What becomes of a draft once the editor has published the document from it.

  A page's draft and a layout's are spent: all they hold is live, and they are deleted. A draft of an error
  page holds the entry of every status, and a publish writes only the one that is open. When another entry of
  the draft differs from the live one, that work is in the draft alone, so the draft is kept:

    * its published entry is what went live;
    * a draft that was in step with the error page before the publish is in step with it after, so the
      editor's own publish is not reported as a change somebody made to the original
      (`MishkaCmsCore.Runtime.Authoring.Drafts.original_changed?/3`).
  """

  alias MishkaCmsCore.Runtime.Authoring.Drafts
  alias MishkaCmsCore.Runtime.Authoring.Section

  @typedoc """
  The publish: the record `before` it and `now`, the open `status`, the `heex` that went live and the
  `actor` who pressed.
  """
  @type published :: %{
          before: struct() | nil,
          now: struct(),
          status: term(),
          heex: String.t(),
          actor: map() | nil
        }

  @doc """
  Deletes the draft `draft_id` of `section`, or keeps it for what the publish left in it: `{:kept, draft}`
  with the draft as it is now, `:spent` otherwise, no draft included.
  """
  @spec spend(String.t(), String.t() | nil, published()) :: {:kept, struct()} | :spent
  def spend(_section, nil, _published), do: :spent

  def spend(
        "error-page" = section,
        draft_id,
        %{now: now, status: status, actor: actor} = published
      ) do
    with {:ok, draft} <- Drafts.get(section, draft_id, actor),
         true <- more?(section, draft, now, status),
         {:ok, written} <- published_entry(section, draft, published) do
      {:kept, in_step(section, draft, written, published)}
    else
      false -> discard(section, draft_id, actor)
      _unreadable -> :spent
    end
  end

  def spend(section, draft_id, %{actor: actor}), do: discard(section, draft_id, actor)

  defp discard(section, draft_id, actor) do
    Drafts.discard(section, draft_id, actor)
    :spent
  end

  defp more?(section, draft, now, status) do
    section
    |> Section.statuses(draft)
    |> List.delete(status)
    |> Enum.any?(
      &(Section.template(section, draft, status: &1) != Section.template(section, now, status: &1))
    )
  end

  defp published_entry(section, draft, %{now: now, heex: heex, status: status, actor: actor}),
    do: Drafts.autosave(section, now, heex, actor, draft.id, draft.label, status)

  defp in_step(section, draft, written, %{before: %{} = before, now: now, actor: actor}) do
    with true <- draft.source_hash in [nil, Drafts.hash(section, before)],
         {:ok, stamped} <- stamp(written, Drafts.hash(section, now), actor) do
      stamped
    else
      _behind_or_refused -> written
    end
  end

  defp in_step(_section, _draft, written, _published), do: written

  defp stamp(draft, hash, %{site_id: nil} = actor),
    do: stamp(draft, :master_update, [actor: actor], hash)

  defp stamp(draft, hash, %{site_id: site_id} = actor),
    do: stamp(draft, :update, [tenant: site_id, actor: actor], hash)

  defp stamp(draft, action, opts, hash) do
    draft
    |> Ash.Changeset.for_update(action, %{}, opts)
    |> Ash.Changeset.force_change_attribute(:source_hash, hash)
    |> Ash.update(actor: opts[:actor])
  end
end
