# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Route.Sides do
  @moduledoc """
  Which sides of its two boxes an edge leaves and enters by, and where a port on a side sits.

  The sides are the ones that face each other: a target to the right is entered on its left from
  the source's right, a target to the left on its right from the source's left, a target below on
  its top from the source's bottom, a target above on its bottom from the source's top. A target
  both to the side and below (or above) is reached the way the kind's graph flows (`direction`):
  across for `:right`, the default, so a row reads left to right; down for `:down`, so a branch
  leaves its source's foot and enters its targets' heads, as a flow drawn top to bottom does. Two boxes
  too close for a line to turn between them (less than two stubs apart on every axis), and an
  edge from a box to itself, take the outer lane: out of the right side and back into the right
  side. A kind's `ports sides` may leave sides out; the first facing pair it allows is used.

  A port on the left or right side sits on the header line (`ports anchor: :header`, the
  default), so a card that grows moves none of its side ports, or at the middle of the card's
  height (`anchor: :middle`). A port on the top or bottom sits at the middle of the side.
  """
  alias MishkaCmsBuilder.Graph.Layout

  @all [:left, :right, :top, :bottom]

  @typedoc "A side of a box."
  @type side :: :left | :right | :top | :bottom

  @doc "The sides an edge from box `from` to box `to` leaves and enters by."
  @spec pick(Layout.box(), Layout.box(), keyword()) :: {side(), side()}
  def pick(from, to, opts \\ []) do
    allowed = allowed(opts)
    gap = 2 * stub(opts)

    candidates = facing(from, to, gap, Keyword.get(opts, :direction, :right))

    Enum.find(candidates ++ outer(allowed), fn {out, into} ->
      out in allowed and into in allowed
    end)
  end

  defp facing(same, same, _gap, _direction), do: []

  defp facing(from, to, gap, :down) do
    cond do
      to.y >= from.y + from.h + gap -> [{:bottom, :top}, {:right, :left}, {:left, :right}]
      to.y + to.h + gap <= from.y -> [{:top, :bottom}, {:right, :left}, {:left, :right}]
      true -> across(from, to, gap)
    end
  end

  defp facing(from, to, gap, _right) do
    case across(from, to, gap) do
      [] -> along(from, to, gap)
      sides -> sides
    end
  end

  defp across(from, to, gap) do
    cond do
      to.x >= from.x + from.w + gap -> [{:right, :left}, {:bottom, :top}, {:top, :bottom}]
      to.x + to.w + gap <= from.x -> [{:left, :right}, {:bottom, :top}, {:top, :bottom}]
      true -> []
    end
  end

  defp along(from, to, gap) do
    cond do
      to.y >= from.y + from.h + gap -> [{:bottom, :top}, {:right, :left}, {:left, :right}]
      to.y + to.h + gap <= from.y -> [{:top, :bottom}, {:right, :left}, {:left, :right}]
      true -> []
    end
  end

  @doc """
  `plans` with every pair of edges each way between the same two boxes on separate sides: the
  one that runs back, against the row (out of a left side) or the column (out of a top side),
  takes the outer lane under both boxes (beside both, for a column), so the two lines do not run
  a lane apart along one channel. A loop (a plan with `loop: true`) that runs back takes that
  lane too, so it goes round the cards between, as Node-RED's wires do. A kind whose `ports sides` allows no such lane keeps the
  facing sides, and so does a plan whose sides were pinned by hand (`pinned: true`). A plan is a map with `from_id`, `to_id` and `sides`.
  """
  @spec separate([map()], keyword()) :: [map()]
  def separate(plans, opts \\ []) do
    ways = MapSet.new(plans, &{&1.from_id, &1.to_id})
    allowed = allowed(opts)

    Enum.map(plans, fn %{from_id: from, to_id: to, sides: sides} = plan ->
      lane = back_lane(sides, allowed)

      back? = MapSet.member?(ways, {to, from}) or Map.get(plan, :loop, false)
      pinned? = Map.get(plan, :pinned, false)

      case from != to and lane != nil and back? and not pinned? do
        true -> %{plan | sides: lane}
        false -> plan
      end
    end)
  end

  defp back_lane({:left, :right}, allowed), do: first_lane([:bottom, :top], allowed)
  defp back_lane({:top, :bottom}, allowed), do: first_lane([:right, :left], allowed)
  defp back_lane(_sides, _allowed), do: nil

  defp first_lane(sides, allowed) do
    case Enum.find(sides, &(&1 in allowed)) do
      nil -> nil
      side -> {side, side}
    end
  end

  @doc "Whether `{from_side, to_side}` is the outer lane: both on the same side."
  @spec outer?({side(), side()}) :: boolean()
  def outer?({side, side}), do: true
  def outer?(_sides), do: false

  defp outer(allowed) do
    lanes = for side <- [:right, :left, :bottom, :top], side in allowed, do: {side, side}
    lanes ++ [{hd(allowed), hd(allowed)}]
  end

  @doc """
  The point of `side` of `box` a port sits at, its `slot`-th of `count` (from the top or the
  left), `lane` pixels apart, kept on the side.
  """
  @spec port(Layout.box(), side(), keyword(), {non_neg_integer(), pos_integer()}) ::
          {integer(), integer()}
  def port(box, side, opts \\ [], slot \\ {0, 1})

  def port(box, side, opts, {slot, count}) when side in [:left, :right] do
    x = if side == :left, do: box.x, else: box.x + box.w
    {x, along(anchor_y(box, opts), slot, count, box.y, box.y + box.h, opts)}
  end

  def port(box, side, opts, {slot, count}) do
    y = if side == :top, do: box.y, else: box.y + box.h
    {along(box.x + div(box.w, 2), slot, count, box.x, box.x + box.w, opts), y}
  end

  # The slot-th of `count` points `spread` apart, centred on `at`, kept 6 px inside `low..high`.
  defp along(at, slot, count, low, high, opts) do
    spread = if count > 1, do: max(lane(opts), 10), else: 0
    point = at + round((slot - (count - 1) / 2) * spread)
    point |> max(low + 6) |> min(high - 6)
  end

  defp anchor_y(box, opts) do
    case opts |> Keyword.get(:ports, []) |> Keyword.get(:anchor, :header) do
      :middle -> box.y + div(box.h, 2)
      _header -> box.y + min(div(Layout.metrics().header, 2), div(box.h, 2))
    end
  end

  @doc "The unit step straight out of `side`."
  @spec normal(side()) :: {integer(), integer()}
  def normal(:left), do: {-1, 0}
  def normal(:right), do: {1, 0}
  def normal(:top), do: {0, -1}
  def normal(:bottom), do: {0, 1}

  @doc "The sides a kind's `ports` allows."
  @spec allowed(keyword()) :: [side()]
  def allowed(opts) do
    case opts |> Keyword.get(:ports, []) |> Keyword.get(:sides, @all) do
      [] -> @all
      sides -> sides
    end
  end

  @doc "The kind's `edge` number `key`, or the builder's."
  @spec number(keyword(), atom()) :: non_neg_integer()
  def number(opts, key) do
    defaults = [corner: 6, stub: 16, air: 12, lane: 8]
    opts |> Keyword.get(:edge, []) |> Keyword.get(key, defaults[key])
  end

  defp stub(opts), do: number(opts, :stub)
  defp lane(opts), do: number(opts, :lane)
end
