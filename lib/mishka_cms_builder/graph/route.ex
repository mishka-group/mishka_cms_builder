# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Route do
  @moduledoc """
  The router of a graph canvas: the square-cornered line of every edge between two boxes
  (`MishkaCmsBuilder.Graph.Layout.box/3`), worked out on the server.

  ## The router contract

  A kind names its own router with the `graph` option `router`; this module is the builder's, used
  when it names none. A router answers two functions, the callbacks below:

    * `routes(input, opts)`: every edge of `input` that can be drawn, as `%{edge_id => t()}`;
    * `route(edge, input, opts)`: one edge's line, or `nil` when one of its ends has no box.

  `input` is `%{boxes: %{id => box}, edges: [edge]}`: the box of every container and node on the
  stage, and the edges to route. `opts` carries the kind's `ports` and `edge` options, and
  `:width`. A line (`t()`) is the list of its `points`, from the source's port to the target's,
  every leg horizontal or vertical; its SVG `d`; the `from_side` and `to_side` it leaves and
  enters by; where its `label` sits; and its `shape`. `PbGraph` stretches a line by its points and
  sides while a card is dragged, so a router's first and last legs are normal to their sides.

  ## The builder's router

  An edge leaves and enters by the sides of its two boxes that face each other
  (`MishkaCmsBuilder.Graph.Route.Sides`): right to left, left to right, bottom to top or top to
  bottom. A port on a left or right side sits on the box's header line, so a card that grows
  moves none of its side ports. Edges that share a side each get their own slot on it, in the
  order of their other ends (`MishkaCmsBuilder.Graph.Route.Slots`). A line turns halfway between
  the two ports. Two boxes too close to turn between, and an edge from a box to itself, take the
  outer lane: out of one side, along the outside of both boxes, and back into the same side
  (`shape: :loop`). Two edges each way between the same two boxes never share a pair of sides,
  and a loop (an edge with `tone: :loop` or a `max_visits` cap) never runs back along the row:
  the one that runs against the row (or column) takes the outer lane under (or beside) both
  boxes (`MishkaCmsBuilder.Graph.Route.Sides.separate/2`), so a loop back and the pipe it
  returns along are far apart, each with room for its label.

  Every line runs straight out of its port for the kind's `edge stub` (16 px) before it turns, so
  an arrow head never lies along a card's border, and its corners are rounded by `edge corner`
  (6 px) in its `d`. Its `points` stay the square corners, which `PbGraph` stretches.

  No line runs through a card that is not one of its ends, with the kind's `edge air` (12 px) to
  spare, when such a line exists: an elbow that hits a card turns elsewhere, or the line is
  searched for round the cards (`MishkaCmsBuilder.Graph.Route.Search`, `shape: :around`). When
  none is found the elbow is drawn: an edge always has a line. `input` may name the boxes to keep
  clear of as `obstacles` (ids); without it, every box no other box holds.

  Lines whose middle legs lie in one channel are spread into lanes `edge lane` (8 px) apart
  (`MishkaCmsBuilder.Graph.Route.Lanes`).

  A label sits on its line's longest free leg, off every card and every other label
  (`MishkaCmsBuilder.Graph.Route.Label`).
  """
  alias MishkaCmsBuilder.Graph.Edge
  alias MishkaCmsBuilder.Graph.Layout
  alias MishkaCmsBuilder.Graph.Route.Label
  alias MishkaCmsBuilder.Graph.Route.Lanes
  alias MishkaCmsBuilder.Graph.Route.Search
  alias MishkaCmsBuilder.Graph.Route.Sides
  alias MishkaCmsBuilder.Graph.Route.Slots

  @typedoc "A side of a box an edge leaves or enters by."
  @type side :: :left | :right | :top | :bottom

  @typedoc "An edge's line: its points, its SVG `d`, its sides, its shape and where its label sits."
  @type t :: %{
          points: [{integer(), integer()}],
          d: String.t(),
          from_side: side(),
          to_side: side(),
          shape: atom(),
          label: {number(), number()}
        }

  @typedoc """
  What a router routes: the box of every card by its id, the edges, and, when the caller knows
  them, the ids of the outermost cards a line keeps clear of (`obstacles`).
  """
  @type input :: %{
          required(:boxes) => %{String.t() => Layout.box()},
          required(:edges) => [Edge.t()],
          optional(:obstacles) => [String.t()]
        }

  @doc "Every edge of `input` whose two ends have a box, by its id."
  @callback routes(input(), keyword()) :: %{String.t() => t()}

  @doc "The line of `edge`, or `nil` when one of its ends has no box."
  @callback route(Edge.t(), input(), keyword()) :: t() | nil

  @doc """
  Every edge of `input` whose two ends have a box, by its id: each end on its own slot of its
  side (`MishkaCmsBuilder.Graph.Route.Slots`).
  """
  @spec routes(input(), keyword()) :: %{String.t() => t()}
  def routes(%{edges: edges, boxes: boxes} = input, opts \\ []) do
    plans = edges |> Enum.flat_map(&plan(&1, boxes, opts)) |> Sides.separate(opts)
    ports = Slots.assign(plans, opts)
    outer = outermost(input)

    index = Search.index(outer, opts)
    drawn = Map.new(plans, &{&1.id, draw(&1, Map.fetch!(ports, &1.id), index, opts)})
    spread = drawn |> Map.new(fn {id, line} -> {id, line.points} end) |> Lanes.spread(opts, outer)

    labels =
      plans
      |> Enum.map(&{&1.id, Map.fetch!(spread, &1.id), &1.label})
      |> Label.place(outer)

    Map.new(drawn, fn {id, line} ->
      {id, finish(%{line | points: Map.fetch!(spread, id)}, Map.fetch!(labels, id), opts)}
    end)
  end

  # The boxes a line keeps clear of: the ones `input` names as `obstacles`, else every box no
  # other box holds.
  defp outermost(%{obstacles: ids, boxes: boxes}), do: Enum.flat_map(ids, &List.wrap(boxes[&1]))

  defp outermost(%{boxes: boxes}) do
    all = Map.values(boxes)
    Enum.reject(all, fn box -> Enum.any?(all, &(&1 != box and holds?(&1, box))) end)
  end

  defp holds?(outer, box),
    do:
      outer.x <= box.x and outer.y <= box.y and outer.x + outer.w >= box.x + box.w and
        outer.y + outer.h >= box.y + box.h

  @doc """
  The line of `edge` between its two boxes, or `nil` when one of its ends has none, routed as if
  it were the only edge.
  """
  @spec route(Edge.t(), input(), keyword()) :: t() | nil
  def route(edge, %{boxes: boxes}, opts \\ []) do
    %{boxes: boxes, edges: [edge]} |> routes(opts) |> Map.get(edge.id)
  end

  @doc "The line from box `from` to box `to`, by the sides that face each other."
  @spec path(Layout.box(), Layout.box(), keyword()) :: t()
  def path(from, to, opts \\ []) do
    plan = %{
      id: "",
      label: nil,
      from_id: "from",
      to_id: "to",
      from: from,
      to: to,
      sides: Sides.pick(from, to, opts)
    }

    plan = if from == to, do: %{plan | to_id: "from"}, else: plan

    line = draw(plan, Map.fetch!(Slots.assign([plan], opts), ""), Search.index([], opts), opts)
    finish(line, Label.middle(line.points), opts)
  end

  defp plan(%{id: id, from: from, to: to} = edge, boxes, opts) do
    case boxes do
      %{^from => from_box, ^to => to_box} ->
        [
          %{
            id: id,
            from_id: from,
            to_id: to,
            from: from_box,
            to: to_box,
            label: Layout.label_text(edge, opts),
            loop: loop?(edge),
            sides: Sides.pick(from_box, to_box, opts)
          }
        ]

      _unplaced ->
        []
    end
  end

  # A loop: an edge that sends the run back, with a cap on its rounds.
  defp loop?(edge), do: Map.get(edge, :tone) == :loop or is_integer(Map.get(edge, :max_visits))

  defp draw(%{sides: {out, into} = sides} = plan, {start, stop}, index, opts) do
    stub = Sides.number(opts, :stub)
    from_stub = ahead(start, out, stub)
    to_stub = ahead(stop, into, stub)
    boxes = {plan.from, plan.to}

    {elbow, turn} =
      case Sides.outer?(sides) do
        true -> outer(from_stub, to_stub, out, boxes, stub)
        false -> elbow(from_stub, to_stub, sides, boxes, stub)
      end

    field = Search.field(index, plan.from, plan.to, [from_stub, to_stub])

    {how, middle} =
      Search.around(from_stub, to_stub, elbow, turn, field, sides) ||
        {:elbow, elbow.(elem(turn, 1))}

    points = simplify([start | middle] ++ [stop])

    shape =
      cond do
        how == :searched -> :around
        Sides.outer?(sides) -> :loop
        out in [:left, :right] -> :side
        true -> :down
      end

    %{points: points, from_side: out, to_side: into, shape: shape}
  end

  defp finish(%{points: points} = line, label, opts),
    do: line(points, line.from_side, line.to_side, line.shape, label, opts)

  defp ahead({x, y}, side, by) do
    {nx, ny} = Sides.normal(side)
    {x + nx * by, y + ny * by}
  end

  # From the end of one stub to the end of the other, as a function of where it turns, and
  # where it turns first: halfway when the ends face each other, else round the boxes' far side.
  defp elbow({sx, sy}, {tx, ty}, {out, _into}, boxes, stub) when out in [:left, :right] do
    case (out == :right and tx >= sx) or (out == :left and tx <= sx) do
      true -> {&[{sx, sy}, {&1, sy}, {&1, ty}, {tx, ty}], {:x, div(sx + tx, 2)}}
      false -> {&[{sx, sy}, {sx, &1}, {tx, &1}, {tx, ty}], {:y, between(boxes, :y, stub)}}
    end
  end

  defp elbow({sx, sy}, {tx, ty}, {out, _into}, boxes, stub) do
    case (out == :bottom and ty >= sy) or (out == :top and ty <= sy) do
      true -> {&[{sx, sy}, {sx, &1}, {tx, &1}, {tx, ty}], {:y, div(sy + ty, 2)}}
      false -> {&[{sx, sy}, {&1, sy}, {&1, ty}, {tx, ty}], {:x, between(boxes, :x, stub)}}
    end
  end

  # A line across `axis` that clears both boxes: the middle of the gap between them, or past the
  # far side of both when they overlap on that axis.
  defp between({a, b}, axis, stub) do
    size = if axis == :y, do: :h, else: :w
    {first, second} = if Map.fetch!(a, axis) <= Map.fetch!(b, axis), do: {a, b}, else: {b, a}
    first_end = Map.fetch!(first, axis) + Map.fetch!(first, size)

    case Map.fetch!(second, axis) - first_end do
      gap when gap > 0 -> first_end + div(gap, 2)
      _overlap -> max(first_end, Map.fetch!(second, axis) + Map.fetch!(second, size)) + stub
    end
  end

  defp outer({sx, sy}, {tx, ty}, side, {a, b}, stub) do
    across = &[{sx, sy}, {&1, sy}, {&1, ty}, {tx, ty}]
    along = &[{sx, sy}, {sx, &1}, {tx, &1}, {tx, ty}]

    case side do
      :right -> {across, {:x, max(max(a.x + a.w, b.x + b.w) + stub, max(sx, tx))}}
      :left -> {across, {:x, max(min(min(a.x, b.x) - stub, min(sx, tx)), 0)}}
      :bottom -> {along, {:y, max(max(a.y + a.h, b.y + b.h) + stub, max(sy, ty))}}
      :top -> {along, {:y, max(min(min(a.y, b.y) - stub, min(sy, ty)), 0)}}
    end
  end

  @doc """
  `points` with the repeated points and the corners that do not turn taken out, so every point
  left is an end or a real turn.
  """
  @spec simplify([{integer(), integer()}]) :: [{integer(), integer()}]
  def simplify(points) do
    points
    |> Enum.dedup()
    |> drop_straight([])
  end

  defp drop_straight([a, b, c | rest], kept) do
    case straight?(a, b, c) do
      true -> drop_straight([a, c | rest], kept)
      false -> drop_straight([b, c | rest], [a | kept])
    end
  end

  defp drop_straight(tail, kept), do: Enum.reverse(kept, tail)

  defp straight?({x, _}, {x, _}, {x, _}), do: true
  defp straight?({_, y}, {_, y}, {_, y}), do: true
  defp straight?(_a, _b, _c), do: false

  @doc """
  The SVG `d` of a line through `points`: a move to the first, then one `H` or `V` per leg, or an
  `L` for a leg that is neither. With a `corner` radius above 0 each turn is rounded by a
  quadratic curve, never wider than half of either leg it joins.
  """
  @spec d([{integer(), integer()}], non_neg_integer()) :: String.t()
  def d(points, corner \\ 0)

  def d([{x, y} | rest], 0) do
    {legs, _at} = Enum.map_reduce(rest, {x, y}, &{leg(&2, &1), &1})
    Enum.join(["M#{x} #{y}" | legs], " ")
  end

  def d([first | _rest] = points, corner) do
    {x, y} = first

    turns =
      points
      |> Enum.chunk_every(3, 1, :discard)
      |> Enum.flat_map(fn [a, b, c] -> rounded(a, b, c, corner) end)

    {legs, _at} = Enum.map_reduce(turns ++ [{:to, List.last(points)}], {x, y}, &step/2)
    Enum.join(["M#{x} #{y}" | legs], " ")
  end

  defp rounded(a, {bx, by} = b, c, corner) do
    r = Enum.min([corner, div(span(a, b), 2), div(span(b, c), 2)])
    {ix, iy} = toward(b, a, r)
    {ox, oy} = toward(b, c, r)
    [{:to, {ix, iy}}, {:curve, {bx, by}, {ox, oy}}]
  end

  defp step({:to, point}, at), do: {leg(at, point), point}
  defp step({:curve, {cx, cy}, {x, y}}, _at), do: {"Q#{cx} #{cy} #{x} #{y}", {x, y}}

  defp span({x1, y1}, {x2, y2}), do: abs(x1 - x2) + abs(y1 - y2)

  defp toward({x, y}, {tx, ty}, r), do: {x + sign(tx - x) * r, y + sign(ty - y) * r}

  defp sign(n) when n > 0, do: 1
  defp sign(n) when n < 0, do: -1
  defp sign(_n), do: 0

  defp leg({_x, y}, {to_x, y}), do: "H#{to_x}"
  defp leg({x, _y}, {x, to_y}), do: "V#{to_y}"
  defp leg(_from, {to_x, to_y}), do: "L#{to_x} #{to_y}"

  defp line(points, from_side, to_side, shape, label, opts),
    do: %{
      points: points,
      d: d(points, Sides.number(opts, :corner)),
      from_side: from_side,
      to_side: to_side,
      shape: shape,
      label: label
    }
end
