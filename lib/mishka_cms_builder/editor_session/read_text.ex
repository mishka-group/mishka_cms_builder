# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.EditorSession.ReadText do
  @moduledoc """
  The words a `set_text` of an agent changes, said by the element that holds them.

  A document as `MishkaCmsBuilder.AgentDocument` answers it carries `data-node-id` on its elements
  only, and the ids of the words themselves in a list beside it. An agent that names a heading means
  the heading's words, so an element with exactly one text, at any depth, stands for that text. One
  with several is refused with their ids, and one with none is refused too. The blank text between
  two elements counts for nothing.
  """

  alias MishkaCmsCore.Runtime.Authoring.Tree
  alias MishkaCmsCore.Runtime.Authoring.Tree.Node

  @elements [:tag, :component, :slot]

  @typedoc "Why an element cannot stand for one text: it holds none, or several."
  @type refusal :: {:no_text, String.t()} | {:several_texts, String.t(), [Node.t()]}

  @doc """
  The op `params` with the id of the text it means. Any other op is answered as it is, and so is one
  that names a text or a node that is not there, which the op itself refuses.
  """
  @spec params(map(), Tree.t()) :: {:ok, map()} | {:error, refusal()}
  def params(params, tree) do
    named = Map.new(params, fn {key, value} -> {to_string(key), value} end)

    with kind when kind in ["set_text", :set_text] <- named["kind"],
         id when is_binary(id) <- named["node_id"],
         %Node{kind: kind} when kind in @elements <- Tree.get(tree, id) do
      tree |> Tree.subtree(id) |> seen() |> meant(named)
    else
      _another -> {:ok, params}
    end
  end

  @doc "The texts of `tree` a reader sees, in the order they are read."
  @spec seen(Tree.t()) :: [Node.t()]
  def seen(tree) do
    for %Node{kind: :text, meta: meta} = text <- Tree.walk(tree),
        meta[:whitespace?] != true,
        do: text
  end

  defp meant([%{id: id}], op), do: {:ok, Map.put(op, "node_id", id)}
  defp meant([], op), do: {:error, {:no_text, op["node_id"]}}
  defp meant(texts, op), do: {:error, {:several_texts, op["node_id"], texts}}
end
