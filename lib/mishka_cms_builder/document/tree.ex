# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Document.Tree do
  @moduledoc """
  The page editor's document for `MishkaCmsBuilder.Document`: a HEEx
  `MishkaCmsCore.Runtime.Authoring.Tree`, patched by `MishkaCmsBuilder.Tree.Patch`.
  """
  @behaviour MishkaCmsBuilder.Document

  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsCore.Runtime.Authoring.Tree
  alias MishkaCmsCore.Runtime.Authoring.Tree.Node
  alias MishkaCmsBuilder.Tree.Patch

  @impl true
  def patch(%Tree{} = before, %Tree{} = now), do: Patch.build(before, now)

  @impl true
  def apply_patch(%Tree{} = tree, %Patch{} = patch), do: Patch.apply_to(tree, patch)

  @impl true
  def bytes(%Patch{} = patch), do: Patch.bytes(patch)

  @impl true
  def has?(tree, id), do: Tree.get(tree, id) != nil

  @impl true
  def label(tree, id) when is_binary(id), do: named(Tree.get(tree, id))
  def label(_tree, _id), do: nil

  defp named(nil), do: nil
  defp named(%Node{kind: :tag, tag: tag}) when is_binary(tag) and tag != "", do: "<#{tag}>"

  defp named(%Node{kind: kind} = node) when kind in [:component, :slot] do
    case Node.component_name(node) || Node.slot_name(node) do
      nil -> nil
      name -> "<.#{name}>"
    end
  end

  defp named(%Node{kind: :text}), do: gettext("text")
  defp named(%Node{kind: :eex}), do: gettext("expression")
  defp named(%Node{kind: :eex_block}), do: gettext("block")
  defp named(%Node{kind: kind}) when kind in [:eex_comment, :html_comment], do: gettext("comment")
  defp named(_node), do: nil
end
