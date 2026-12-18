# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Route.Label do
  @moduledoc """
  Where each edge's label sits: on its line, off every card and every other label.

  A label is drawn centred on its point, as a pill about as wide as its text. The places tried
  are along the line's legs, the longest leg first: its middle, then 8 px steps out from it
  toward each end. The first place whose pill touches no card, no label placed before it and no
  other line (none of its legs and none of its bends) wins. So the lines that leave or enter one
  port together, side by side or down one trunk, each keep their label on the stretch that is
  their own, whichever side the port is on. When every place touches another line, the first
  one that touches no card and no label wins; the longest labels are placed first, then by edge
  id, so the shorter ones fill the room left and the same graph always gets the same places.
  When no place is free the label sits at the middle of the longest leg. An edge with no label
  gets that middle too, so a kind's own label component still has a place.
  """
  alias MishkaCmsBuilder.Graph.Route.Search

  @step 8
  @height 24
  @char 7
  @pad 38
  @gap 4
  @wire 2

  @doc """
  The label point of every line by its id. `lines` are `{id, points, label_text}`, the points
  being the stretch of the line its label may sit on; `boxes` are the cards a label keeps off
  (the outermost ones are enough: the others sit inside them); `fixed` are labels already placed
  elsewhere, `{point, label_text}`, which the others keep off too; `drawn` is every line on the
  stage by its id as it is drawn whole (a shared trunk included), whose legs the other lines'
  labels keep off. Without `drawn`, the lines' own points are those lines.
  """
  @spec place(
          [{String.t(), [{integer(), integer()}], String.t() | nil}],
          [map()],
          [{{integer(), integer()}, String.t() | nil}],
          %{String.t() => [{integer(), integer()}]}
        ) :: %{String.t() => {integer(), integer()}}
  def place(lines, boxes, fixed \\ [], drawn \\ %{}) do
    cards = Enum.map(boxes, &Search.rect/1)

    wires =
      lines
      |> Map.new(fn {id, points, _text} -> {id, points} end)
      |> Map.merge(drawn)
      |> Enum.map(fn {id, points} -> {id, wires(points)} end)

    held =
      for {point, text} <- fixed,
          is_binary(text) and text != "",
          do: pill(point, String.length(text) * @char + @pad + 2 * @gap)

    {placed, _taken} =
      lines
      |> Enum.sort_by(fn {id, _points, text} -> {-String.length(text || ""), id} end)
      |> Enum.map_reduce(held, fn {id, points, text}, taken ->
        others = for {other, legs} <- wires, other != id, leg <- legs, do: leg
        spot(id, points, text, {cards, others}, taken)
      end)

    Map.new(placed)
  end

  defp spot(id, points, text, _cards, taken) when text in [nil, ""],
    do: {{id, middle(points)}, taken}

  defp spot(id, points, text, {cards, others}, taken) do
    w = String.length(text) * @char + @pad
    near = near(cards, points, w)
    places = points |> legs() |> Enum.flat_map(&along/1)
    clear = near ++ near(others, points, w)

    point =
      Enum.find(places, &free?(pill(&1, w), clear, taken)) ||
        Enum.find(places, &free?(pill(&1, w), near, taken)) || middle(points)

    {{id, point}, [pill(point, w + 2 * @gap) | taken]}
  end

  defp near(rects, points, w) do
    {xs, ys} = Enum.unzip(points)
    reach = {Enum.min(xs) - w, Enum.min(ys) - w, Enum.max(xs) + w, Enum.max(ys) + w}
    Enum.filter(rects, &overlap?(&1, reach))
  end

  # Each leg of a drawn line as the thin box its stroke and its rounded bends fill.
  defp wires(points) do
    points
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.map(fn [{x1, y1}, {x2, y2}] ->
      {min(x1, x2) - @wire, min(y1, y2) - @wire, max(x1, x2) + @wire, max(y1, y2) + @wire}
    end)
  end

  defp legs(points) do
    points
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.map(fn [a, b] -> {a, b} end)
    |> Enum.sort_by(fn {{x1, y1}, {x2, y2}} -> -(abs(x1 - x2) + abs(y1 - y2)) end)
  end

  # The places along a leg: its middle, then #{@step} px steps out from it each way.
  defp along({a, b}) do
    reach = div(span(a, b), 2 * @step)
    middle = on(a, b, 0.5)
    [middle | for(k <- 1..reach//1, sign <- [-1, 1], do: shifted(middle, a, b, sign * k * @step))]
  end

  defp shifted({x, y}, {x1, y1}, {x2, y2}, by) when y1 == y2, do: {x + sign(x2 - x1) * by, y}
  defp shifted({x, y}, {_x1, y1}, {_x2, y2}, by), do: {x, y + sign(y2 - y1) * by}

  defp sign(n) when n < 0, do: -1
  defp sign(_n), do: 1

  defp span({x1, y1}, {x2, y2}), do: abs(x1 - x2) + abs(y1 - y2)

  defp on({x1, y1}, {x2, y2}, t), do: {round(x1 + (x2 - x1) * t), round(y1 + (y2 - y1) * t)}

  @doc "The middle of the longest leg of `points`."
  @spec middle([{integer(), integer()}]) :: {integer(), integer()}
  def middle(points) do
    {a, b} = points |> legs() |> hd()
    on(a, b, 0.5)
  end

  defp pill({x, y}, w),
    do: {x - div(w, 2), y - div(@height, 2), x + div(w, 2), y + div(@height, 2)}

  defp free?(pill, cards, taken), do: not Enum.any?(cards ++ taken, &overlap?(pill, &1))

  defp overlap?({l1, t1, r1, b1}, {l2, t2, r2, b2}),
    do: l1 < r2 and l2 < r1 and t1 < b2 and t2 < b1
end
