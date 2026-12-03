# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Scene do
  @moduledoc """
  Everything the graph canvas draws a `MishkaCmsBuilder.Graph` from, worked out once: the box of
  every container and node, the line of every edge, the stage's size, the order the containers
  are drawn in, and the edges that could not be drawn.

  `MishkaCmsBuilderWeb.Live.KindHost` builds it with `build/2` when the document changes, not on
  every render, from the boxes `MishkaCmsBuilder.Graph.Layout.boxes/2` works out in one pass, and hands it to the canvas and to the canvas's events. `around/4` answers a drag:
  the lines of the edges joined to the dragged containers, with those containers at a trial place,
  routed by the same router, without touching the document.

  An edge with an end that has no box is not dropped without a word: it is kept in `unplaced`,
  and `problems/2` turns each one into a warning pinned to the edge, for the host to list with the
  kind's own problems.

  `options/1` reads what a kind says about its canvas (the `graph` section of
  `MishkaCmsCore.Builder.Kind`): its container width, its `router` (`MishkaCmsBuilder.Graph.Route`
  when it names none), its `layout` (`MishkaCmsBuilder.Graph.Layout` when it names none), its
  `ports`, `edge` numbers and `direction`, and the text its edge labels show (`label_text`: the
  module of its `edge_label_component` may answer `label_text/1` for an edge, when it draws more
  than the edge's `label`; the edge's `label` otherwise). Both `build/2` and `around/4` take those
  options.

  ## Telemetry

    * `[:mishka_cms, :builder, :graph, :scene, :start | :stop]` — a span around `build/2`. `:stop`
      measures `duration`, `edges` (how many edges the graph has), `unplaced`, and `searched`
      (how many lines had to be searched for round the cards, `shape: :around`).
    * `[:mishka_cms, :builder, :graph, :drag]` — one `around/4`. Measurement `%{edges: n}`, the
      edges routed again; metadata `%{ids: moved_ids}`.
  """
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Container
  alias MishkaCmsBuilder.Graph.Layout
  alias MishkaCmsBuilder.Graph.Route
  alias MishkaCmsCore.Builder.Kind.Info

  defstruct graph: nil,
            boxes: %{},
            inner: %{},
            routes: %{},
            bounds: %{w: 8, h: 8},
            drawn: [],
            unplaced: []

  @typedoc """
  A graph as the canvas draws it:

    * `graph` — the graph the scene was built from;
    * `boxes` — the box of every container and every node in a container, by id;
    * `inner` — the height each container keeps for the containers inside it, by id;
    * `routes` — the line of every edge whose two ends have a box, by the edge's id;
    * `bounds` — the box every container on the stage fits in, from the stage's top left corner;
    * `drawn` — the containers in the order they are drawn, each inner one after its parent;
    * `unplaced` — the ids of the edges that have no line, because an end has no box.
  """
  @type t :: %__MODULE__{
          graph: Graph.t() | nil,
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
      direction: Info.graph_direction!(kind),
      label_text: label_text(Info.graph_edge_label_component(kind))
    ]
  end

  # The text a kind's own edge label draws, when its component's module says it with
  # `label_text/1` (an edge, its text): the router and the layout make room for that text rather
  # than the edge's bare `label`.
  defp label_text({:ok, {module, _function}}) do
    case Code.ensure_loaded?(module) and function_exported?(module, :label_text, 1) do
      true -> &module.label_text/1
      false -> nil
    end
  end

  defp label_text(_unset), do: nil

  defp given({:ok, module}, _builder), do: module
  defp given(_unset, builder), do: builder

  @doc "The scene of `graph`: every box, every line, the stage's size and what could not be drawn."
  @spec build(Graph.t(), keyword()) :: t()
  def build(%Graph{} = graph, opts \\ []) do
    :telemetry.span([:mishka_cms, :builder, :graph, :scene], %{}, fn ->
      boxes = Layout.boxes(graph, opts)

      routes =
        router(opts).routes(%{boxes: boxes, edges: graph.edges, obstacles: top(graph)}, opts)

      unplaced = for edge <- graph.edges, not is_map_key(routes, edge.id), do: edge.id

      scene = %__MODULE__{
        graph: graph,
        boxes: boxes,
        inner: Layout.inner_heights(graph, boxes),
        routes: routes,
        bounds: Layout.bounds(graph, boxes),
        drawn: outer_first(graph),
        unplaced: unplaced
      }

      searched = Enum.count(routes, fn {_id, route} -> route[:shape] == :around end)
      {scene, %{edges: length(graph.edges), unplaced: length(unplaced), searched: searched}, %{}}
    end)
  end

  @doc """
  The lines of the edges joined to the containers in `moved` (`%{id => {x, y}}`, each a container
  on the stage at the place it is being dragged to), to their nodes and to the containers inside
  them, by edge id. The document and `scene` are left as they are. The other edges at those
  lines' far ends are routed with them, so every end keeps the slot it has at rest
  (`MishkaCmsBuilder.Graph.Route.Slots`) and a line does not hop when the card is let go.
  """
  @spec around(t(), Graph.t(), %{String.t() => {integer(), integer()}}, keyword()) ::
          %{String.t() => Route.t()}
  def around(%__MODULE__{} = scene, %Graph{} = graph, moved, opts \\ []) when is_map(moved) do
    trial = %{graph | containers: Enum.map(graph.containers, &at(&1, moved))}
    carried = carried(trial, Map.keys(moved))

    there = Layout.boxes(trial, opts)
    boxes = Map.merge(scene.boxes, Map.take(there, Map.keys(carried)))

    edges =
      Enum.filter(graph.edges, &(is_map_key(carried, &1.from) or is_map_key(carried, &1.to)))

    ends = MapSet.new(edges, & &1.from) |> MapSet.union(MapSet.new(edges, & &1.to))

    near =
      Enum.filter(graph.edges, &(MapSet.member?(ends, &1.from) or MapSet.member?(ends, &1.to)))

    routes =
      %{boxes: boxes, edges: near, obstacles: top(graph)}
      |> router(opts).routes(opts)
      |> Map.take(Enum.map(edges, & &1.id))

    :telemetry.execute([:mishka_cms, :builder, :graph, :drag], %{edges: map_size(routes)}, %{
      ids: Map.keys(moved)
    })

    routes
  end

  defp at(%Container{id: id, parent: nil} = container, moved) when is_map_key(moved, id) do
    {x, y} = Map.fetch!(moved, id)
    {x, y} = Layout.clamp(round(x), round(y))
    %{container | x: x, y: y}
  end

  defp at(container, _moved), do: container

  # The ids a drag of `ids` carries, as `%{id => true}`: those containers, every container inside
  # them, and the nodes of all of them.
  defp carried(graph, ids) do
    kids = Enum.group_by(graph.containers, & &1.parent, & &1.id)
    known = MapSet.new(graph.containers, & &1.id)
    containers = inside(kids, Enum.filter(ids, &MapSet.member?(known, &1)), %{})

    for node <- graph.nodes,
        is_map_key(containers, node.container),
        into: containers,
        do: {node.id, true}
  end

  defp inside(_kids, [], seen), do: seen

  defp inside(kids, [id | rest], seen) when is_map_key(seen, id), do: inside(kids, rest, seen)

  defp inside(kids, [id | rest], seen),
    do: inside(kids, Map.get(kids, id, []) ++ rest, Map.put(seen, id, true))

  @doc """
  What the scene could not draw, as problems a kind's own are listed with: one warning pinned to
  each edge in `unplaced`, by its `edge` id.
  """
  @spec problems(t(), Graph.t()) :: [%{message: String.t(), level: :warning, edge: String.t()}]
  def problems(%__MODULE__{unplaced: unplaced}, %Graph{} = graph) do
    for id <- unplaced do
      named =
        case Graph.get(graph, id) do
          %{label: label} when is_binary(label) and label != "" -> label
          _unnamed -> id
        end

      %{
        message:
          gettext("The connection %{edge} cannot be drawn: one of its ends is not on the canvas.",
            edge: named
          ),
        level: :warning,
        edge: id
      }
    end
  end

  defp router(opts), do: Keyword.get(opts, :router, Route)

  defp top(graph), do: for(%{parent: nil, id: id} <- graph.containers, do: id)

  # A container inside another is drawn after it, so it sits over the space its parent keeps for it.
  defp outer_first(graph) do
    kids = Enum.group_by(graph.containers, & &1.parent)

    {drawn, _seen} =
      Enum.flat_map_reduce(Map.get(kids, nil, []), MapSet.new(), &with_inner(kids, &1, &2))

    drawn
  end

  defp with_inner(kids, container, seen) do
    case MapSet.member?(seen, container.id) do
      true ->
        {[], seen}

      false ->
        {inner, seen} =
          Enum.flat_map_reduce(
            Map.get(kids, container.id, []),
            MapSet.put(seen, container.id),
            &with_inner(kids, &1, &2)
          )

        {[container | inner], seen}
    end
  end
end
