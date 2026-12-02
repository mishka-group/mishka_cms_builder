# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Scene do
  @moduledoc """
  Everything the graph canvas draws a `MishkaCmsBuilder.Graph` from, worked out once: the box of
  every container and node, the line of every edge, the stage's size, the order the containers
  are drawn in, and the edges that could not be drawn.

  `MishkaCmsBuilderWeb.Live.KindHost` builds it with `build/2` when the document changes, not on
  every render, and hands it to the canvas and to the canvas's events.

  `options/1` reads what a kind says about its canvas (the `graph` section of
  `MishkaCmsCore.Builder.Kind`): its container width, its `router` (`MishkaCmsBuilder.Graph.Route`
  when it names none), its `layout` (`MishkaCmsBuilder.Graph.Layout` when it names none), its
  `ports`, `edge` numbers and `direction`. `build/2` takes those options.

  ## Telemetry

    * `[:mishka_cms, :builder, :graph, :scene, :start | :stop]` — a span around `build/2`. `:stop`
      measures `duration`, `edges` (how many edges the graph has) and `unplaced`.
  """
  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Container
  alias MishkaCmsBuilder.Graph.Layout
  alias MishkaCmsBuilder.Graph.Route
  alias MishkaCmsCore.Builder.Kind.Info

  defstruct boxes: %{}, inner: %{}, routes: %{}, bounds: %{w: 8, h: 8}, drawn: [], unplaced: []

  @typedoc """
  A graph as the canvas draws it:

    * `boxes` — the box of every container and every node in a container, by id;
    * `inner` — the height each container keeps for the containers inside it, by id;
    * `routes` — the line of every edge whose two ends have a box, by the edge's id;
    * `bounds` — the box every container on the stage fits in, from the stage's top left corner;
    * `drawn` — the containers in the order they are drawn, each inner one after its parent;
    * `unplaced` — the ids of the edges that have no line, because an end has no box.
  """
  @type t :: %__MODULE__{
          boxes: %{String.t() => Layout.box()},
          inner: %{String.t() => non_neg_integer()},
          routes: %{String.t() => Route.t()},
          bounds: %{w: non_neg_integer(), h: non_neg_integer()},
          drawn: [Container.t()],
          unplaced: [String.t()]
        }

  @doc "What `kind`'s `graph` section says the scene is built with."
  @spec options(module()) :: keyword()
  def options(kind) do
    [
      width: Info.graph_container_width!(kind),
      router: given(Info.graph_router(kind), Route),
      layout: given(Info.graph_layout(kind), Layout),
      ports: Info.graph_ports!(kind),
      edge: Info.graph_edge!(kind),
      direction: Info.graph_direction!(kind)
    ]
  end

  defp given({:ok, module}, _builder), do: module
  defp given(_unset, builder), do: builder

  @doc "The scene of `graph`: every box, every line, the stage's size and what could not be drawn."
  @spec build(Graph.t(), keyword()) :: t()
  def build(%Graph{} = graph, opts \\ []) do
    :telemetry.span([:mishka_cms, :builder, :graph, :scene], %{}, fn ->
      boxes = boxes(graph, opts)
      routes = router(opts).routes(%{boxes: boxes, edges: graph.edges}, opts)
      unplaced = for edge <- graph.edges, not is_map_key(routes, edge.id), do: edge.id

      scene = %__MODULE__{
        boxes: boxes,
        inner: Map.new(graph.containers, &{&1.id, Layout.inner_height(graph, &1.id, opts)}),
        routes: routes,
        bounds: Layout.bounds(graph, opts),
        drawn: outer_first(graph),
        unplaced: unplaced
      }

      {scene, %{edges: length(graph.edges), unplaced: length(unplaced)}, %{}}
    end)
  end

  defp router(opts), do: Keyword.get(opts, :router, Route)

  defp boxes(graph, opts) do
    containers = Map.new(graph.containers, &{&1.id, Layout.box(graph, &1, opts)})

    for node <- graph.nodes,
        box = Layout.box(graph, node, opts),
        into: containers,
        do: {node.id, box}
  end

  # A container inside another is drawn after it, so it sits over the space its parent keeps for it.
  defp outer_first(graph) do
    {drawn, _seen} =
      Enum.flat_map_reduce(Graph.top(graph), MapSet.new(), &with_inner(graph, &1, &2))

    drawn
  end

  defp with_inner(graph, container, seen) do
    case MapSet.member?(seen, container.id) do
      true ->
        {[], seen}

      false ->
        {inner, seen} =
          Enum.flat_map_reduce(
            Graph.children(graph, container.id),
            MapSet.put(seen, container.id),
            &with_inner(graph, &1, &2)
          )

        {[container | inner], seen}
    end
  end
end
