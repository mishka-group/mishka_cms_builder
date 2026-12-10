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
  overlap along one channel, on one line or less than a lane across from each other (a pipe and a
  loop back that turn at nearly the same height), are spread the kind's `edge lane` (8 px) apart,
  centred on where they were, in the order they lay across the channel (then of where their lines
  start), so two lines near one port never read as one.

  Lines that enter the same port (the same end point) are one bundle, not rivals: their legs in one
  channel share one lane, so lines coming to one group from several sides run along one track
  toward it and meet there, while lines to different ports are kept apart.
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
    |> Enum.group_by(& &1.axis)
    |> Enum.flat_map(fn {_axis, legs} -> clusters(legs, lane) end)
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
            key: hd(points),
            stop: List.last(points)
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
            key: hd(points),
            stop: List.last(points)
          }
        ]

      _end_or_slanted ->
        []
    end)
  end

  defp clusters(legs, lane) do
    sorted = legs |> Enum.sort_by(&{&1.at, &1.from}) |> Enum.with_index()

    sorted
    |> Enum.reduce(Map.new(sorted, fn {_leg, i} -> {i, i} end), fn {leg, i}, roots ->
      sorted
      |> Enum.drop(i + 1)
      |> Enum.take_while(fn {other, _j} -> other.at - leg.at < lane end)
      |> Enum.filter(fn {other, _j} -> overlap?(leg, other) end)
      |> Enum.reduce(roots, fn {_other, j}, acc -> join(acc, i, j) end)
    end)
    |> then(fn roots -> Enum.group_by(sorted, fn {_leg, i} -> root(roots, i) end) end)
    |> Enum.map(fn {_root, members} -> Enum.map(members, &elem(&1, 0)) end)
  end

  defp overlap?(a, b), do: a.from < b.to and b.from < a.to

  defp root(roots, i) do
    case Map.fetch!(roots, i) do
      ^i -> i
      parent -> root(roots, parent)
    end
  end

  defp join(roots, i, j), do: Map.put(roots, root(roots, j), root(roots, i))

  # One lane for each end point the legs of a cluster run to, in the order the first of its legs
  # lies across the channel: every leg of a bundle moves to its lane.
  defp shifts(cluster, lane, rects) do
    sorted = Enum.sort_by(cluster, &{&1.at, elem(&1.key, 1), elem(&1.key, 0), &1.id})
    bundles = sorted |> Enum.map(& &1.stop) |> Enum.uniq()
    count = length(bundles)
    centre = Enum.sum_by(sorted, & &1.at) / length(sorted)

    Enum.map(sorted, fn leg ->
      i = Enum.find_index(bundles, &(&1 == leg.stop))
      offset = (i - (count - 1) / 2) * lane
      by = round(centre + offset - leg.at)
      mirrored = round(centre - offset - leg.at)
      {leg.id, leg.index, leg.axis, Enum.find([by, mirrored, 0], &clear?(leg, &1, rects))}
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
