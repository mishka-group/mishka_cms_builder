# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Splice do
  @moduledoc """
  The builder's rule for a node put on an edge, between the two cards it joins: what the graph
  canvas makes when a kind does not answer `MishkaCmsCore.Builder.Kind.Document.splice/4`.

  The node gets a new container of its own, landed beside the edge's source
  (`MishkaCmsBuilder.Graph.Layout.land/3` with `near`), so the canvas's settle makes room for it.
  The edge keeps its id, its condition, its label and its tone and is led into the new card; a
  plain edge goes on from it to where the edge went. The node is a new one a library entry made
  (a map) or one already on the canvas (its id), which leaves its container for the new one.
  When the kind's edges join nodes, the node is the new end of both edges; otherwise the new
  container is.

  `ops/4` answers op params, made by the session as one undo step named by the label.

  ## Telemetry

    * `[:mishka_cms, :builder, :graph, :spliced]`: a node was put on an edge, by the builder's rule
      or the kind's own `splice/4` (`spliced/3`, which the graph canvas calls once the session
      stored the ops; a splice the funnel refused is not counted). Measurements `%{count: 1}`; metadata `:kind` (the kind module), `:resource_id` (the
      document's id) and `:edge_id`. Nothing of the document's data.
  """
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsCore.Localized

  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Node
  alias MishkaCmsBuilder.Graph.Op

  @doc """
  The ops that put `what` (a node map, or the id of a node on the canvas) on the edge `edge_id`
  of `graph`, with the layout options of the kind (`MishkaCmsBuilder.Graph.Scene.options/1`).
  """
  @spec ops(Graph.t(), map() | String.t(), String.t(), keyword()) ::
          {:ops, [map()], String.t()} | {:error, String.t()}
  def ops(%Graph{} = graph, what, edge_id, opts \\ []) do
    with {:ok, edge} <- edge(graph, edge_id),
         {:ok, node, node_ops} <- node(graph, what, edge) do
      layout = Keyword.get(opts, :layout, Graph.Layout)
      near = container_of(graph, edge.from)
      container = %{id: Op.new_id("c"), label: label(node)}
      {x, y} = layout.land(graph, container, Keyword.put(opts, :near, near))
      add = %{kind: :add_container, item: Map.merge(container, %{x: x, y: y})}

      joint =
        case Enum.any?(graph.nodes, &(&1.id == edge.from)) do
          true -> node.id
          false -> container.id
        end

      wires = [
        %{kind: :set_edge, id: edge.id, item: %{to: joint}},
        %{kind: :add_edge, item: %{from: joint, to: edge.to}}
      ]

      placed = node_ops.(container.id)

      ops =
        case joint == node.id do
          true -> [add | placed] ++ wires
          false -> [add | wires] ++ placed
        end

      {:ops, ops,
       Localized.plain("default", gettext_noop("Put {$label} on a line"), label: label(node))}
    end
  end

  @doc """
  Says that a node was put on the edge `edge_id` of the document `resource_id` of `kind`: the
  `[:mishka_cms, :builder, :graph, :spliced]` event.
  """
  @spec spliced(module(), String.t() | nil, String.t()) :: :ok
  def spliced(kind, resource_id, edge_id) do
    :telemetry.execute([:mishka_cms, :builder, :graph, :spliced], %{count: 1}, %{
      kind: kind,
      resource_id: resource_id,
      edge_id: edge_id
    })
  end

  defp edge(graph, id) do
    case Enum.find(graph.edges, &(&1.id == id)) do
      nil -> {:error, gettext("That line is no longer on the canvas.")}
      edge -> {:ok, edge}
    end
  end

  defp node(graph, id, edge) when is_binary(id) do
    case Graph.get(graph, id) do
      %Node{id: ^id} when id in [edge.from, edge.to] ->
        {:error, gettext("That step is already on this line.")}

      %Node{} = node ->
        {:ok, node, &[%{kind: :move_node, id: id, container: &1, index: 0}]}

      _gone ->
        {:error, gettext("That step is no longer on the canvas.")}
    end
  end

  defp node(_graph, item, _edge) when is_map(item) do
    item = Map.new(item, fn {key, value} -> {to_string(key), value} end)
    id = with id when id in [nil, ""] <- item["id"], do: Op.new_id("n")
    node = %{id: id, label: item["label"]}
    {:ok, node, &[%{kind: :add_node, container: &1, item: Map.put(item, "id", id)}]}
  end

  defp container_of(graph, id) do
    case Graph.get(graph, id) do
      %Node{container: container} -> container
      %Graph.Container{} -> id
      _none -> nil
    end
  end

  defp label(%{label: label}) when is_binary(label) and label != "", do: label
  defp label(_node), do: gettext("a step")
end
