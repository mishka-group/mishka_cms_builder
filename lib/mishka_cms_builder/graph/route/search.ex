# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Route.Search do
  @moduledoc """
  A line that goes round the cards in its way, for an edge whose quick elbow runs through one.

  The cards a line must keep clear of are the outermost boxes on the stage, each grown by the
  kind's `edge air` (12 px), except the ones that hold either end of the edge: a line between
  two steps of one group runs inside that group. The edge's own two boxes are kept clear too,
  ungrown, so a line never runs back through its own card.

  First the elbow is tried with its turn at other places, just past each card in the way. When
  every one of those still hits a card, the line is searched for with A* over the sparse grid
  made by the cards' sides and the two stub ends: its cost is its length plus a fixed price per
  turn, so it prefers few turns, and the search stops after a fixed number of steps. When it
  finds nothing the quick elbow is drawn: an edge always has a line.
  """
  alias MishkaCmsBuilder.Graph.Route.Sides

  @bend 40
  @steps 6_000
  @reach 400

  @typedoc "A rectangle as `{left, top, right, bottom}`."
  @type rect :: {integer(), integer(), integer(), integer()}

  @typedoc "A point on the stage."
  @type point :: {integer(), integer()}

  @doc "A box as a rectangle grown by `by` on every side."
  @spec rect(map(), integer()) :: rect()
  def rect(%{x: x, y: y, w: w, h: h}, by \\ 0), do: {x - by, y - by, x + w + by, y + h + by}

  @doc """
  The rectangles the line from `from` to `to` keeps clear of: every box in `outer` (the
  outermost boxes) that does not hold either end, grown by `air`, and the two ends' own boxes. A
  rectangle that would swallow a stub end is not grown, so the line can still leave.
  """
  @spec obstacles([map()], map(), map(), [point()], keyword()) :: [rect()]
  def obstacles(outer, from, to, stub_ends, opts) do
    air = Sides.number(opts, :air)

    foreign =
      for box <- outer, not holds?(box, from), not holds?(box, to) do
        grown = rect(box, air)
        if Enum.any?(stub_ends, &inside?(&1, grown)), do: rect(box), else: grown
      end

    own = for box <- Enum.uniq([from, to]), do: rect(box)
    foreign ++ own
  end

  defp holds?(outer, box),
    do:
      outer.x <= box.x and outer.y <= box.y and outer.x + outer.w >= box.x + box.w and
        outer.y + outer.h >= box.y + box.h

  @doc "Whether no leg of `points` runs through any of `rects`."
  @spec free?([point()], [rect()]) :: boolean()
  def free?(points, rects) do
    points
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.all?(fn [a, b] -> not Enum.any?(rects, &cuts?(a, b, &1)) end)
  end

  @doc "Whether the straight leg from `a` to `b` runs through the inside of `rect`."
  @spec cuts?(point(), point(), rect()) :: boolean()
  def cuts?({ax, ay}, {bx, by}, {left, top, right, bottom}) do
    max(ax, bx) > left and min(ax, bx) < right and max(ay, by) > top and min(ay, by) < bottom
  end

  defp inside?({x, y}, {left, top, right, bottom}),
    do: x > left and x < right and y > top and y < bottom

  @doc """
  The middle of a line from stub end `start` to stub end `stop` that keeps clear of `rects`:
  first `elbow` (a function of the place it turns at, `:x` or `:y` by `axis`) at its own `turn`
  and then just past each card, nearest first; then the A* search. `nil` when nothing is free.
  """
  @spec around(
          point(),
          point(),
          (integer() -> [point()]),
          {atom(), integer()},
          [rect()],
          {Sides.side(), Sides.side()}
        ) ::
          {:elbow | :searched, [point()]} | nil
  def around(start, stop, elbow, {axis, turn}, rects, sides) do
    candidates =
      rects
      |> Enum.flat_map(fn {left, top, right, bottom} ->
        if axis == :x, do: [left - 1, right + 1], else: [top - 1, bottom + 1]
      end)
      |> Enum.sort_by(&abs(&1 - turn))
      |> Enum.take(12)

    case Enum.find([turn | candidates], &free?(elbow.(&1), rects)) do
      nil -> searched(start, stop, rects, sides)
      at -> {:elbow, elbow.(at)}
    end
  end

  @doc """
  The A* search alone: the cheapest line from `start`, leaving along `from_side`'s normal, to
  `stop`, arriving against `to_side`'s normal, over the grid of the rectangles' sides, clear of
  them. `nil` when none is found within the step bound.
  """
  @spec searched(point(), point(), [rect()], {Sides.side(), Sides.side()}) ::
          {:searched, [point()]} | nil
  def searched({sx, sy} = start, {tx, ty} = stop, rects, {from_side, to_side}) do
    near = near(rects, start, stop)
    xs = grid([sx, tx], near, 0, 2)
    ys = grid([sy, ty], near, 1, 3)
    leave = Sides.normal(from_side)
    {ax, ay} = Sides.normal(to_side)
    arrive = {-ax, -ay}

    queue = :gb_sets.singleton({distance(start, stop), 0, start, leave, [start]})
    walk(queue, %{{start, leave} => 0}, {xs, ys}, near, {stop, arrive}, 0)
  end

  defp near(rects, {sx, sy}, {tx, ty}) do
    {left, top, right, bottom} =
      {min(sx, tx) - @reach, min(sy, ty) - @reach, max(sx, tx) + @reach, max(sy, ty) + @reach}

    Enum.filter(rects, fn {l, t, r, b} -> r > left and l < right and b > top and t < bottom end)
  end

  defp grid(own, rects, low, high) do
    rects
    |> Enum.flat_map(fn rect -> [elem(rect, low) - 1, elem(rect, high) + 1] end)
    |> Enum.concat(own)
    |> Enum.filter(&(&1 >= 0))
    |> Enum.uniq()
    |> Enum.sort()
    |> List.to_tuple()
  end

  defp walk(_queue, _best, _grid, _rects, _goal, steps) when steps > @steps, do: nil

  defp walk(queue, best, grid, rects, {stop, arrive} = goal, steps) do
    case :gb_sets.is_empty(queue) do
      true ->
        nil

      false ->
        {{_f, cost, at, heading, trail}, queue} = :gb_sets.take_smallest(queue)

        case at == stop do
          true when heading == arrive or trail == [at] ->
            {:searched, Enum.reverse(trail)}

          true ->
            next = cost + @bend
            queue = :gb_sets.add({next, next, at, arrive, trail}, queue)
            walk(queue, Map.put(best, {at, arrive}, next), grid, rects, goal, steps + 1)

          false ->
            {queue, best} = expand(at, heading, cost, trail, grid, rects, stop, {queue, best})
            walk(queue, best, grid, rects, goal, steps + 1)
        end
    end
  end

  defp expand(at, heading, cost, trail, grid, rects, stop, acc) do
    for dir <- [{1, 0}, {-1, 0}, {0, 1}, {0, -1}],
        dir != back(heading),
        next = neighbour(at, dir, grid),
        next != nil,
        not Enum.any?(rects, &cuts?(at, next, &1)),
        reduce: acc do
      {queue, best} ->
        cost = cost + distance(at, next) + if(dir == heading, do: 0, else: @bend)

        case best do
          %{{^next, ^dir} => known} when known <= cost ->
            {queue, best}

          _better ->
            trail =
              if dir == heading and length(trail) > 1,
                do: [next | tl(trail)],
                else: [next | trail]

            entry = {cost + distance(next, stop), cost, next, dir, trail}
            {:gb_sets.add(entry, queue), Map.put(best, {next, dir}, cost)}
        end
    end
  end

  defp back({x, y}), do: {-x, -y}

  defp neighbour({x, y}, {dx, 0}, {xs, _ys}) do
    case step(xs, x, dx) do
      nil -> nil
      nx -> {nx, y}
    end
  end

  defp neighbour({x, y}, {0, dy}, {_xs, ys}) do
    case step(ys, y, dy) do
      nil -> nil
      ny -> {x, ny}
    end
  end

  # The next grid line after `at`, itself a grid line, going `dir` (1 or -1).
  defp step(lines, at, dir) do
    next = position(lines, at, 0, tuple_size(lines) - 1) + dir
    if next >= 0 and next < tuple_size(lines), do: elem(lines, next)
  end

  # The index of the first line at or after `at` (the last index when every line is before it).
  defp position(_lines, _at, low, high) when low >= high, do: low

  defp position(lines, at, low, high) do
    mid = div(low + high, 2)

    case elem(lines, mid) < at do
      true -> position(lines, at, mid + 1, high)
      false -> position(lines, at, low, mid)
    end
  end

  defp distance({x1, y1}, {x2, y2}), do: abs(x1 - x2) + abs(y1 - y2)
end
