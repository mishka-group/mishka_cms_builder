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
    plans
    |> Enum.flat_map(&ends/1)
    |> Enum.group_by(fn {box_id, _box, side, _key, _end} -> {box_id, side} end)
    |> Enum.flat_map(fn {{_box_id, side}, ends} ->
      slotted(Enum.sort_by(ends, &elem(&1, 3)), side, opts)
    end)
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

  defp slotted(ends, side, opts) do
    count = length(ends)

    ends
    |> Enum.with_index()
    |> Enum.map(fn {{_box_id, box, _side, _key, which}, slot} ->
      {which, Sides.port(box, side, opts, {slot, count})}
    end)
  end
end
