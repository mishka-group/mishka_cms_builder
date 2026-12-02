# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.RouteTest do
  @moduledoc """
  The builder's router: an arrow leaves and enters by the sides that face each other, from ports
  on the header line, and every leg is straight.
  """
  use ExUnit.Case, async: true

  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Op
  alias MishkaCmsBuilder.Graph.Route
  alias MishkaCmsBuilder.Graph.Scene

  @moduletag :unit

  @box %{x: 400, y: 400, w: 262, h: 140}

  defp straight?(points) do
    points
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.all?(fn [{x1, y1}, {x2, y2}] -> x1 == x2 or y1 == y2 end)
  end

  defp on_side?({x, y}, box, :left), do: x == box.x and y in box.y..(box.y + box.h)
  defp on_side?({x, y}, box, :right), do: x == box.x + box.w and y in box.y..(box.y + box.h)
  defp on_side?({x, y}, box, :top), do: y == box.y and x in box.x..(box.x + box.w)
  defp on_side?({x, y}, box, :bottom), do: y == box.y + box.h and x in box.x..(box.x + box.w)

  describe "the sides that face each other" do
    @around [
      {{1, 0}, {:right, :left}},
      {{-1, 0}, {:left, :right}},
      {{0, 1}, {:bottom, :top}},
      {{0, -1}, {:top, :bottom}},
      {{1, 1}, {:right, :left}},
      {{-1, 1}, {:left, :right}},
      {{1, -1}, {:right, :left}},
      {{-1, -1}, {:left, :right}}
    ]

    test "a target in each of the eight places is entered on the side that faces the source" do
      for {{dx, dy}, {out, into}} <- @around do
        to = %{@box | x: @box.x + dx * 380, y: @box.y + dy * 260}
        route = Route.path(@box, to)

        assert {route.from_side, route.to_side} == {out, into}, "target at #{dx}, #{dy}"
        assert on_side?(hd(route.points), @box, out)
        assert on_side?(List.last(route.points), to, into)
        assert straight?(route.points)
      end
    end

    test "a box too close to turn between, or the box itself, takes the outer lane" do
      near = Route.path(@box, %{@box | x: @box.x + 20, y: @box.y + 30})
      self = Route.path(@box, @box)

      for route <- [near, self] do
        assert route.shape == :loop and route.from_side == route.to_side
        assert straight?(route.points)
      end

      assert hd(self.points) != List.last(self.points)
    end

    test "a kind that allows only some sides gets only those" do
      to = %{@box | y: @box.y + 300}
      route = Route.path(@box, to, ports: [sides: [:left, :right]])

      assert route.from_side in [:left, :right] and route.to_side in [:left, :right]
    end
  end

  describe "ports" do
    test "a side port sits on the header line, or at the middle with anchor :middle" do
      to = %{@box | x: 900}

      assert {_x, 422} = hd(Route.path(@box, to).points)
      assert {_x, 470} = hd(Route.path(@box, to, ports: [anchor: :middle]).points)
      assert {531, _y} = hd(Route.path(@box, %{@box | y: 900}).points)
    end

    test "a step added to a group moves none of its side ports" do
      {:ok, graph} =
        Graph.builder(%{
          containers: [%{id: "a", x: 8, y: 8}, %{id: "b", x: 400, y: 200}],
          nodes: [%{id: "n1", container: "a"}],
          edges: [%{id: "ab", from: "a", to: "b"}, %{id: "ba", from: "b", to: "a"}]
        })

      {:ok, op} = Op.build(%{kind: :add_node, container: "a", item: %{label: "One more"}})
      {:ok, grown, _id} = Op.apply_to(op, graph)

      before = Scene.build(graph).routes
      later = Scene.build(grown).routes

      assert hd(before["ab"].points) == hd(later["ab"].points)
      assert List.last(before["ba"].points) == List.last(later["ba"].points)
    end
  end

  test "the SVG d draws the points, one H or V per leg" do
    assert Route.d([{8, 8}, {40, 8}, {40, 90}]) == "M8 8 H40 V90"
  end
end
