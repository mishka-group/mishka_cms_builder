# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Route.Lanes do
  @moduledoc """
  Lines that run in one channel are pulled apart into lanes, so no two arrows lie on top of each
  other.

  A leg of a line that is neither its first nor its last (those leave and enter a port, on their
  own slot) may move across itself: its two corners move together, and the legs on either side
  stretch to meet it, so every leg stays horizontal or vertical. Legs of different lines that
  lie on one line and overlap are spread the kind's `edge lane` (8 px) apart, centred on where
  they were, in the order of where their lines start.
  """
  alias MishkaCmsBuilder.Graph.Route.Search
  alias MishkaCmsBuilder.Graph.Route.Sides

  @doc """
  `points` of every line by its id, with the legs that share a channel spread into lanes. A leg
  whose lane would run through one of `cards` (boxes) takes the lane on the other side, or stays.
  """
  @spec spread(%{String.t() => [{integer(), integer()}]}, keyword(), [map()]) ::
          %{String.t() => [{integer(), integer()}]}
  def spread(lines, opts \\ [], cards \\ []) do
    lane = Sides.number(opts, :lane)
    rects = Enum.map(cards, &Search.rect/1)

    lines
    |> Enum.flat_map(&movable/1)
    |> Enum.group_by(fn leg -> {leg.axis, leg.at} end)
    |> Enum.flat_map(fn {_channel, legs} -> clusters(legs) end)
    |> Enum.filter(fn cluster -> cluster |> Enum.map(& &1.id) |> Enum.uniq() |> length() > 1 end)
    |> Enum.flat_map(&shifts(&1, lane, rects))
    |> Enum.reduce(lines, fn {id, index, axis, by}, acc ->
      Map.update!(acc, id, &shift(&1, index, axis, by))
    end)
  end

  # Every leg but the first and the last, with the axis it may move along (`:x` for a vertical
  # leg), where it lies on that axis, and the stretch it covers.
  defp movable({id, points}) do
    last = length(points) - 2

    points
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {[{x, y1}, {x, y2}], index} when index > 0 and index < last ->
        [
          %{
            id: id,
            index: index,
            axis: :x,
            at: x,
            from: min(y1, y2),
            to: max(y1, y2),
            key: hd(points)
          }
        ]

      {[{x1, y}, {x2, y}], index} when index > 0 and index < last ->
        [
          %{
            id: id,
            index: index,
            axis: :y,
            at: y,
            from: min(x1, x2),
            to: max(x1, x2),
            key: hd(points)
          }
        ]

      _end_or_slanted ->
        []
    end)
  end

  # The legs of one channel in groups whose stretches overlap.
  defp clusters(legs) do
    legs
    |> Enum.sort_by(&{&1.from, &1.to})
    |> Enum.reduce([], fn
      leg, [%{to: reach, legs: group} | rest] when leg.from < reach ->
        [%{to: max(reach, leg.to), legs: [leg | group]} | rest]

      leg, groups ->
        [%{to: leg.to, legs: [leg]} | groups]
    end)
    |> Enum.map(&Enum.reverse(&1.legs))
  end

  defp shifts(cluster, lane, rects) do
    sorted = Enum.sort_by(cluster, &{elem(&1.key, 1), elem(&1.key, 0), &1.id})
    count = length(sorted)

    sorted
    |> Enum.with_index()
    |> Enum.map(fn {leg, i} ->
      by = round((i - (count - 1) / 2) * lane)
      {leg.id, leg.index, leg.axis, Enum.find([by, -by, 0], &clear?(leg, &1, rects))}
    end)
  end

  defp clear?(_leg, 0, _rects), do: true

  defp clear?(%{axis: :x, at: x, from: from, to: to}, by, rects),
    do: not Enum.any?(rects, &Search.cuts?({x + by, from}, {x + by, to}, &1))

  defp clear?(%{axis: :y, at: y, from: from, to: to}, by, rects),
    do: not Enum.any?(rects, &Search.cuts?({from, y + by}, {to, y + by}, &1))

  defp shift(points, index, axis, by) do
    points
    |> Enum.with_index()
    |> Enum.map(fn
      {{x, y}, i} when i in [index, index + 1] and axis == :x -> {x + by, y}
      {{x, y}, i} when i in [index, index + 1] -> {x, y + by}
      {point, _i} -> point
    end)
  end
end
