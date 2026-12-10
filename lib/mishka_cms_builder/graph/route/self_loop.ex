# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Route.SelfLoop do
  @moduledoc """
  The line of an edge from a box to itself (`from == to`): an arc round the box's top right
  corner, outside the box. It leaves the right side under the header (clear of the side's port
  and the "+" beside it), runs 44 px out, up past the top, left along a top leg and down into
  the top side 24 px in from the corner. Its label sits on that top leg, above the box, so it
  never covers the header, the mode badge, the ends' handles or the "+".

  Several arcs on one box are nested, the n-th one (in edge id order) 12 px further out, 28 px
  higher (a label's height and its air) and entering left of the arc and label inside it, so
  neither the arcs nor their labels meet. An arc's far leg also moves out past the level legs of
  the other lines near it, so its label never lies on one. A box with too little stage above it
  for its arcs takes them round its bottom right corner instead, mirrored. `room/1` is the room
  they take round the box, which Tidy up keeps (`MishkaCmsBuilder.Graph.Layout.tidy/2`).
  """
  alias MishkaCmsBuilder.Graph.Layout
  alias MishkaCmsBuilder.Graph.Route.Label

  @out 44
  @over 24
  @inward 24
  @step_out 12
  @step_over 28
  @step_down 8
  @below 24
  @past 46
  @char 7
  @pad 38
  @nudge 4
  @clear 20

  @doc "Whether `edge` runs from a box to itself."
  @spec self?(map()) :: boolean()
  def self?(%{from: same, to: same}), do: true
  def self?(_edge), do: false

  @doc """
  The arcs of `edges` (all from a box to itself), by edge id: each one's `points`, the `side` it
  enters (`:top`, or `:bottom` when mirrored) and where its `label` sits, its words read from
  `texts` (by edge id). `lines` are the points of every other line: an arc's far leg moves further
  out, #{@nudge} px at a time, until it and its label's pill are #{@clear} px clear of every level
  leg of theirs and #{@step_over} px clear of the far leg of each arc inside it. An edge whose box
  is not in `boxes` is left out.
  """
  @spec arcs([map()], %{String.t() => Layout.box()}, %{String.t() => String.t() | nil}, [
          [{integer(), integer()}]
        ]) ::
          %{
            String.t() => %{
              points: [{integer(), integer()}],
              side: :top | :bottom,
              label: {integer(), integer()}
            }
          }
  def arcs(edges, boxes, texts \\ %{}, lines \\ []) do
    legs = Enum.flat_map(lines, &level_legs/1)

    edges
    |> Enum.filter(&is_map_key(boxes, &1.from))
    |> Enum.group_by(& &1.from)
    |> Enum.flat_map(fn {box_id, loops} ->
      box = Map.fetch!(boxes, box_id)
      count = length(loops)
      side = if box.y - room(count).top >= 0, do: :top, else: :bottom

      {arcs, _inner} =
        loops
        |> Enum.sort_by(& &1.id)
        |> Enum.with_index()
        |> Enum.map_reduce({[], nil}, fn {edge, nth}, {inner, limit} ->
          text = texts[edge.id]
          points = box |> points(nth, side) |> within(limit, box)
          x = points |> label(text, nth == count - 1) |> elem(0)
          {left, _right} = span = span(points, x, text)
          points = cleared(points, side, span, legs, inner, 0)
          far = points |> Enum.at(2) |> elem(1)
          into = points |> Enum.at(3) |> elem(0)

          {{edge.id, %{points: points, side: side, label: {x, far}}},
           {[{span, far} | inner], min(into - @step_out, left - 8)}}
        end)

      arcs
    end)
    |> Map.new()
  end

  @nudges 40

  # The arc entering left of `limit`, the left end of the arc inside it and its label, so its
  # entering leg never runs behind them; kept 6 px inside the box.
  defp within(points, nil, _box), do: points

  defp within([start, out_start, {out, far}, {into, far}, {into, edge}], limit, box) do
    into = into |> min(limit) |> max(box.x + 6)
    [start, out_start, {out, far}, {into, far}, {into, edge}]
  end

  # The arc with its far leg moved out (up for `:top`, down for `:bottom`) until it is clear.
  defp cleared(points, _side, _span, _legs, _inner, @nudges), do: points

  defp cleared(
         [start, {out, sy}, {out, far}, {into, far}, stop] = points,
         side,
         span,
         legs,
         inner,
         n
       ) do
    near? =
      Enum.any?(legs, fn {leg, y} -> abs(y - far) < @clear and meets?(leg, span) end) or
        Enum.any?(inner, fn {other, y} -> abs(y - far) < @step_over and meets?(other, span) end)

    case {near?, side} do
      {false, _side} ->
        points

      {true, :top} when far - @nudge - 12 < 0 ->
        points

      {true, side} ->
        far = if side == :top, do: far - @nudge, else: far + @nudge
        cleared([start, {out, sy}, {out, far}, {into, far}, stop], side, span, legs, inner, n + 1)
    end
  end

  # The level legs of a line, each as its `{{left, right}, y}`.
  defp level_legs(points) do
    for [{x1, y}, {x2, y}] <- Enum.chunk_every(points, 2, 1, :discard),
        do: {{min(x1, x2), max(x1, x2)}, y}
  end

  # How far across an arc's far leg and its label's pill reach.
  defp span([_start, {out, _}, _far, {into, _}, _end], x, text) do
    half = half(text)
    {min(into, x - half), max(out, x + half)}
  end

  defp meets?({l1, r1}, {l2, r2}), do: l1 < r2 and l2 < r1

  defp half(text) when is_binary(text) and text != "",
    do: div(String.length(text) * @char + @pad, 2)

  defp half(_text), do: 0

  @doc """
  The n-th (from 0) arc's points on `box`: out of the right side, round the corner, into the
  `side` (`:top` or `:bottom`).
  """
  @spec points(Layout.box(), non_neg_integer(), :top | :bottom) :: [{integer(), integer()}]
  def points(box, nth, side \\ :top) do
    right = box.x + box.w
    out = right + @out + @step_out * nth
    into = max(right - @inward - @step_out * nth, box.x + 6)

    case side do
      :top ->
        start = min(box.y + Layout.metrics().header + @step_down * nth, box.y + box.h - 6)
        over = box.y - @over - @step_over * nth
        [{right, start}, {out, start}, {out, over}, {into, over}, {into, box.y}]

      :bottom ->
        bottom = box.y + box.h
        start = max(bottom - @below - @step_down * nth, box.y + Layout.metrics().header)
        under = bottom + @over + @step_over * nth
        [{right, start}, {out, start}, {out, under}, {into, under}, {into, bottom}]
    end
  end

  @doc """
  Where the label of an arc sits: on its far leg (above or under the box), with its pill kept
  from running more than #{@past} px past the arc's outer leg, or past the next arc's when it is
  not the `outermost`, so it never lies over another arc. A line of another shape has it at the
  middle of its longest leg.
  """
  @spec label([{integer(), integer()}], String.t() | nil, boolean()) :: {integer(), integer()}
  def label(points, text, outermost? \\ true)

  def label([_start, {out, _}, {out, y}, {into, y}, _end], text, outermost?) do
    middle = div(out + into, 2)

    case text do
      text when is_binary(text) and text != "" ->
        half = div(String.length(text) * @char + @pad, 2)
        reach = if outermost?, do: @past, else: div(@step_out, 2)
        {min(middle, out + reach - half), y}

      _none ->
        {middle, y}
    end
  end

  def label(points, _text, _outermost?), do: Label.middle(points)

  @doc """
  The room `count` arcs take round a box: `top` above it (or under it, when mirrored), to the
  far edge of the highest label's pill, and `right` beside it, to the outermost leg.
  """
  @spec room(non_neg_integer()) :: %{top: non_neg_integer(), right: non_neg_integer()}
  def room(0), do: %{top: 0, right: 0}

  def room(count),
    do: %{top: @over + @step_over * (count - 1) + 16, right: @out + @step_out * (count - 1) + 8}
end
