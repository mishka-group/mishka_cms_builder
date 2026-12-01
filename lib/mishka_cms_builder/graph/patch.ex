# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Patch do
  @moduledoc """
  What you apply to one version of a `MishkaCmsBuilder.Graph` to get an earlier one back: the
  graph's twin of `MishkaCmsBuilder.Tree.Patch`, with the same contract.

  A patch holds values, not operations: the containers, nodes and edges that differ, as they were
  (`restore`), the ids that did not exist yet (`drop`), and the order of each list (`order`, ids
  only), which a move changes on its own. `meta` is the earlier meta when it changed, `:same`
  otherwise. Nothing is re-run on undo, so a removal of a container with its nodes and edges
  reverses as plainly as a rename.

  Items are compared by identity first (`!==`), so two versions that share an item cost a pointer
  comparison.
  """
  alias MishkaCmsBuilder.Graph

  @enforce_keys [:restore, :drop, :order]
  defstruct restore: %{}, drop: [], order: %{}, meta: :same

  @type t :: %__MODULE__{
          restore: %{String.t() => Graph.item()},
          drop: [String.t()],
          order: %{containers: [String.t()], nodes: [String.t()], edges: [String.t()]},
          meta: map() | :same
        }

  @lists [:containers, :nodes, :edges]

  @doc "The patch that turns `during` back into `before`."
  @spec build(Graph.t(), Graph.t()) :: t()
  def build(%Graph{} = before, %Graph{} = during) do
    was = index(before)
    now = index(during)

    %__MODULE__{
      restore: for({id, item} <- was, Map.get(now, id) !== item, into: %{}, do: {id, item}),
      drop: for({id, _item} <- now, not is_map_key(was, id), do: id),
      order: Map.new(@lists, &{&1, Enum.map(Map.fetch!(before, &1), fn item -> item.id end)}),
      meta: if(before.meta === during.meta, do: :same, else: before.meta)
    }
  end

  @doc "Applies a patch, giving back the graph it was built from."
  @spec apply_to(Graph.t(), t()) :: Graph.t()
  def apply_to(%Graph{} = graph, %__MODULE__{} = patch) do
    items = graph |> index() |> Map.drop(patch.drop) |> Map.merge(patch.restore)
    lists = Map.new(@lists, &{&1, Enum.map(Map.fetch!(patch.order, &1), fn id -> items[id] end)})

    graph
    |> Map.merge(lists)
    |> Map.put(:meta, if(patch.meta == :same, do: graph.meta, else: patch.meta))
  end

  @doc "Roughly what this patch costs to keep, in bytes."
  @spec bytes(t()) :: non_neg_integer()
  def bytes(%__MODULE__{} = patch), do: byte_size(:erlang.term_to_binary(patch))

  defp index(graph),
    do: Map.new(graph.containers ++ graph.nodes ++ graph.edges, &{&1.id, &1})
end
