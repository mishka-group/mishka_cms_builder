# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Layout do
  @moduledoc """
  Where things sit on a graph canvas, worked out on the server so the edges can be drawn there too.

  A container's size follows from what it holds alone: a header, one fixed row per node, the
  containers inside it, and a drop box under them (`size/3`). So the server knows every container's
  box, and so every port, without measuring the page. A container inside another is drawn in its
  parent's box at its `place` among the parent's nodes (`MishkaCmsBuilder.Graph.members/2`),
  narrower by the inset on each side; only the containers on the stage are placed by `x` and `y`,
  and only they are tidied.

  `tidy/2` lays a graph out in columns: each container goes one column right of the furthest
  container that leads into it (the longest path), and an edge that closes a loop is left out of
  that ranking, so a loop back to an earlier container does not push it right. Each column is
  ordered to cut crossings and each container sits level with what feeds it
  (`MishkaCmsBuilder.Graph.Layout.Order`); see `tidy/2`.

  A container may stand to every side of the others: `x` and `y` are counted from the stage's zero
  point and may be negative, left of it or above it, and `bounds/2` says how far the stage reaches
  there. Tidy up starts at the stage's 8 px corner (`edge/0`). `clamp/2`, which a drag and a
  `place` op go through, only keeps a place on a stage that can be drawn.

  Sizes come in stage pixels; `opts` may give `:width`, the kind's `container_width`.

  ## The layout contract

  A kind names its own layout with the `graph` option `layout`; this module is the builder's, used
  when it names none. A layout answers three functions, the callbacks below:

    * `tidy(graph, opts)`: the graph with every container on the stage put in its place, for
      Tidy up;
    * `land(graph, container, opts)`: `{x, y}` where a new container lands;
    * `settle(graph, moved, opts)`: the `place` ops (`%{kind: :place, id:, x:, y:}`) that make room
      after the containers whose ids are in `moved` were placed or grew, made in the same undo
      step; `[]` when nothing has to move.

  The builder's `land/3` puts a new container right of the chosen one (`opts[:near]`), else under
  the last one, at the nearest place free of every other (`MishkaCmsBuilder.Graph.Layout.Place`).
  Its `settle/3` moves a container let go on or right against another to the nearest free place,
  and pushes the containers under one that grew down, as far as it grew into them. `settled/3`
  adds those ops to the ops of a change, so they are one undo step with it.
  """
  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Container
  alias MishkaCmsBuilder.Graph.Layout.Order
  alias MishkaCmsBuilder.Graph.Layout.Place
  alias MishkaCmsBuilder.Graph.Node
  alias MishkaCmsBuilder.Graph.Op
  alias MishkaCmsBuilder.Graph.Route.SelfLoop

  @edge 8
  @width 262
  @header 44
  @row 52
  @drop 48
  @inset 10
  @row_gap 8
  @gap_x 96
  @gap_y 40
  @settle 16
  @furthest 1_000_000
  @lane 8
  @lanes 12
  @down_gap 56
  @apart_down 56

  @typedoc "A box on the stage: its top left corner and its size, in stage pixels."
  @type box :: %{x: integer(), y: integer(), w: pos_integer(), h: pos_integer()}

  @typedoc "The stage's reach from its zero point, to each of its four sides (`bounds/2`)."
  @type bounds :: %{
          w: non_neg_integer(),
          h: non_neg_integer(),
          left: non_neg_integer(),
          top: non_neg_integer()
        }

  @doc "The graph with every container on the stage put in its place."
  @callback tidy(Graph.t(), keyword()) :: Graph.t()

  @doc "Where a new container lands, `{x, y}`."
  @callback land(Graph.t(), map(), keyword()) :: {integer(), integer()}

  @doc "The `place` ops that make room after the containers in `moved` were placed or grew."
  @callback settle(Graph.t(), [String.t()], keyword()) :: [map()]

  @doc "The stage's corner, in pixels from its zero point on both axes: where Tidy up starts."
  @spec edge() :: pos_integer()
  def edge, do: @edge

  @doc """
  A container's width and height: its header, one row per node, the containers inside it, and its
  drop box.
  """
  @spec size(Graph.t(), Container.t(), keyword()) :: %{w: pos_integer(), h: pos_integer()}
  def size(%Graph{} = graph, %Container{id: id} = container, opts \\ []) do
    rows = length(Graph.nodes_of(graph, id))

    %{
      w: Keyword.get(opts, :width, @width) - 2 * @inset * depth(graph, container),
      h: @header + rows * @row + inner_height(graph, id, opts) + @drop
    }
  end

  @doc "The height the containers inside container `id` take in it, each with a gap under it."
  @spec inner_height(Graph.t(), String.t(), keyword()) :: non_neg_integer()
  def inner_height(%Graph{} = graph, id, opts \\ []) do
    graph
    |> Graph.children(id)
    |> Enum.map(&(size(graph, &1, opts).h + @row_gap))
    |> Enum.sum()
  end

  # How many containers a container sits inside.
  defp depth(_graph, %Container{parent: nil}), do: 0

  defp depth(graph, %Container{parent: parent}) do
    case Graph.get(graph, parent) do
      %Container{} = outer -> 1 + depth(graph, outer)
      _gone -> 0
    end
  end

  @doc """
  The fixed heights a container is drawn with, in stage pixels: its `header`, each node's `row`
  (the node card and the `gap` under it), the `drop` box under the rows, and the `inset` of a node
  card from the container's sides. The canvas draws with these, so a box worked out here is the
  box on the screen.
  """
  @spec metrics() :: %{atom() => pos_integer()}
  def metrics, do: %{header: @header, row: @row, gap: @row_gap, drop: @drop, inset: @inset}

  @doc """
  The box of a container on the stage, or of a node in its container's rows. A node in no
  container has no place of its own and answers `nil`.
  """
  @spec box(Graph.t(), Container.t() | Node.t(), keyword()) :: box() | nil
  def box(graph, item, opts \\ [])

  def box(%Graph{} = graph, %Container{parent: nil} = container, opts),
    do: Map.merge(%{x: container.x, y: container.y}, size(graph, container, opts))

  def box(%Graph{} = graph, %Container{parent: parent} = container, opts) do
    outer = box(graph, Graph.get(graph, parent), opts)

    Map.merge(
      %{x: outer.x + @inset, y: outer.y + @header + above(graph, parent, container.id, opts)},
      size(graph, container, opts)
    )
  end

  def box(%Graph{} = graph, %Node{id: id, container: home}, opts) when is_binary(home) do
    container = box(graph, Graph.get(graph, home), opts)

    %{
      x: container.x + @inset,
      y: container.y + @header + above(graph, home, id, opts),
      w: container.w - 2 * @inset,
      h: @row - @row_gap
    }
  end

  def box(_graph, _node, _opts), do: nil

  # How far below its container's header the member `id` starts: the rows and inner containers
  # drawn above it.
  defp above(graph, home, id, opts) do
    graph
    |> Graph.members(home)
    |> Enum.take_while(&(&1.id != id))
    |> Enum.map(&taken(graph, &1, opts))
    |> Enum.sum()
  end

  defp taken(_graph, %Node{}, _opts), do: @row
  defp taken(graph, %Container{} = container, opts), do: size(graph, container, opts).h + @row_gap

  @doc """
  The box of every container and of every node in a container, by id, worked out in one pass
  over the graph: the same boxes `box/3` gives one by one, without walking the graph again for
  each. A container whose parent is gone, and what it holds, has no box.
  """
  @spec boxes(Graph.t(), keyword()) :: %{String.t() => box()}
  def boxes(%Graph{} = graph, opts \\ []) do
    index = index(graph)
    width = Keyword.get(opts, :width, @width)

    {boxes, _heights} =
      Enum.reduce(Map.get(index.kids, nil, []), {%{}, %{}}, fn container, acc ->
        put_box(index, container, {container.x, container.y, width}, acc)
      end)

    boxes
  end

  defp index(graph),
    do: %{
      kids: Enum.group_by(graph.containers, & &1.parent),
      rows: Enum.group_by(graph.nodes, & &1.container)
    }

  defp put_box(index, %Container{id: id}, {x, y, w}, {boxes, heights}) do
    {h, heights} = height(index, id, heights)
    members = Graph.members(Map.get(index.rows, id, []), Map.get(index.kids, id, []))

    {acc, _below} =
      Enum.reduce(
        members,
        {{Map.put(boxes, id, %{x: x, y: y, w: w, h: h}), heights}, y + @header},
        fn
          %Node{id: node}, {{boxes, heights}, top} ->
            box = %{x: x + @inset, y: top, w: w - 2 * @inset, h: @row - @row_gap}
            {{Map.put(boxes, node, box), heights}, top + @row}

          %Container{} = kid, {acc, top} ->
            {boxes, heights} = put_box(index, kid, {x + @inset, top, w - 2 * @inset}, acc)
            {{boxes, heights}, top + Map.fetch!(heights, kid.id) + @row_gap}
        end
      )

    acc
  end

  defp height(_index, id, heights) when is_map_key(heights, id), do: {heights[id], heights}

  defp height(index, id, heights) do
    {inner, heights} =
      index.kids
      |> Map.get(id, [])
      |> Enum.reduce({0, heights}, fn kid, {sum, acc} ->
        {h, acc} = height(index, kid.id, acc)
        {sum + h + @row_gap, acc}
      end)

    h = @header + length(Map.get(index.rows, id, [])) * @row + inner + @drop
    {h, Map.put(heights, id, h)}
  end

  @doc """
  The box every container fits in, which is the stage's size: `w` and `h` right of and under its
  zero point, `left` and `top` how far it reaches left of and above it, 0 while nothing stands
  there. A container's arcs to itself count with it (`MishkaCmsBuilder.Graph.Route.SelfLoop.room/1`), so
  the stage holds them too. An empty graph is the edge alone. In place of `opts` it takes the graph's `boxes/2`,
  already worked out.
  """
  @spec bounds(Graph.t(), keyword() | %{String.t() => box()}) :: bounds()
  def bounds(graph, opts_or_boxes \\ [])

  def bounds(%Graph{} = graph, boxes) when is_map(boxes) do
    loops = loops(graph)

    graph
    |> Graph.top()
    |> Enum.flat_map(&(boxes[&1.id] |> with_arcs(loops[&1.id]) |> List.wrap()))
    |> Enum.reduce(%{w: @edge, h: @edge, left: 0, top: 0}, fn box, acc ->
      %{
        w: max(acc.w, box.x + box.w + @edge),
        h: max(acc.h, box.y + box.h + @edge),
        left: max(acc.left, @edge - box.x),
        top: max(acc.top, @edge - box.y)
      }
    end)
  end

  def bounds(%Graph{} = graph, opts), do: bounds(graph, boxes(graph, opts))

  defp with_arcs(%{} = box, count) when is_integer(count) do
    %{top: top, right: right} = SelfLoop.room(count)
    %{box | y: box.y - top, h: box.h + top, w: box.w + right}
  end

  defp with_arcs(box, _no_arcs), do: box

  @doc """
  Where a new container lands, `{x, y}`: at the point `opts[:at]` when it is given (a drop or a
  quick add on the bare stage), else right of the container `opts[:near]` names when it is on the
  stage, else under the last container on the stage, else at the stage's top left corner; in
  each case at the nearest place where it touches no other container
  (`MishkaCmsBuilder.Graph.Layout.Place.free/4`). It goes left of or above the stage's 8 px corner
  only as far as a container already stands there, or the wanted place is there.
  """
  @spec land(Graph.t(), map(), keyword()) :: {integer(), integer()}
  def land(%Graph{} = graph, _container, opts \\ []) do
    boxes = boxes(graph, opts)
    tops = graph |> Graph.top() |> Enum.flat_map(&List.wrap(boxes[&1.id]))
    size = {Keyword.get(opts, :width, @width), @header + @drop}

    wanted =
      case {opts[:at], near(graph, boxes, opts[:near]), List.last(tops)} do
        {{x, y}, _near, _last} -> {x, y}
        {nil, %{} = near, _last} -> {near.x + near.w + @gap_x, near.y}
        {nil, nil, %{} = last} -> {last.x, last.y + last.h + @gap_y}
        {nil, nil, nil} -> {@edge, @edge}
      end

    Place.free(wanted, size, tops, gap: @gap_y, edge: corner(wanted, tops))
  end

  defp corner({x, y}, tops) do
    {
      tops |> Enum.map(& &1.x) |> Enum.min(fn -> x end) |> min(x) |> min(@edge),
      tops |> Enum.map(& &1.y) |> Enum.min(fn -> y end) |> min(y) |> min(@edge)
    }
  end

  defp near(graph, boxes, id) do
    case Graph.get(graph, id) do
      %Container{parent: nil} -> boxes[id]
      _none -> nil
    end
  end

  @doc """
  The `place` ops that make room after the containers in `moved` changed, in `graph` as it is
  after the change. `opts[:why]` says what changed:

    * `:placed` (the default) — each was let go where it is: one that comes within #{@settle} px
      of another container moves to the nearest free place, #{@gap_y} px clear;
    * `:grew` — each got taller: every container under it whose span meets it is pushed down to
      #{@gap_y} px under it, and the ones under those in turn;
    * `:joined` — `moved` are the ids of new edges: when a labelled one joins two containers side
      by side whose gap cannot hold its label, the right one and every container from it on to
      the right move right until it can.
  """
  @spec settle(Graph.t(), [String.t()], keyword()) :: [map()]
  def settle(%Graph{} = graph, moved, opts \\ []) do
    boxes = graph |> boxes(opts) |> Map.take(Enum.map(Graph.top(graph), & &1.id))

    case Keyword.get(opts, :why, :placed) do
      :joined -> widened(graph, boxes, moved, opts)
      :grew -> grown(boxes, Enum.filter(moved, &is_map_key(boxes, &1)))
      _placed -> dropped(boxes, Enum.filter(moved, &is_map_key(boxes, &1)))
    end
  end

  # `{x, by}` when boxes `a` and `b` sit side by side with a gap under `need`: the right one's
  # place and how far it must move; else `nil`.
  defp short(%{} = a, %{} = b, need) when a != b do
    {left, right} = if a.x <= b.x, do: {a, b}, else: {b, a}
    gap = right.x - left.x - left.w
    level? = left.y < right.y + right.h and right.y < left.y + left.h

    if gap >= 0 and level? and gap < need, do: {right.x, need - gap}
  end

  defp short(_a, _b, _need), do: nil

  # Every container from the right one of two side-by-side containers a new labelled edge joins
  # on, moved right until the gap between them holds the label.
  defp widened(graph, boxes, edge_ids, opts) do
    parents = Map.new(graph.containers, &{&1.id, &1.parent})
    home = Map.new(graph.nodes, &{&1.id, &1.container})

    tops = fn id -> boxes[outermost(parents, Map.get(home, id, id))] end

    shifts =
      for %{id: id} = edge <- graph.edges,
          id in edge_ids,
          label = label_text(edge, opts),
          is_binary(label) and label != "",
          shift = short(tops.(edge.from), tops.(edge.to), label_width(label) + 64),
          do: shift

    case shifts do
      [] ->
        []

      shifts ->
        {from_x, by} = Enum.max_by(shifts, &elem(&1, 1))

        for {id, box} <- Enum.sort(boxes),
            box.x >= from_x,
            do: %{kind: :place, id: id, x: box.x + by, y: box.y}
    end
  end

  defp grown(boxes, moved) do
    moved
    |> Enum.reduce(boxes, fn id, acc ->
      acc
      |> Place.pushed(id, @gap_y)
      |> Enum.reduce(acc, fn {pushed, y}, acc -> Map.update!(acc, pushed, &%{&1 | y: y}) end)
    end)
    |> Enum.flat_map(fn {id, box} ->
      if box.y != boxes[id].y, do: [%{kind: :place, id: id, x: box.x, y: box.y}], else: []
    end)
    |> Enum.sort_by(& &1.id)
  end

  defp dropped(boxes, moved) do
    {ops, _boxes} =
      Enum.flat_map_reduce(moved, boxes, fn id, acc ->
        box = Map.fetch!(acc, id)
        others = acc |> Map.delete(id) |> Map.values()

        case Place.hits({box.x, box.y}, {box.w, box.h}, others, @settle) do
          [] ->
            {[], acc}

          _crowded ->
            {x, y} = Place.free({box.x, box.y}, {box.w, box.h}, others, gap: @gap_y)
            {[%{kind: :place, id: id, x: x, y: y}], Map.put(acc, id, %{box | x: x, y: y})}
        end
      end)

    ops
  end

  @doc """
  `ops` (op params, the way `MishkaCmsBuilder.DocumentSession.apply_ops/4` takes them) with the
  `place` ops the kind's layout (`opts[:layout]`, this module when unset) answers to make room
  after them: a container on the stage the ops placed is `settle/3`d as `:placed`, one they
  made taller as `:grew`, and the edges they added as `:joined`. When an op cannot be tried on `graph`, `ops` come back as they are, for
  the session to refuse.
  """
  @spec settled(Graph.t(), [map()], keyword()) :: [map()]
  def settled(%Graph{} = graph, ops, opts \\ []) do
    layout = Keyword.get(opts, :layout, __MODULE__)

    case tried(graph, ops) do
      {:ok, after_ops} ->
        before = boxes(graph, opts)
        later = boxes(after_ops, opts)
        tops = Enum.map(Graph.top(after_ops), & &1.id)

        placed =
          for id <- tops,
              was = before[id],
              now = later[id],
              {was.x, was.y} != {now.x, now.y},
              do: id

        grew = for id <- tops, was = before[id], now = later[id], now.h > was.h, do: id
        old = MapSet.new(graph.edges, & &1.id)
        joined = for %{id: id} <- after_ops.edges, not MapSet.member?(old, id), do: id

        made =
          layout.settle(after_ops, placed, Keyword.put(opts, :why, :placed)) ++
            layout.settle(after_ops, grew, Keyword.put(opts, :why, :grew))

        widened = layout.settle(after_ops, joined, Keyword.put(opts, :why, :joined))

        ops ++ Enum.uniq_by(made, & &1.id) ++ widened

      :error ->
        ops
    end
  end

  defp tried(graph, ops) do
    Enum.reduce_while(ops, {:ok, graph}, fn params, {:ok, acc} ->
      with {:ok, op} <- Op.build(params),
           {:ok, next} <- applied(Op.apply_to(op, acc)) do
        {:cont, {:ok, next}}
      else
        _refused -> {:halt, :error}
      end
    end)
  end

  defp applied({:ok, graph}), do: {:ok, graph}
  defp applied({:ok, graph, _id}), do: {:ok, graph}
  defp applied(refused), do: refused

  @doc """
  The text an edge's label shows, which the router and the layout make room for: what
  `opts[:label_text]` (a function of the edge, `MishkaCmsBuilder.Graph.Scene.options/1` sets it
  from the kind) answers, else the edge's own `label`.
  """
  @spec label_text(map(), keyword()) :: String.t() | nil
  def label_text(edge, opts) do
    case Keyword.get(opts, :label_text) do
      text when is_function(text, 1) -> text.(edge)
      _none -> Map.get(edge, :label)
    end
  end

  @doc "The width of a label's pill for `text`, in stage pixels: an estimate from its length."
  @spec label_width(String.t()) :: pos_integer()
  def label_width(text), do: String.length(text) * 7 + 22

  @doc """
  `x` and `y` kept on a stage that can be drawn: at most #{@furthest} px from its zero point, to
  every side of it. Left of it and above it are places like any other.
  """
  @spec clamp(integer(), integer()) :: {integer(), integer()}
  def clamp(x, y) when is_integer(x) and is_integer(y), do: {reachable(x), reachable(y)}

  defp reachable(px), do: px |> max(-@furthest) |> min(@furthest)

  @doc """
  The graph with every container on the stage put in its place for Tidy up. Nodes and edges are
  untouched, and the result does not depend on where the containers were.

  With `direction: :right` (the default) the containers joined by edges go in columns, left to
  right by rank (`MishkaCmsBuilder.Graph.Layout.Order`), each column ordered to cut crossings,
  each container level with the mean of the containers that lead into it where the column has
  room. The gap after a column is #{@gap_x} px plus #{@lane} px per edge that leaves it there (at
  most #{@lanes} lanes), and wide enough for the two widest labels there side by side. The containers with no edge
  go in a row under the rest.

  With `direction: :down` ranks are rows, top to bottom, as a flow is drawn: a container sits
  centred under the containers that lead into it, so a join sits under the middle of its
  branches, and the containers of a row fed by the same ones stand side by side, centred under
  them, so a branch's targets sit either side of the line down from it.

  On `:down` the first container on the stage, in the graph's order, is where the graph starts (a
  workflow's Start): with no edge it still goes first, centred over the first rank, never in the
  row under the rest.

  An edge from a container to itself is an arc round its top right corner
  (`MishkaCmsBuilder.Graph.Route.SelfLoop`). The gaps hold one arc and its label; a container with
  more is placed with their room round it, and when a container's arcs would run past the stage's
  top, everything moves down until they fit.
  """
  @spec tidy(Graph.t(), keyword()) :: Graph.t()
  def tidy(%Graph{containers: containers} = graph, opts \\ []) do
    loops = loops(graph)
    boxes = graph |> boxes(opts) |> roomy(loops)
    links = Order.links(graph)
    linked = links |> Enum.flat_map(&Tuple.to_list/1) |> MapSet.new()
    tops = graph |> Graph.top() |> Enum.map(& &1.id)
    {joined, alone} = Enum.split_with(tops, &MapSet.member?(linked, &1))
    axis = axis(Keyword.get(opts, :direction, :right))
    {lead, alone} = lead(tops, alone, joined, axis)

    ranks = Order.ranks(joined, links)
    columns = Order.columns(joined, ranks, links)
    gaps = gaps(graph, columns, ranks, links, axis, opts)
    first = first_main(lead, boxes, axis)

    places =
      columns |> level(boxes, Order.forward(joined, links), gaps, axis, first) |> inside(axis)

    places = Map.merge(places, led(lead, boxes, columns, places, axis))
    places = places |> Map.merge(row(alone, boxes, places)) |> looped(loops)

    %{
      graph
      | containers:
          Enum.map(containers, fn container ->
            case Map.fetch(places, container.id) do
              {:ok, {x, y}} -> %{container | x: x, y: y}
              :error -> container
            end
          end)
    }
  end

  # How many edges run from each container on the stage to itself, for those that have one.
  defp loops(graph) do
    tops = graph |> Graph.top() |> MapSet.new(& &1.id)

    graph.edges
    |> Enum.filter(&(SelfLoop.self?(&1) and MapSet.member?(tops, &1.from)))
    |> Enum.frequencies_by(& &1.from)
  end

  # The room a container's arcs to itself take beyond the gaps every container already keeps,
  # which hold one arc and its label (`MishkaCmsBuilder.Graph.Route.SelfLoop.room/1`).
  defp extra(count) do
    room = SelfLoop.room(count)
    one = SelfLoop.room(1)
    %{top: room.top - one.top, right: room.right - one.right}
  end

  # The boxes Tidy up places: a container with more than one arc to itself is placed as a box
  # taller above it and wider on both sides (so its middle stays where it is), by their room.
  defp roomy(boxes, loops) do
    Enum.reduce(loops, boxes, fn {id, count}, acc ->
      %{top: top, right: right} = extra(count)
      Map.update!(acc, id, &%{&1 | h: &1.h + top, w: &1.w + 2 * right})
    end)
  end

  # The places of the containers back inside the room `roomy/2` gave them, and every place moved
  # down as far as a container's arcs need above it, when one sits too near the stage's top.
  defp looped(places, loops) do
    places =
      Map.new(places, fn {id, {x, y}} ->
        case Map.fetch(loops, id) do
          {:ok, count} -> {id, {x + extra(count).right, y + extra(count).top}}
          :error -> {id, {x, y}}
        end
      end)

    short =
      loops
      |> Enum.flat_map(fn {id, count} ->
        case Map.fetch(places, id) do
          {:ok, {_x, y}} -> [SelfLoop.room(count).top + @edge - y]
          :error -> []
        end
      end)
      |> Enum.max(fn -> 0 end)

    case short > 0 do
      true -> Map.new(places, fn {id, {x, y}} -> {id, {x, y + short}} end)
      false -> places
    end
  end

  # On `:down`, the first container on the stage, when no edge joins it and others are joined: it
  # leads.
  defp lead([first | _rest], alone, [_joined | _more], %{centre?: true}) do
    case first in alone do
      true -> {first, List.delete(alone, first)}
      false -> {nil, alone}
    end
  end

  defp lead(_tops, alone, _joined, _axis), do: {nil, alone}

  defp first_main(nil, _boxes, _axis), do: @edge
  defp first_main(id, boxes, axis), do: @edge + Map.fetch!(boxes[id], axis.main_size) + axis.gap

  # The leading container at the stage's start, centred across the first rank (on `:down`) or
  # level with its first container (on `:right`).
  defp led(nil, _boxes, _columns, _places, _axis), do: %{}

  defp led(id, boxes, [first | _rest], places, axis) do
    box = boxes[id]

    spans =
      Enum.map(first, fn other ->
        at = cross(places[other], axis)
        {at, at + Map.fetch!(boxes[other], axis.cross_size)}
      end)

    low = spans |> Enum.map(&elem(&1, 0)) |> Enum.min()
    high = spans |> Enum.map(&elem(&1, 1)) |> Enum.max()

    at =
      case axis.main do
        :y -> max(@edge, round((low + high - box.w) / 2))
        :x -> low
      end

    %{id => point(@edge, at, axis)}
  end

  defp led(id, _boxes, [], _places, axis), do: %{id => point(@edge, @edge, axis)}

  defp axis(:down),
    do: %{
      main: :y,
      cross: :x,
      main_size: :h,
      cross_size: :w,
      gap: @gap_y + @down_gap,
      apart: @apart_down,
      centre?: true
    }

  defp axis(_right),
    do: %{
      main: :x,
      cross: :y,
      main_size: :w,
      cross_size: :h,
      gap: @gap_x,
      apart: @gap_y,
      centre?: false
    }

  # The gap after each rank: the base, a lane per link that leaves the rank into the channel
  # (where its line turns), room for its labels.
  defp gaps(graph, columns, ranks, links, axis, opts) do
    labels = labels(graph, ranks, opts)
    leaving = Enum.frequencies_by(links, fn {from, to} -> min(ranks[from], ranks[to]) end)

    for rank <- 0..(length(columns) - 1)//1 do
      through = min(Map.get(leaving, rank, 0), @lanes)

      widest =
        labels
        |> Enum.filter(fn {low, _width} -> low == rank end)
        |> Enum.map(&elem(&1, 1))
        |> Enum.sort(:desc)
        |> Enum.take(2)
        |> Enum.sum()

      room = if axis.main == :x and widest > 0, do: widest + 96, else: 0
      max(axis.gap + @lane * through, room)
    end
  end

  # `{rank the label's channel starts at, width}` of every labelled edge between neighbouring ranks.
  defp labels(graph, ranks, opts) do
    parents = Map.new(graph.containers, &{&1.id, &1.parent})
    home = Map.new(graph.nodes, &{&1.id, &1.container})

    for %{from: from, to: to} = edge <- graph.edges,
        label = label_text(edge, opts),
        is_binary(label) and label != "",
        a = ranks[outermost(parents, Map.get(home, from, from))],
        b = ranks[outermost(parents, Map.get(home, to, to))],
        a != nil and b != nil and abs(a - b) == 1,
        do: {min(a, b), label_width(label)}
  end

  defp outermost(parents, id) do
    case parents do
      %{^id => nil} -> id
      %{^id => parent} -> outermost(parents, parent)
      _gone -> nil
    end
  end

  # Each rank at its place along the main axis, each container in it where it wants to be across:
  # at the mean place of the containers leading into it (their middles on `:down`, their tops on
  # `:right`), or right after the one before it in its rank when nothing leads into it. On `:down`
  # containers that would overlap are pulled into one block, placed at the mean of what its members
  # want, so siblings stand side by side round their source rather than all on one side of it.
  defp level(columns, boxes, forward, gaps, axis, first) do
    sources = Enum.group_by(forward, &elem(&1, 1), &elem(&1, 0))

    {places, _main} =
      columns
      |> Enum.zip(gaps ++ [0])
      |> Enum.reduce({%{}, first}, fn {column, gap}, {places, main} ->
        placed =
          column
          |> wanted(boxes, sources, places, axis)
          |> blocks(axis)
          |> Enum.map(fn {id, at} -> {id, point(main, at, axis)} end)

        size = column |> Enum.map(&Map.fetch!(boxes[&1], axis.main_size)) |> Enum.max(fn -> 0 end)
        {Map.merge(places, Map.new(placed)), main + size + gap}
      end)

    places
  end

  # `{id, size, wanted}` of each container of a rank, in its order.
  defp wanted(column, boxes, sources, places, axis) do
    {items, _cursor} =
      Enum.map_reduce(column, @edge, fn id, cursor ->
        size = Map.fetch!(boxes[id], axis.cross_size)

        want =
          case sources |> Map.get(id, []) |> Enum.filter(&is_map_key(places, &1)) do
            [] ->
              cursor

            fed ->
              round(
                Enum.sum_by(fed, &anchor(places[&1], boxes[&1], axis)) / length(fed) -
                  lift(size, axis)
              )
          end

        {{id, size, want}, max(want, cursor) + size + axis.apart}
      end)

    items
  end

  defp anchor({x, _y}, box, %{centre?: true}), do: x + box.w / 2
  defp anchor({_x, y}, _box, _axis), do: y

  defp lift(size, %{centre?: true}), do: size / 2
  defp lift(_size, _axis), do: 0

  # The containers of a rank placed apart. On `:down` overlapping ones are merged into blocks each
  # at the mean of what its members want (pool adjacent violators), and a block may start before
  # the stage's edge: `inside/2` moves every place in afterwards, so a branch keeps its shape round
  # its source. On `:right` each goes where it wants or right after the one before it.
  defp blocks(items, %{centre?: true, apart: apart}) do
    items
    |> Enum.reduce([], fn item, acc -> merge([block([item]) | acc], apart) end)
    |> Enum.reverse()
    |> Enum.flat_map_reduce(nil, fn %{items: members, start: start}, cursor ->
      at = max(round(start), cursor || round(start))
      Enum.map_reduce(members, at, fn {id, size, _want}, x -> {{id, x}, x + size + apart} end)
    end)
    |> elem(0)
  end

  defp blocks(items, %{apart: apart}) do
    items
    |> Enum.map_reduce(@edge, fn {id, size, want}, cursor ->
      at = max(round(want), cursor)
      {{id, at}, at + size + apart}
    end)
    |> elem(0)
  end

  defp block(items), do: %{items: items}

  defp merge([last | rest], apart), do: merged([placed_block(last, apart) | rest], apart)

  defp merged([last, before | rest], apart) do
    case before.start + before.size + apart > last.start do
      true -> merged([placed_block(%{items: before.items ++ last.items}, apart) | rest], apart)
      false -> [last, before | rest]
    end
  end

  defp merged(blocks, _apart), do: blocks

  defp placed_block(%{items: items}, apart) do
    {offsets, size} =
      Enum.map_reduce(items, 0, fn {_id, item_size, _want}, at -> {at, at + item_size + apart} end)

    start =
      items
      |> Enum.zip(offsets)
      |> Enum.sum_by(fn {{_id, _size, want}, offset} -> want - offset end)
      |> Kernel./(length(items))

    %{items: items, start: start, size: size - apart}
  end

  # Every place moved across by the same amount so the first one across sits at the stage's edge.
  defp inside(places, _axis) when map_size(places) == 0, do: places

  defp inside(places, axis) do
    low = places |> Map.values() |> Enum.map(&cross(&1, axis)) |> Enum.min()
    Map.new(places, fn {id, {x, y}} -> {id, shift({x, y}, @edge - low, axis)} end)
  end

  defp shift({x, y}, by, %{cross: :x}), do: {x + by, y}
  defp shift({x, y}, by, _axis), do: {x, y + by}

  defp cross({x, _y}, %{cross: :x}), do: x
  defp cross({_x, y}, _axis), do: y

  defp point(main, cross, %{main: :x}), do: {main, cross}
  defp point(main, cross, _axis), do: {cross, main}

  # The containers with no edge, in a row under everything placed.
  defp row(ids, boxes, places) do
    bottom =
      places
      |> Enum.map(fn {id, {_x, y}} -> y + boxes[id].h + @gap_y end)
      |> Enum.max(fn -> @edge end)

    {row, _x} =
      Enum.map_reduce(ids, @edge, fn id, x -> {{id, {x, bottom}}, x + boxes[id].w + @gap_y} end)

    Map.new(row)
  end
end
