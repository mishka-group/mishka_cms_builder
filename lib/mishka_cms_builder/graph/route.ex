# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Route do
  @moduledoc """
  The square-cornered line of an edge between two container boxes
  (`MishkaCmsBuilder.Graph.Layout.box/3`), drawn by the server as an SVG path.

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
  alias MishkaCmsBuilder.Graph.Layout

  @reach 32

  @typedoc "An edge's line: its SVG `d`, its shape and where its label sits."
  @type t :: %{d: String.t(), shape: :side | :down | :loop, label: {number(), number()}}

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

  defp side(from, to) do
    {sx, sy} = {from.x + from.w, mid_y(from)}
    {tx, ty} = {to.x, mid_y(to)}
    mx = div(sx + tx, 2)

    %{
      d: "M#{sx} #{sy} H#{mx} V#{ty} H#{tx}",
      shape: :side,
      label: {mx, div(sy + ty, 2)}
    }
  end

  defp down(from, to) do
    {sx, sy} = {mid_x(from), from.y + from.h}
    {tx, ty} = {mid_x(to), to.y}
    my = div(sy + ty, 2)

    %{
      d: "M#{sx} #{sy} V#{my} H#{tx} V#{ty}",
      shape: :down,
      label: {div(sx + tx, 2), my}
    }
  end

  defp loop(from, to, reach) do
    {sy, ty} = loop_ends(from, to)
    rx = max(from.x + from.w, to.x + to.w) + reach

    %{
      d: "M#{from.x + from.w} #{sy} H#{rx} V#{ty} H#{to.x + to.w}",
      shape: :loop,
      label: {rx, div(sy + ty, 2)}
    }
  end

  defp loop_ends(box, box), do: {box.y + div(box.h, 3), box.y + div(box.h * 2, 3)}
  defp loop_ends(from, to), do: {mid_y(from), mid_y(to)}

  defp mid_x(box), do: box.x + div(box.w, 2)
  defp mid_y(box), do: box.y + div(box.h, 2)
end
