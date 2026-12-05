# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Route.Slots do
  @moduledoc """
  Where on its side each end of an edge sits, when several edges share one side of a box.

  Every end on a side gets its own slot, a lane apart (`MishkaCmsBuilder.Graph.Route.Sides.port/4`),
  in the order of the boxes at their other ends: from the top down on a left or right side, from
  the left on a top or bottom side. So two lines out of one side never cross at the port. Ends
  whose other boxes sit level keep the order of their edge ids, the same on both boxes, so two
  lines between the same two boxes run side by side. An edge from a box to itself takes two
  slots, out above in.

  In a graph that flows down (the kind's `direction :down`) the ends on a top or a bottom side
  share its middle instead: the branches out of a card's foot split on one bar under it, and the
  lines that join into a card's head meet on one bar over it, as a flow drawn top to bottom does.
  """
  alias MishkaCmsBuilder.Graph.Route.Sides

  @typedoc """
  An edge planned for routing: its id, the ids and boxes of its two ends, its sides and its
  label.
  """
  @type plan :: %{
          id: String.t(),
          label: String.t() | nil,
          from_id: String.t(),
          to_id: String.t(),
          from: map(),
          to: map(),
          sides: {Sides.side(), Sides.side()}
        }

  @doc "The two port points of every planned edge, by its id: `%{id => {start, stop}}`."
  @spec assign([plan()], keyword()) :: %{
          String.t() => {{integer(), integer()}, {integer(), integer()}}
        }
  def assign(plans, opts \\ []) do
    groups =
      plans
      |> Enum.flat_map(&ends/1)
      |> Enum.group_by(fn {box_id, _box, side, _key, _end} -> {box_id, side} end)
      |> Enum.sort()
      |> Enum.map(fn {{_box_id, side}, ends} -> {side, Enum.sort_by(ends, &elem(&1, 3))} end)

    slots = Map.new(Enum.flat_map(groups, fn {side, ends} -> slotted(ends, side, opts) end))

    facing =
      for %{id: id, sides: sides} <- plans, not Sides.outer?(sides), into: MapSet.new(), do: id

    groups
    |> Enum.reduce(slots, &aligned(&1, &2, facing, opts))
    |> Enum.group_by(fn {{id, _end}, _point} -> id end, fn {{_id, which}, point} ->
      {which, point}
    end)
    |> Map.new(fn {id, points} ->
      points = Map.new(points)
      {id, {points.from, points.to}}
    end)
  end

  defp ends(%{sides: {out, into}} = plan) do
    [
      {plan.from_id, plan.from, out, {key(plan.to, out), plan.id, 0}, {plan.id, :from}},
      {plan.to_id, plan.to, into, {key(plan.from, into), plan.id, 1}, {plan.id, :to}}
    ]
  end

  # Where the other box sits along the side: its height for a left or right side, else its
  # left-to-right place.
  defp key(other, side) when side in [:left, :right], do: other.y
  defp key(other, _side), do: other.x

  # The ends of one side moved level with their other ends, when every one of them faces its
  # other end, each stays on the side and they keep their order a slot apart: so a line between
  # two boxes whose sides hold different counts runs straight instead of stepping.
  defp aligned({side, ends}, slots, facing, opts) do
    axis = if side in [:left, :right], do: 1, else: 0
    wanted = Enum.map(ends, &wanted(&1, slots, facing, axis))
    {_box_id, box, _side, _key, _end} = hd(ends)

    case fits?(
           Enum.map(wanted, &elem(&1, 1)),
           span(box, axis),
           max(Sides.number(opts, :lane), 10)
         ) do
      true ->
        Enum.reduce(wanted, slots, fn {end_, at}, acc ->
          Map.update!(acc, end_, &put_elem(&1, axis, at))
        end)

      false ->
        slots
    end
  end

  # Where an end would sit level with its other end, or `false` when it does not face it.
  defp wanted({_box_id, _box, _side, _key, {id, which} = end_}, slots, facing, axis) do
    other = if which == :from, do: :to, else: :from
    {end_, MapSet.member?(facing, id) && elem(Map.fetch!(slots, {id, other}), axis)}
  end

  defp span(box, 1), do: {box.y + 6, box.y + box.h - 6}
  defp span(box, 0), do: {box.x + 6, box.x + box.w - 6}

  defp fits?(places, {low, high}, spread),
    do:
      Enum.all?(places, &(is_integer(&1) and &1 >= low and &1 <= high)) and
        spaced?(places, spread)

  defp spaced?([a, b | rest], spread), do: b - a >= spread and spaced?([b | rest], spread)
  defp spaced?(_places, _spread), do: true

  defp slotted(ends, side, opts) do
    count = length(ends)
    shared? = side in [:top, :bottom] and Keyword.get(opts, :direction) == :down

    ends
    |> Enum.with_index()
    |> Enum.map(fn {{_box_id, box, _side, _key, which}, slot} ->
      at = if shared?, do: {0, 1}, else: {slot, count}
      {which, Sides.port(box, side, opts, at)}
    end)
  end
end
