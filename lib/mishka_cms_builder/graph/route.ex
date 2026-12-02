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

  Three shapes, picked by where the target sits:

    * `:side` — the target is to the right: out of the source's right port, across, into the
      target's left port, turning once halfway.
    * `:down` — the target is below and not to the right: out of the source's bottom port, down,
      into the target's top port.
    * `:loop` — anything else, a loop back included: out of the source's right side, along the
      right of both boxes, and back into the target's right side. An edge from a box to itself
      leaves at a third of its height and comes back at two thirds.

  The label sits at the middle of the line's middle stretch.
  """
  alias MishkaCmsBuilder.Graph.Edge
  alias MishkaCmsBuilder.Graph.Layout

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

  @doc "Every edge of `input` whose two ends have a box, by its id."
  @spec routes(input(), keyword()) :: %{String.t() => t()}
  def routes(%{edges: edges} = input, opts \\ []) do
    for edge <- edges, route = route(edge, input, opts), into: %{}, do: {edge.id, route}
  end

  @doc "The line of `edge` between its two boxes, or `nil` when one of its ends has none."
  @spec route(Edge.t(), input(), keyword()) :: t() | nil
  def route(%{from: from, to: to}, %{boxes: boxes}, opts \\ []) do
    case boxes do
      %{^from => from_box, ^to => to_box} -> path(from_box, to_box, opts)
      _unplaced -> nil
    end
  end

  @doc "The line from box `from` to box `to`."
  @spec path(Layout.box(), Layout.box(), keyword()) :: t()
  def path(from, to, opts \\ []) do
    reach = Keyword.get(opts, :reach, @reach)

    cond do
      from != to and to.x >= from.x + from.w -> side(from, to)
      from != to and to.y >= from.y + from.h and to.x + to.w > from.x -> down(from, to)
      true -> loop(from, to, reach)
    end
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

  defp side(from, to) do
    {sx, sy} = {from.x + from.w, mid_y(from)}
    {tx, ty} = {to.x, mid_y(to)}
    mx = div(sx + tx, 2)

    line([{sx, sy}, {mx, sy}, {mx, ty}, {tx, ty}], :right, :left, :side, {mx, div(sy + ty, 2)})
  end

  defp down(from, to) do
    {sx, sy} = {mid_x(from), from.y + from.h}
    {tx, ty} = {mid_x(to), to.y}
    my = div(sy + ty, 2)

    line([{sx, sy}, {sx, my}, {tx, my}, {tx, ty}], :bottom, :top, :down, {div(sx + tx, 2), my})
  end

  defp loop(from, to, reach) do
    {sy, ty} = loop_ends(from, to)
    rx = max(from.x + from.w, to.x + to.w) + reach

    line(
      [{from.x + from.w, sy}, {rx, sy}, {rx, ty}, {to.x + to.w, ty}],
      :right,
      :right,
      :loop,
      {rx, div(sy + ty, 2)}
    )
  end

  defp line(points, from_side, to_side, shape, label),
    do: %{
      points: points,
      d: d(points),
      from_side: from_side,
      to_side: to_side,
      shape: shape,
      label: label
    }

  defp loop_ends(box, box), do: {box.y + div(box.h, 3), box.y + div(box.h * 2, 3)}
  defp loop_ends(from, to), do: {mid_y(from), mid_y(to)}

  defp mid_x(box), do: box.x + div(box.w, 2)
  defp mid_y(box), do: box.y + div(box.h, 2)
end
