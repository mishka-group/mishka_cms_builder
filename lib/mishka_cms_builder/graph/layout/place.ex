# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Layout.Place do
  @moduledoc """
  Free places on the stage, for `MishkaCmsBuilder.Graph.Layout`'s `land/3` and `settle/3`.

  `free/4` finds the place nearest a wanted one where a box of a given size touches no other box,
  with a gap around it. It tries the wanted place, then the places just past each box in the way
  (right of it, under it, left of it, above it), nearest first, and from those the places past
  the boxes they hit in turn, a few rounds deep; when none of them is free the box goes under
  everything. `pushed/3` moves the boxes under a grown box down, each as far as it must to keep
  the gap, and the ones under those in turn.
  """

  @rounds 5
  @keep 32

  @typedoc "A box: its top left corner and its size."
  @type box :: %{x: integer(), y: integer(), w: pos_integer(), h: pos_integer()}

  @doc """
  The top left corner nearest `{x, y}` where a `{w, h}` box keeps `gap` from every box in
  `others`. With `edge: {x, y}` it never lies left of or above that corner; without it every side
  of a box is as good as another.
  """
  @spec free({integer(), integer()}, {pos_integer(), pos_integer()}, [box()], keyword()) ::
          {integer(), integer()}
  def free({x, y}, {w, h}, others, opts) do
    gap = Keyword.fetch!(opts, :gap)
    edge = opts[:edge]
    wanted = inside({x, y}, edge)

    search([wanted], wanted, {w, h}, others, gap, edge, %{}, @rounds) ||
      under(wanted, others, gap)
  end

  defp search(_frontier, _wanted, _size, _others, _gap, _edge, _seen, 0), do: nil
  defp search([], _wanted, _size, _others, _gap, _edge, _seen, _rounds), do: nil

  defp search(frontier, wanted, size, others, gap, edge, seen, rounds) do
    sorted = Enum.sort_by(frontier, &distance(&1, wanted))

    case Enum.find(sorted, &(hits(&1, size, others, gap) == [])) do
      nil ->
        seen = Enum.reduce(sorted, seen, &Map.put(&2, &1, true))

        next =
          sorted
          |> Enum.flat_map(&escapes(&1, size, hits(&1, size, others, gap), gap, edge))
          |> Enum.uniq()
          |> Enum.reject(&is_map_key(seen, &1))
          |> Enum.sort_by(&distance(&1, wanted))
          |> Enum.take(@keep)

        search(next, wanted, size, others, gap, edge, seen, rounds - 1)

      at ->
        at
    end
  end

  defp escapes({x, y}, {w, h}, boxes, gap, edge) do
    for box <- boxes,
        at <- [
          {box.x + box.w + gap, y},
          {x, box.y + box.h + gap},
          {box.x - gap - w, y},
          {x, box.y - gap - h}
        ],
        at == inside(at, edge),
        do: at
  end

  defp inside(at, nil), do: at
  defp inside({x, y}, {left, top}), do: {max(x, left), max(y, top)}

  defp under({x, _y}, others, gap) do
    bottom = others |> Enum.map(&(&1.y + &1.h)) |> Enum.max()
    {x, bottom + gap}
  end

  @doc "The boxes in `others` that a `{w, h}` box at `{x, y}` comes within `gap` of."
  @spec hits({integer(), integer()}, {pos_integer(), pos_integer()}, [box()], non_neg_integer()) ::
          [box()]
  def hits({x, y}, {w, h}, others, gap) do
    Enum.filter(others, fn box ->
      x < box.x + box.w + gap and box.x < x + w + gap and y < box.y + box.h + gap and
        box.y < y + h + gap
    end)
  end

  @doc """
  The new `y` of every box under `grown` that must move down so it keeps `gap` below it, by id:
  a box under `grown` whose side-to-side span meets it is pushed to `gap` under it, and a box
  pushed pushes the ones under it the same way. `boxes` are `%{id => box}`, `grown` is an id.
  """
  @spec pushed(%{String.t() => box()}, String.t(), non_neg_integer()) :: %{
          String.t() => integer()
        }
  def pushed(boxes, grown, gap) do
    pusher = Map.fetch!(boxes, grown)

    boxes
    |> Enum.reject(fn {id, box} -> id == grown or box.y < pusher.y end)
    |> Enum.sort_by(fn {id, box} -> {box.y, box.x, id} end)
    |> Enum.reduce({[pusher], %{}}, fn {id, box}, {pushers, moved} ->
      floor =
        pushers
        |> Enum.filter(&(box.x < &1.x + &1.w and &1.x < box.x + box.w))
        |> Enum.map(&(&1.y + &1.h + gap))
        |> Enum.max(fn -> box.y end)

      case floor > box.y do
        true -> {[%{box | y: floor} | pushers], Map.put(moved, id, floor)}
        false -> {pushers, moved}
      end
    end)
    |> elem(1)
  end

  defp distance({x1, y1}, {x2, y2}), do: abs(x1 - x2) + abs(y1 - y2)
end
