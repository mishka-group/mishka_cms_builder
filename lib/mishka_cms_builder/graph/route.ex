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
  the two ports. Two boxes too close to turn between take the outer lane: out of one side, along
  the outside of both boxes, and back into the same side (`shape: :loop`); under both boxes when
  its two ports lie on one line. An edge from a box to
  itself is an arc round the box's top right corner, out of its right side under the header and
  into its top, its label on the arc above the box (`shape: :self`,
  `MishkaCmsBuilder.Graph.Route.SelfLoop`); it is routed after the other lines, its far leg moved
  clear of theirs, and the other labels keep off its label. Two edges each way between the same two boxes never share a pair of sides,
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

  A label sits on its line's longest free leg, off every card, every other label and, given
  room, every other line and its bends (`MishkaCmsBuilder.Graph.Route.Label`): lines that leave
  one port together each keep their label on the stretch that is their own.

  ## A shared trunk

  In a graph that flows down (`direction: :down`) the lines that leave one port together (a
  branch out of a card's foot) run down one trunk first, 40 px, and only then split, each to
  its own side, as the design draws a decision's two outcomes; the lines that enter one port
  together (a join) meet on a trunk over it the same way. A line's `trunks` are those shared
  stretches, `[{start, end}]`, which the canvas draws once each in the plain tone, so the trunk
  reads as the pipes' common part and each branch keeps its own colour and its label: a label is
  placed on the line with its trunks left off.

  ## A line set by hand

  An edge's `data` may hold a `"route"` (`route_of/1`) an admin set on the canvas: `"from"` and
  `"to"` pin the side it leaves and enters by (`"left"`, `"right"`, `"top"` or `"bottom"`, one the
  kind's `ports` allows), and `"bend"` moves the leg where it turns that many pixels across itself,
  from where the router would turn it. A pinned line keeps its sides when its cards move, and a
  bent one is drawn as its elbow, not searched round the cards, so it stays where it was put. An
  edge with no `"route"` is routed as above.
  """
  alias MishkaCmsBuilder.Graph.Edge
  alias MishkaCmsBuilder.Graph.Layout
  alias MishkaCmsBuilder.Graph.Route.Label
  alias MishkaCmsBuilder.Graph.Route.Lanes
  alias MishkaCmsBuilder.Graph.Route.Search
  alias MishkaCmsBuilder.Graph.Route.SelfLoop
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
          label: {number(), number()},
          trunks: [{{integer(), integer()}, {integer(), integer()}}]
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
    {loops, edges} = Enum.split_with(edges, &SelfLoop.self?/1)
    plans = edges |> Enum.flat_map(&plan(&1, boxes, opts)) |> Sides.separate(opts)
    ports = Slots.assign(plans, opts)
    outer = outermost(input)

    plans = trunked(plans, ports, opts)
    index = Search.index(outer, opts)
    drawn = Map.new(plans, &{&1.id, draw(&1, Map.fetch!(ports, &1.id), index, opts)})
    bent = for %{id: id, bend: bend} <- plans, is_integer(bend), into: MapSet.new(), do: id

    spread =
      drawn
      |> Map.new(fn {id, line} -> {id, line.points} end)
      |> Lanes.spread(opts, outer)
      |> Map.new(fn {id, points} ->
        {id, if(MapSet.member?(bent, id), do: drawn[id].points, else: points)}
      end)

    trunks = Map.new(plans, &{&1.id, trunks(&1, Map.fetch!(spread, &1.id))})
    texts = Map.new(loops, &{&1.id, Layout.label_text(&1, opts)})
    arcs = SelfLoop.arcs(loops, boxes, texts, Map.values(spread))

    labels =
      plans
      |> Enum.map(fn plan ->
        own = branch(Map.fetch!(spread, plan.id), Map.fetch!(trunks, plan.id))
        {plan.id, unshared(own, spread, plan.id), plan.label}
      end)
      |> Label.place(
        outer,
        Enum.map(arcs, fn {id, arc} -> {arc.label, texts[id]} end),
        Map.merge(spread, Map.new(arcs, fn {id, arc} -> {id, arc.points} end))
      )

    drawn
    |> Map.new(fn {id, line} ->
      line = finish(%{line | points: Map.fetch!(spread, id)}, Map.fetch!(labels, id), opts)
      {id, %{line | trunks: Map.fetch!(trunks, id)}}
    end)
    |> Map.merge(
      Map.new(arcs, fn {id, arc} ->
        {id, line(arc.points, :right, arc.side, :self, arc.label, opts)}
      end)
    )
  end

  @trunk 40

  # Each plan marked with the ends it shares with another line on a top or bottom port of a graph
  # that flows down: `trunk: {from_shared?, to_shared?}`.
  defp trunked(plans, ports, opts) do
    case Keyword.get(opts, :direction) do
      :down ->
        starts = port_uses(plans, ports, 0)
        stops = port_uses(plans, ports, 1)

        Enum.map(plans, fn %{id: id, sides: {out, into}} = plan ->
          {start, stop} = Map.fetch!(ports, id)
          Map.put(plan, :trunk, {shared?(starts, out, start), shared?(stops, into, stop)})
        end)

      _flow ->
        plans
    end
  end

  # How many lines use each `{side, point}` at their start (`which` 0) or their end (1).
  defp port_uses(plans, ports, which) do
    plans
    |> Enum.map(fn %{id: id, sides: sides} ->
      {elem(sides, which), elem(Map.fetch!(ports, id), which)}
    end)
    |> Enum.frequencies()
  end

  defp shared?(uses, side, at), do: side in [:top, :bottom] and Map.get(uses, {side, at}, 0) > 1

  # The stretches of `points` a line shares with the others on its port: the first `@trunk` px of
  # its first leg when it shares its start, the last of its last leg when it shares its end.
  defp trunks(%{trunk: {from?, to?}}, points) do
    head = if from?, do: [cut(points)], else: []

    tail =
      if to?, do: [points |> Enum.reverse() |> cut() |> then(fn {a, b} -> {b, a} end)], else: []

    head ++ tail
  end

  defp trunks(_plan, _points), do: []

  defp cut([{x, y} = start, {nx, ny} | _rest]) do
    by = min(@trunk, abs(nx - x) + abs(ny - y))
    {start, {x + sign(nx - x) * by, y + sign(ny - y) * by}}
  end

  # `points` with its trunks left off, where its label may sit.
  defp branch(points, []), do: points

  defp branch(points, trunks) do
    Enum.reduce(trunks, points, fn
      {start, stop}, [start | rest] ->
        [stop | rest]

      {start, stop}, line ->
        if List.last(line) == stop, do: List.replace_at(line, -1, start), else: line
    end)
  end

  # `points` without the legs at its end that another line runs along too (the track lines to one
  # group share), so its label sits on the stretch that is its own; at least one leg stays.
  defp unshared(points, lines, id) do
    others = for {other, points} <- lines, other != id, do: points

    case Enum.dedup(points) do
      [_a, _b | _rest] = line -> unshared(line, Enum.flat_map(others, &legs/1))
      _a_point -> points
    end
  end

  defp unshared([_a, _b] = points, _others), do: points

  defp unshared(points, others) do
    [last, previous | _rest] = Enum.reverse(points)

    case Enum.any?(others, &along?(&1, {previous, last})) do
      true -> points |> Enum.drop(-1) |> unshared(others)
      false -> points
    end
  end

  defp legs(points),
    do: points |> Enum.chunk_every(2, 1, :discard) |> Enum.map(fn [a, b] -> {a, b} end)

  # Whether two legs lie on one line and overlap along it.
  defp along?({{x, y1}, {x, y2}}, {{x, y3}, {x, y4}}),
    do: min(y1, y2) < max(y3, y4) and min(y3, y4) < max(y1, y2)

  defp along?({{x1, y}, {x2, y}}, {{x3, y}, {x4, y}}),
    do: min(x1, x2) < max(x3, x4) and min(x3, x4) < max(x1, x2)

  defp along?(_leg, _other), do: false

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
        route = route_of(edge)
        {out, into} = Sides.pick(from_box, to_box, opts)
        allowed = Sides.allowed(opts)
        sides = {side(route["from"], allowed) || out, side(route["to"], allowed) || into}

        [
          %{
            id: id,
            from_id: from,
            to_id: to,
            from: from_box,
            to: to_box,
            label: Layout.label_text(edge, opts),
            loop: loop?(edge),
            pinned: is_map_key(route, "from") or is_map_key(route, "to"),
            bend: bend(route["bend"]),
            sides: sides
          }
        ]

      _unplaced ->
        []
    end
  end

  @doc """
  The route an admin set on `edge` by hand (its `data`'s `"route"`), with text keys: `"from"`,
  `"to"` and `"bend"` as the moduledoc says, each left out when not set. `%{}` for an edge routed
  on its own.
  """
  @spec route_of(map()) :: %{optional(String.t()) => term()}
  def route_of(edge) do
    case Map.get(edge, :data) do
      %{} = data ->
        Map.new(data["route"] || %{}, fn {k, v} -> {to_string(k), v} end)

      _none ->
        %{}
    end
  end

  defp side(name, allowed) when is_binary(name),
    do: Enum.find(allowed, &(Atom.to_string(&1) == name))

  defp side(name, allowed) when is_atom(name) and not is_nil(name),
    do: if(name in allowed, do: name)

  defp side(_name, _allowed), do: nil

  defp bend(by) when is_integer(by) and by != 0, do: by
  defp bend(by) when is_float(by), do: bend(round(by))
  defp bend(_by), do: nil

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

    turn = trunk_turn(turn, Map.get(plan, :trunk), {start, stop}, sides)
    {how, middle} = middle(plan, {from_stub, to_stub}, {elbow, turn}, index, sides)
    points = simplify([start | middle] ++ [stop])

    %{points: points, from_side: out, to_side: into, shape: shape(how, sides, out)}
  end

  # The line between its stubs: turned by the bend set by hand, else round the cards in its way,
  # else where it turns.
  defp middle(%{bend: by}, _stubs, {elbow, turn}, _index, _sides) when is_integer(by),
    do: {:elbow, elbow.(elem(turn, 1) + by)}

  defp middle(plan, {from_stub, to_stub}, {elbow, turn}, index, sides) do
    field = Search.field(index, plan.from, plan.to, [from_stub, to_stub])

    Search.around(from_stub, to_stub, elbow, turn, field, sides) ||
      {:elbow, elbow.(elem(turn, 1))}
  end

  defp shape(:searched, _sides, _out), do: :around

  defp shape(_how, sides, out) do
    cond do
      Sides.outer?(sides) -> :loop
      out in [:left, :right] -> :side
      true -> :down
    end
  end

  # Where a line with a shared trunk turns: `@trunk` px out of its shared port, when that is still
  # between its two ends, else where it would turn alone.
  defp trunk_turn({:y, _at} = turn, trunk, {{_sx, sy}, {_tx, ty}}, sides) do
    case trunk_y(trunk, sides, sy, ty) do
      y when is_integer(y) and y > min(sy, ty) and y < max(sy, ty) -> {:y, y}
      _none -> turn
    end
  end

  defp trunk_turn(turn, _trunk, _ends, _sides), do: turn

  defp trunk_y({true, _to?}, {:bottom, _into}, sy, _ty), do: sy + @trunk
  defp trunk_y({true, _to?}, {:top, _into}, sy, _ty), do: sy - @trunk
  defp trunk_y({_from?, true}, {_out, :top}, _sy, ty), do: ty - @trunk
  defp trunk_y({_from?, true}, {_out, :bottom}, _sy, ty), do: ty + @trunk
  defp trunk_y(_trunk, _sides, _sy, _ty), do: nil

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

  # Two ports on one line leave the lane no room beside the boxes: it would run back over its own
  # stubs, so it goes under both boxes (beside both, for a top or a bottom side).
  defp outer({_sx, y} = from, {_tx, y} = to, side, boxes, stub) when side in [:left, :right],
    do: wrapped(from, to, side, boxes, stub)

  defp outer({x, _sy} = from, {x, _ty} = to, side, boxes, stub) when side in [:top, :bottom],
    do: wrapped(from, to, side, boxes, stub)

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

  defp wrapped({sx, sy}, {tx, ty}, side, {a, b}, stub) when side in [:left, :right],
    do: {
      &[{sx, sy}, {sx, &1}, {tx, &1}, {tx, ty}],
      {:y, max(a.y + a.h, b.y + b.h) + stub}
    }

  defp wrapped({sx, sy}, {tx, ty}, _side, {a, b}, stub),
    do: {
      &[{sx, sy}, {&1, sy}, {&1, ty}, {tx, ty}],
      {:x, max(a.x + a.w, b.x + b.w) + stub}
    }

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
      label: label,
      trunks: []
    }
end
