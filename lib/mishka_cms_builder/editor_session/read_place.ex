# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.EditorSession.ReadPlace do
  @moduledoc """
  Where an `insert` or a `move` of an agent goes, said in the words of what the agent read.

  A document as `MishkaCmsBuilder.AgentDocument` answers it is HEEx, and the blank text between two
  elements is a child of their parent like any other. Nobody who reads
  `<section> <h1>…</h1> <p>…</p></section>` counts it, so an index of 1, meant as after the heading,
  went before it. Here the index counts what a reader sees: the elements, the words, the expressions
  and the comments of the parent. An index past the last one is the end, as everywhere in the tree.

  `after` or `before` with the node id of an element or of words says the place with no index: beside
  that node, in its parent, whatever `parent_id` says.

  For a `move` the moved node itself is not counted, as `MishkaCmsCore.Runtime.Authoring.Tree.move/4`
  counts. A move to where the node stands already keeps the blank text around it, so it changes nothing.
  """

  alias MishkaCmsCore.Runtime.Authoring.Tree
  alias MishkaCmsCore.Runtime.Authoring.Tree.Node

  @top [nil, "", "root", :root]

  @doc """
  The op `params` with `parent_id` and `index` as `tree` counts them. Any other op is answered as it
  is, and so is a place in a parent that is not there, which the op itself refuses.
  """
  @spec params(map(), Tree.t()) ::
          {:ok, map()} | {:error, :cyclic_move | {:unknown_neighbour, term()}}
  def params(params, tree) do
    named = Map.new(params, fn {key, value} -> {to_string(key), value} end)

    case named["kind"] do
      kind when kind in ["insert", :insert] -> named |> Map.delete("node_id") |> placed(tree)
      kind when kind in ["move", :move] -> named |> placed(tree) |> staying(tree)
      _another -> {:ok, params}
    end
  end

  defp placed(%{"after" => id} = op, tree) when is_binary(id), do: beside(op, tree, id, 1)
  defp placed(%{"before" => id} = op, tree) when is_binary(id), do: beside(op, tree, id, 0)

  defp placed(op, tree) do
    siblings = siblings(tree, parent(tree, op), op["node_id"])
    seen = Enum.reject(siblings, &blank?/1)

    case Enum.at(seen, counted(op["index"])) do
      nil -> {:ok, Map.put(op, "index", length(siblings))}
      %{id: id} -> {:ok, Map.put(op, "index", at(siblings, id))}
    end
  end

  defp beside(%{"node_id" => id}, _tree, id, _on), do: {:error, :cyclic_move}

  defp beside(op, tree, id, on) do
    case Tree.get(tree, id) do
      nil ->
        {:error, {:unknown_neighbour, id}}

      %{parent_id: parent_id} ->
        at = tree |> siblings(parent_id || :root, op["node_id"]) |> at(id)

        {:ok,
         op
         |> Map.drop(["after", "before"])
         |> Map.merge(%{"parent_id" => parent_id || "root", "index" => at + on})}
    end
  end

  # The blank text between two elements is on one side of the place or on the other, which a reader
  # cannot tell apart, so a node that stays among the same neighbours stays where it is stored.
  defp staying({:ok, %{"node_id" => id, "index" => index} = op}, tree) when is_binary(id) do
    parent = parent(tree, op)

    with %{parent_id: held} <- Tree.get(tree, id),
         true <- (held || :root) == parent,
         stands when is_integer(stands) <- tree |> Tree.children(parent) |> at(id),
         others = siblings(tree, parent, id),
         true <- seen_before(others, stands) == seen_before(others, index) do
      {:ok, %{op | "index" => stands}}
    else
      _moves -> {:ok, op}
    end
  end

  defp staying(placed, _tree), do: placed

  defp seen_before(siblings, index),
    do: siblings |> Enum.take(index) |> Enum.count(&(not blank?(&1)))

  defp siblings(tree, parent, moved),
    do: tree |> Tree.children(parent) |> Enum.reject(&(&1.id == moved))

  # An insert at the top of a document whose one root is the document itself lands inside it
  # (`Tree.insert/4`); a move does not.
  defp parent(tree, %{"kind" => kind} = op) do
    case {op["parent_id"], kind, tree.roots} do
      {top, kind, [only]} when top in @top and kind in ["insert", :insert] ->
        if document?(tree, only), do: only, else: :root

      {top, _kind, _roots} when top in @top ->
        :root

      {id, _kind, _roots} ->
        id
    end
  end

  defp document?(tree, id), do: tree |> Tree.get(id) |> Node.document?()

  defp at(siblings, id), do: Enum.find_index(siblings, &(&1.id == id))

  defp blank?(%{kind: :text, meta: %{whitespace?: true}}), do: true
  defp blank?(_seen), do: false

  # As the op reads it: a number, or one sent as text, and the start for anything else.
  defp counted(index) when is_integer(index), do: max(index, 0)

  defp counted(index) when is_binary(index) do
    case Integer.parse(index) do
      {index, _rest} -> max(index, 0)
      :error -> 0
    end
  end

  defp counted(_none), do: 0
end
