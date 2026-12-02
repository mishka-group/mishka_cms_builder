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
  (`shape: :loop`).

  The label sits at the middle of the line's middle stretch.
  """
  alias MishkaCmsBuilder.Graph.Edge
  alias MishkaCmsBuilder.Graph.Layout
  alias MishkaCmsBuilder.Graph.Route.Sides
  alias MishkaCmsBuilder.Graph.Route.Slots

  @reach 32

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

  @typedoc "What a router routes: the box of every card by its id, and the edges."
  @type input :: %{boxes: %{String.t() => Layout.box()}, edges: [Edge.t()]}

  @doc "Every edge of `input` whose two ends have a box, by its id."
  @callback routes(input(), keyword()) :: %{String.t() => t()}

  @doc "The line of `edge`, or `nil` when one of its ends has no box."
  @callback route(Edge.t(), input(), keyword()) :: t() | nil

  @doc """
  Every edge of `input` whose two ends have a box, by its id: each end on its own slot of its
  side (`MishkaCmsBuilder.Graph.Route.Slots`).
  """
  @spec routes(input(), keyword()) :: %{String.t() => t()}
  def routes(%{edges: edges, boxes: boxes}, opts \\ []) do
    plans = Enum.flat_map(edges, &plan(&1, boxes, opts))
    ports = Slots.assign(plans, opts)

    Map.new(plans, fn plan -> {plan.id, draw(plan, Map.fetch!(ports, plan.id), opts)} end)
  end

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
      from_id: "from",
      to_id: "to",
      from: from,
      to: to,
      sides: Sides.pick(from, to, opts)
    }

    plan = if from == to, do: %{plan | to_id: "from"}, else: plan

    draw(plan, Map.fetch!(Slots.assign([plan], opts), ""), opts)
  end

  defp plan(%{id: id, from: from, to: to}, boxes, opts) do
    case boxes do
      %{^from => from_box, ^to => to_box} ->
        [
          %{
            id: id,
            from_id: from,
            to_id: to,
            from: from_box,
            to: to_box,
            sides: Sides.pick(from_box, to_box, opts)
          }
        ]

      _unplaced ->
        []
    end
  end

  defp draw(%{sides: {out, into} = sides} = plan, {start, stop}, opts) do
    points =
      case Sides.outer?(sides) do
        true -> outer(start, stop, out, {plan.from, plan.to}, Keyword.get(opts, :reach, @reach))
        false -> turned(start, stop, out)
      end

    shape =
      cond do
        Sides.outer?(sides) -> :loop
        out in [:left, :right] -> :side
        true -> :down
      end

    line(points, out, into, shape, middle(points))
  end

  defp turned({sx, sy}, {tx, ty}, side) when side in [:left, :right] do
    mx = div(sx + tx, 2)
    [{sx, sy}, {mx, sy}, {mx, ty}, {tx, ty}]
  end

  defp turned({sx, sy}, {tx, ty}, _side) do
    my = div(sy + ty, 2)
    [{sx, sy}, {sx, my}, {tx, my}, {tx, ty}]
  end

  defp outer({sx, sy}, {tx, ty}, side, {a, b}, reach) do
    case side do
      :right ->
        rx = max(a.x + a.w, b.x + b.w) + reach
        [{sx, sy}, {rx, sy}, {rx, ty}, {tx, ty}]

      :left ->
        lx = max(min(a.x, b.x) - reach, 0)
        [{sx, sy}, {lx, sy}, {lx, ty}, {tx, ty}]

      :bottom ->
        by = max(a.y + a.h, b.y + b.h) + reach
        [{sx, sy}, {sx, by}, {tx, by}, {tx, ty}]

      :top ->
        ty_lane = max(min(a.y, b.y) - reach, 0)
        [{sx, sy}, {sx, ty_lane}, {tx, ty_lane}, {tx, ty}]
    end
  end

  # The middle of the line's middle stretch.
  defp middle(points) do
    leg = div(length(points) - 1, 2)
    {x1, y1} = Enum.at(points, leg)
    {x2, y2} = Enum.at(points, leg + 1)
    {div(x1 + x2, 2), div(y1 + y2, 2)}
  end

  @doc """
  The SVG `d` of a line through `points`: a move to the first, then one `H` or `V` per leg, or an
  `L` for a leg that is neither.
  """
  @spec d([{integer(), integer()}]) :: String.t()
  def d([{x, y} | rest]) do
    {legs, _at} = Enum.map_reduce(rest, {x, y}, &{leg(&2, &1), &1})
    Enum.join(["M#{x} #{y}" | legs], " ")
  end

  defp leg({_x, y}, {to_x, y}), do: "H#{to_x}"
  defp leg({x, _y}, {x, to_y}), do: "V#{to_y}"
  defp leg(_from, {to_x, to_y}), do: "L#{to_x} #{to_y}"

  defp line(points, from_side, to_side, shape, label),
    do: %{
      points: points,
      d: d(points),
      from_side: from_side,
      to_side: to_side,
      shape: shape,
      label: label
    }
end
