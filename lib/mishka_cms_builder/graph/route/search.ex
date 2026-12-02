# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Route.Search do
  @moduledoc """
  A line that goes round the cards in its way, for an edge whose quick elbow runs through one.

  The cards a line must keep clear of are the outermost boxes on the stage, each grown by the
  kind's `edge air` (12 px), except the ones that hold either end of the edge: a line between
  two steps of one group runs inside that group. The edge's own two boxes are kept clear too,
  ungrown, so a line never runs back through its own card. They are filed once per routing pass
  (`index/2`) and narrowed per edge (`field/4`).

  First the elbow is tried with its turn at other places, just past each card in the way. Then a
  corridor: out of the stub, along a lane just past a card's side, and back. When every one of
  those still hits a card, the line is searched for with A* over the sparse grid made by the
  cards' sides and the two stub ends: its cost is its length plus a fixed price per turn, so it
  prefers few turns, and the search stops after a fixed number of steps. When it finds nothing
  the quick elbow is drawn: an edge always has a line. Every leg is tested only against the
  cards in the cells it crosses.
  """
  alias MishkaCmsBuilder.Graph.Route.Sides

  @bend 40
  @steps 2_500
  @tries 8
  @cell 320
  @reach 400

  @typedoc "A rectangle as `{left, top, right, bottom}`."
  @type rect :: {integer(), integer(), integer(), integer()}

  @typedoc "A point on the stage."
  @type point :: {integer(), integer()}

  @doc "A box as a rectangle grown by `by` on every side."
  @spec rect(map(), integer()) :: rect()
  def rect(%{x: x, y: y, w: w, h: h}, by \\ 0), do: {x - by, y - by, x + w + by, y + h + by}

  @doc """
  The cards every line of one routing pass keeps clear of, worked out once: each box in `outer`
  (the outermost boxes) as a rectangle grown by the kind's `edge air` and as itself, filed by the
  #{@cell} px cells it covers, so a leg is tested only against the cards near it.
  """
  @spec index([map()], keyword()) :: map()
  def index(outer, opts \\ []) do
    air = Sides.number(opts, :air)
    entries = for box <- outer, do: {rect(box, air), rect(box)}

    cells =
      Enum.reduce(entries, %{}, fn {{left, top, right, bottom}, _plain} = entry, acc ->
        for cx <- cell(left)..cell(right), cy <- cell(top)..cell(bottom), reduce: acc do
          acc -> Map.update(acc, {cx, cy}, [entry], &[entry | &1])
        end
      end)

    %{cells: cells, entries: entries}
  end

  @doc """
  What the line of one edge keeps clear of, from the pass's `index/2`: every card but the ones
  that hold `from` or `to` (a line between two steps of one group runs inside it), each grown
  unless that would swallow one of `stub_ends`, and the edge's own two boxes as they are.
  """
  @spec field(map(), map(), map(), [point()]) :: map()
  def field(index, from, to, stub_ends) do
    holders =
      for {_grown, {left, top, right, bottom} = plain} <- index.entries,
          Enum.any?(
            [from, to],
            &(left <= &1.x and top <= &1.y and right >= &1.x + &1.w and bottom >= &1.y + &1.h)
          ),
          into: MapSet.new(),
          do: plain

    %{index: index, skip: holders, ends: stub_ends, own: Enum.uniq([rect(from), rect(to)])}
  end

  @doc "Whether the straight leg from `a` to `b` runs through the inside of `rect`."
  @spec cuts?(point(), point(), rect()) :: boolean()
  def cuts?({ax, ay}, {bx, by}, {left, top, right, bottom}) do
    max(ax, bx) > left and min(ax, bx) < right and max(ay, by) > top and min(ay, by) < bottom
  end

  defp inside?({x, y}, {left, top, right, bottom}),
    do: x > left and x < right and y > top and y < bottom

  # The rectangles of `field` near the box from `low` to `high`, as the line keeps clear of them.
  defp rects(field, {lx, ly}, {hx, hy}) do
    nearby =
      for cx <- cell(lx)..cell(hx)//1,
          cy <- cell(ly)..cell(hy)//1,
          entry <- Map.get(field.index.cells, {cx, cy}, []),
          do: entry

    nearby
    |> Enum.uniq()
    |> Enum.flat_map(&kept(&1, field))
    |> Enum.concat(field.own)
  end

  defp kept({grown, plain}, field) do
    cond do
      MapSet.member?(field.skip, plain) -> []
      Enum.any?(field.ends, &inside?(&1, grown)) -> [plain]
      true -> [grown]
    end
  end

  defp blocked?({ax, ay} = a, {bx, by} = b, field) do
    field
    |> rects({min(ax, bx), min(ay, by)}, {max(ax, bx), max(ay, by)})
    |> Enum.any?(&cuts?(a, b, &1))
  end

  defp clear?(points, field) do
    points
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.all?(fn [a, b] -> not blocked?(a, b, field) end)
  end

  defp cell(at), do: Integer.floor_div(at, @cell)

  @doc """
  The middle of a line from stub end `start` to stub end `stop` that keeps clear of `field`, and
  how it was found:

    1. `:elbow` — `elbow` (a function of the place it turns at, `:x` or `:y` by `axis`) at its
       own `turn`, then just past each card near it, nearest first;
    2. `:corridor` — out of the start's stub, along a free lane just past a card's side, and back
       into the stop's stub, the shortest first, and last the lanes past every card;
    3. `:searched` — the A* search (`searched/4`).

  `nil` when nothing is free.
  """
  @spec around(
          point(),
          point(),
          (integer() -> [point()]),
          {atom(), integer()},
          map(),
          {Sides.side(), Sides.side()}
        ) ::
          {:elbow | :corridor | :searched, [point()]} | nil
  def around({sx, sy} = start, {tx, ty} = stop, elbow, {axis, turn}, field, sides) do
    case clear?(elbow.(turn), field) do
      true ->
        {:elbow, elbow.(turn)}

      false ->
        near =
          rects(
            field,
            {min(sx, tx) - @reach, min(sy, ty) - @reach},
            {max(sx, tx) + @reach, max(sy, ty) + @reach}
          )

        turns =
          near
          |> Enum.flat_map(&past(&1, axis))
          |> Enum.sort_by(&abs(&1 - turn))
          |> Enum.take(@tries)

        with nil <- Enum.find(turns, &clear?(elbow.(&1), field)),
             nil <- corridor(start, stop, near, field, sides) do
          searched(start, stop, field, sides, near)
        else
          {:corridor, _points} = found -> found
          at -> {:elbow, elbow.(at)}
        end
    end
  end

  defp past({left, _top, right, _bottom}, :x), do: [left - 1, right + 1]
  defp past({_left, top, _right, bottom}, :y), do: [top - 1, bottom + 1]

  defp corridor({sx, sy} = start, {tx, ty} = stop, near, field, {from_side, _to_side}) do
    {axis, path} =
      case from_side in [:left, :right] do
        true -> {:y, &[start, {sx, &1}, {tx, &1}, stop]}
        false -> {:x, &[start, {&1, sy}, {&1, ty}, stop]}
      end

    {a, b} = if axis == :y, do: {sy, ty}, else: {sx, tx}
    everywhere = Enum.flat_map(field.index.entries, fn {grown, _plain} -> past(grown, axis) end)

    near
    |> Enum.flat_map(&past(&1, axis))
    |> Enum.uniq()
    |> Enum.sort_by(&(abs(&1 - a) + abs(&1 - b)))
    |> Enum.take(2 * @tries)
    |> Enum.concat(outside(everywhere))
    |> Enum.filter(&(&1 >= 0))
    |> Enum.find_value(fn lane ->
      points = path.(lane)
      if clear?(points, field), do: {:corridor, points}
    end)
  end

  # The lanes past every card: just before the first and just after the last.
  defp outside([]), do: []
  defp outside(lanes), do: [Enum.min(lanes), Enum.max(lanes)]

  @doc """
  The A* search alone: the cheapest line from `start`, leaving along `from_side`'s normal, to
  `stop`, arriving against `to_side`'s normal, over the grid of the sides of the `near`
  rectangles, clear of `field`. `nil` when none is found within the step bound.
  """
  @spec searched(point(), point(), map(), {Sides.side(), Sides.side()}, [rect()]) ::
          {:searched, [point()]} | nil
  def searched({sx, sy} = start, {tx, ty} = stop, field, {from_side, to_side}, near) do
    xs = grid([sx, tx], near, 0, 2)
    ys = grid([sy, ty], near, 1, 3)
    leave = Sides.normal(from_side)
    {ax, ay} = Sides.normal(to_side)
    arrive = {-ax, -ay}

    queue = :gb_sets.singleton({distance(start, stop), 0, start, leave, [start]})
    walk(queue, %{{start, leave} => 0}, {xs, ys}, field, {stop, arrive}, 0)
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

  defp walk(_queue, _best, _grid, _index, _goal, steps) when steps > @steps, do: nil

  defp walk(queue, best, grid, index, {stop, arrive} = goal, steps) do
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
            walk(queue, Map.put(best, {at, arrive}, next), grid, index, goal, steps + 1)

          false ->
            {queue, best} = expand(at, heading, cost, trail, grid, index, stop, {queue, best})
            walk(queue, best, grid, index, goal, steps + 1)
        end
    end
  end

  defp expand(at, heading, cost, trail, grid, index, stop, acc) do
    for dir <- [{1, 0}, {-1, 0}, {0, 1}, {0, -1}],
        dir != back(heading),
        next = neighbour(at, dir, grid),
        next != nil,
        not blocked?(at, next, index),
        reduce: acc do
      {queue, best} ->
        cost = cost + distance(at, next) + if(dir == heading, do: 0, else: @bend)
        offer({next, dir, cost}, extended(trail, next, dir, heading), stop, {queue, best})
    end
  end

  # A step to `next` heading `dir` at `cost`, queued unless a cheaper way there is known.
  defp offer({next, dir, cost}, _trail, _stop, {queue, best})
       when is_map_key(best, {next, dir}) and :erlang.map_get({next, dir}, best) <= cost,
       do: {queue, best}

  defp offer({next, dir, cost}, trail, stop, {queue, best}) do
    entry = {cost + distance(next, stop), cost, next, dir, trail}
    {:gb_sets.add(entry, queue), Map.put(best, {next, dir}, cost)}
  end

  # The corners so far, newest first: a step on in the same heading moves the newest corner.
  defp extended([_newest, _before | _rest] = [_ | older], next, heading, heading),
    do: [next | older]

  defp extended(trail, next, _dir, _heading), do: [next | trail]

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
