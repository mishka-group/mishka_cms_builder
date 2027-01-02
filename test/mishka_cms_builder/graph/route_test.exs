# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.RouteTest do
  @moduledoc """
  The builder's router: an arrow leaves and enters by the sides that face each other, from ports
  on the header line, and every leg is straight.
  """
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Op
  alias MishkaCmsBuilder.Graph.Route
  alias MishkaCmsBuilder.Graph.Route.Search
  alias MishkaCmsBuilder.Graph.Scene

  @moduletag :unit

  @box %{x: 400, y: 400, w: 262, h: 140}

  defp straight?(points) do
    points
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.all?(fn [{x1, y1}, {x2, y2}] -> x1 == x2 or y1 == y2 end)
  end

  # The leg from `port` to `next` runs straight out of `side`, at least the 16 px stub long.
  defp leaves?({x, y}, {nx, ny}, :right), do: ny == y and nx - x >= 16
  defp leaves?({x, y}, {nx, ny}, :left), do: ny == y and x - nx >= 16
  defp leaves?({x, y}, {nx, ny}, :bottom), do: nx == x and ny - y >= 16
  defp leaves?({x, y}, {nx, ny}, :top), do: nx == x and y - ny >= 16

  defp ys(route), do: MapSet.new(route.points, &elem(&1, 1))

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

  describe "left of and above the stage's zero point" do
    defp card(x, y), do: %{x: x, y: y, w: 262, h: 120}

    defp shifted({x, y}, {dx, dy}), do: {x + dx, y + dy}

    # Cards in each other's way, two lines back and one round a card between its ends, so the
    # middle lane, the outer lane, a corridor and the search all have a line.
    test "a line is the one the same cards have further right and down" do
      boxes = %{
        "a" => card(2000, 2000),
        "b" => card(2400, 2000),
        "c" => card(2800, 2000),
        "d" => card(2400, 2300),
        "e" => card(2000, 2300)
      }

      edges =
        for {from, to} <- [{"a", "b"}, {"a", "c"}, {"c", "a"}, {"d", "b"}, {"e", "c"}, {"c", "e"}],
            do: %{id: from <> to, from: from, to: to, label: nil, tone: :plain}

      opts = [ports: [sides: [:left, :right, :top, :bottom], anchor: :header], edge: [lane: 8]]
      by = {-3100, -2700}
      moved = Map.new(boxes, fn {id, box} -> {id, %{box | x: box.x - 3100, y: box.y - 2700}} end)

      for sides <- [opts, []] do
        here = Route.routes(%{boxes: boxes, edges: edges}, sides)
        there = Route.routes(%{boxes: moved, edges: edges}, sides)

        for %{id: id} <- edges do
          assert there[id].points == Enum.map(here[id].points, &shifted(&1, by)), id
          assert there[id].shape == here[id].shape
        end
      end
    end

    test "the outer lane of two cards at the left edge runs left of both" do
      boxes = %{"a" => card(0, 0), "b" => card(0, 400)}

      for {side, axis} <- [left: 0, top: 1] do
        boxes = if side == :top, do: %{boxes | "b" => card(400, 0)}, else: boxes
        opts = [ports: [sides: [side], anchor: :center]]
        edge = %{id: "e", from: "a", to: "b", label: nil, tone: :plain}
        %{"e" => route} = Route.routes(%{boxes: boxes, edges: [edge]}, opts)

        assert Enum.min(Enum.map(route.points, &elem(&1, axis))) < 0, "#{side}"
      end
    end
  end

  describe "an edge from a box to itself" do
    defp loop(id, box_id, label),
      do: %{id: id, from: box_id, to: box_id, label: label, tone: :loop}

    # A label's pill as `Route.Label` sizes it, centred on its point.
    defp label_pill({x, y}, text) do
      half = div(String.length(text) * 7 + 38, 2)
      {x - half, y - 12, x + half, y + 12}
    end

    defp inside?({x, y}, box),
      do: x > box.x and x < box.x + box.w and y > box.y and y < box.y + box.h

    defp meets?({l1, t1, r1, b1}, {l2, t2, r2, b2}),
      do: l1 < r2 and l2 < r1 and t1 < b2 and t2 < b1

    defp rect(box), do: {box.x, box.y, box.x + box.w, box.y + box.h}

    test "is an arc round the top right corner, out of the right side under the header and into the top" do
      routes =
        Route.routes(%{boxes: %{"a" => @box}, edges: [loop("l", "a", "Still pending, max 2")]})

      route = routes["l"]
      right = @box.x + @box.w
      assert %{shape: :self, from_side: :right, to_side: :top} = route
      assert straight?(route.points)
      assert [{^right, start} | _] = route.points
      assert start >= @box.y + 44, "it leaves under the header, clear of its port and the \"+\""
      assert {into, top} = List.last(route.points)
      assert top == @box.y and into > @box.x and into < right

      middle = route.points |> Enum.drop(1) |> Enum.drop(-1)
      refute Enum.any?(middle, &inside?(&1, @box))
      assert Enum.all?(middle, fn {x, _y} -> x >= right + 40 or x < right end)

      label = label_pill(route.label, "Still pending, max 2")
      refute meets?(label, rect(@box)), "the label sits outside the box"
      assert elem(label, 3) < @box.y, "above it, off the header and the ends"
    end

    test "several on one box nest outward, neither their arcs nor their labels meeting" do
      edges = for n <- 1..3, do: loop("l#{n}", "a", "round #{n}, max 2")
      routes = Route.routes(%{boxes: %{"a" => @box}, edges: edges})

      points = Enum.flat_map(routes, fn {_id, route} -> route.points end)
      assert length(points) == length(Enum.uniq(points))

      pills =
        Enum.map(routes, fn {id, route} ->
          label_pill(route.label, "round #{String.last(id)}, max 2")
        end)

      for {a, i} <- Enum.with_index(pills), {b, j} <- Enum.with_index(pills), i < j do
        refute meets?(a, b)
      end

      tops = Enum.map(~w(l1 l2 l3), &(routes[&1].points |> Enum.at(2) |> elem(1)))
      assert tops == Enum.sort(tops, :desc), "each next arc runs higher"
    end

    test "goes over the top wherever the box stands, the stage having no upper edge" do
      for y <- [400, 8, 0, -300] do
        box = %{@box | y: y}
        route = Route.routes(%{boxes: %{"a" => box}, edges: [loop("l", "a", "again")]})["l"]

        assert %{shape: :self, to_side: :top} = route
        assert route.points |> List.last() |> elem(1) == y
        assert route.points |> Enum.map(&elem(&1, 1)) |> Enum.min() < y
        refute meets?(label_pill(route.label, "again"), rect(box))
      end
    end

    test "another edge's label keeps off the arc's label" do
      other = %{@box | x: @box.x + 262 + 96}

      routes =
        Route.routes(%{
          boxes: %{"a" => @box, "b" => other},
          edges: [
            loop("l", "a", "Still pending, max 2"),
            %{id: "e", from: "a", to: "b", label: "next"}
          ]
        })

      refute meets?(
               label_pill(routes["l"].label, "Still pending, max 2"),
               label_pill(routes["e"].label, "next")
             )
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
          containers: [
            %{id: "a", x: 8, y: 8},
            %{id: "b", x: 400, y: 200},
            %{id: "c", x: 400, y: 600}
          ],
          nodes: [%{id: "n1", container: "a"}],
          edges: [%{id: "ab", from: "a", to: "b"}, %{id: "ba", from: "c", to: "a"}]
        })

      {:ok, op} = Op.build(%{kind: :add_node, container: "a", item: %{label: "One more"}})
      {:ok, grown, _id} = Op.apply_to(op, graph)

      before = Scene.build(graph).routes
      later = Scene.build(grown).routes

      assert hd(before["ab"].points) == hd(later["ab"].points)
      assert List.last(before["ba"].points) == List.last(later["ba"].points)
    end
  end

  describe "slots" do
    test "two edges out of one side leave at their own points, in the order of their targets" do
      boxes = %{
        "a" => %{x: 8, y: 200, w: 262, h: 140},
        "up" => %{x: 500, y: 8, w: 262, h: 92},
        "down" => %{x: 500, y: 400, w: 262, h: 92}
      }

      edges = [%{id: "to-down", from: "a", to: "down"}, %{id: "to-up", from: "a", to: "up"}]
      routes = Route.routes(%{boxes: boxes, edges: edges})
      {_x, up_y} = hd(routes["to-up"].points)
      {_x, down_y} = hd(routes["to-down"].points)

      assert routes["to-up"].from_side == :right and routes["to-down"].from_side == :right
      assert up_y < down_y
    end

    defp segments(points), do: Enum.chunk_every(points, 2, 1, :discard)

    # The shortest distance between two straight legs.
    defp apart([{ax1, ay1}, {ax2, ay2}], [{bx1, by1}, {bx2, by2}]) do
      dx = max(0, max(min(ax1, ax2) - max(bx1, bx2), min(bx1, bx2) - max(ax1, ax2)))
      dy = max(0, max(min(ay1, ay2) - max(by1, by2), min(by1, by2) - max(ay1, ay2)))
      max(dx, dy)
    end

    defp clearance(one, two) do
      for a <- segments(one.points), b <- segments(two.points), reduce: :infinity do
        acc -> min(acc, apart(a, b))
      end
    end

    defp sides_of(route, :from), do: route.from_side
    defp sides_of(route, :to), do: route.to_side

    test "edges each way between two boxes in a row take separate sides, well apart" do
      boxes = %{"a" => %{x: 8, y: 8, w: 262, h: 140}, "b" => %{x: 500, y: 8, w: 262, h: 140}}
      edges = [%{id: "go", from: "a", to: "b"}, %{id: "back", from: "b", to: "a"}]
      routes = Route.routes(%{boxes: boxes, edges: edges})
      go = routes["go"]
      back = routes["back"]

      assert {go.from_side, go.to_side} == {:right, :left}
      refute sides_of(back, :from) in [:left, :right] or sides_of(back, :to) in [:left, :right]
      assert clearance(go, back) >= 24
      assert MapSet.disjoint?(ys(go), ys(back))
      assert straight?(back.points)
    end

    test "edges each way between two boxes in a column take separate sides, well apart" do
      boxes = %{"a" => %{x: 8, y: 8, w: 262, h: 140}, "b" => %{x: 8, y: 400, w: 262, h: 140}}
      edges = [%{id: "go", from: "a", to: "b"}, %{id: "back", from: "b", to: "a"}]
      routes = Route.routes(%{boxes: boxes, edges: edges})
      go = routes["go"]
      back = routes["back"]

      assert {go.from_side, go.to_side} == {:bottom, :top}
      refute sides_of(back, :from) in [:top, :bottom] or sides_of(back, :to) in [:top, :bottom]
      assert clearance(go, back) >= 24
    end

    test "a loop back along a row takes the outer lane under the cards, a plain one back does not" do
      boxes = %{
        "a" => %{x: 8, y: 8, w: 262, h: 140},
        "b" => %{x: 400, y: 8, w: 262, h: 140},
        "c" => %{x: 800, y: 8, w: 262, h: 140}
      }

      edges = [
        %{id: "ab", from: "a", to: "b"},
        %{id: "bc", from: "b", to: "c"},
        %{id: "loop", from: "c", to: "a", tone: :loop, max_visits: 3},
        %{id: "back", from: "c", to: "a"}
      ]

      routes = Route.routes(%{boxes: boxes, edges: edges})

      assert {routes["loop"].from_side, routes["loop"].to_side} == {:bottom, :bottom}
      assert Enum.all?(routes["loop"].points, fn {_x, y} -> y >= 148 end)
      assert routes["back"].from_side == :left
    end

    test "a pair each way keeps its own sides when the kind allows no other" do
      boxes = %{"a" => %{x: 8, y: 8, w: 262, h: 140}, "b" => %{x: 500, y: 8, w: 262, h: 140}}
      edges = [%{id: "go", from: "a", to: "b"}, %{id: "back", from: "b", to: "a"}]
      routes = Route.routes(%{boxes: boxes, edges: edges}, ports: [sides: [:left, :right]])

      assert routes["back"].from_side in [:left, :right]
      assert MapSet.disjoint?(ys(routes["go"]), ys(routes["back"]))
    end
  end

  describe "stubs and corners" do
    property "every line is straight legs, out of and into its ports by at least a stub" do
      check all(
              x <- StreamData.integer(8..900),
              y <- StreamData.integer(8..900),
              h <- StreamData.integer(92..300),
              to_h <- StreamData.integer(92..300)
            ) do
        to = %{x: x, y: y, w: 262, h: to_h}
        from = %{@box | h: h}
        route = Route.path(from, to)

        assert straight?(route.points)
        assert length(route.points) >= 2

        [first, second | _rest] = route.points
        [last, before | _rest] = Enum.reverse(route.points)

        assert leaves?(first, second, route.from_side)
        assert leaves?(last, before, route.to_side)
      end
    end

    test "an outer lane between two ports on one line goes round both boxes, out of each side" do
      beside = %{@box | x: 123}
      above = %{@box | y: 245}

      for {to, side} <- [{beside, :right}, {beside, :left}, {above, :top}, {above, :bottom}] do
        route = Route.path(@box, to, ports: [sides: [side]])
        [first, second | _rest] = route.points
        [last, before | _rest] = Enum.reverse(route.points)

        assert {route.from_side, route.to_side} == {side, side}
        assert straight?(route.points)
        assert leaves?(first, second, side)
        assert leaves?(last, before, side)
      end
    end

    test "corners are rounded in d, and the points keep the square corners" do
      route = Route.path(@box, %{@box | x: 900, y: 700})

      assert route.d =~ "Q"
      assert Route.d(route.points, 0) =~ ~r/^M\d+ \d+( [HV]\d+)+$/
      assert straight?(route.points)
    end
  end

  describe "round the cards" do
    defp cuts_any?(route, boxes) do
      route.points
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.any?(fn [a, b] -> Enum.any?(boxes, &Search.cuts?(a, b, Search.rect(&1))) end)
    end

    test "an arrow past the next card in a row goes round it, not through it" do
      boxes = %{
        "a" => %{x: 8, y: 8, w: 262, h: 140},
        "b" => %{x: 366, y: 8, w: 262, h: 140},
        "c" => %{x: 724, y: 8, w: 262, h: 140}
      }

      edges =
        for {f, t} <- [{"a", "b"}, {"b", "c"}, {"a", "c"}], do: %{id: f <> t, from: f, to: t}

      routes = Route.routes(%{boxes: boxes, edges: edges})

      refute cuts_any?(routes["ac"], [boxes["b"]])
      assert straight?(routes["ac"].points)
    end

    test "a loop back to an earlier card in the row goes round the cards between" do
      boxes = %{
        "work" => %{x: 366, y: 8, w: 262, h: 148},
        "check" => %{x: 724, y: 8, w: 262, h: 148},
        "start" => %{x: 8, y: 8, w: 262, h: 92},
        "done" => %{x: 724, y: 196, w: 262, h: 96}
      }

      edges = [
        %{id: "p1", from: "start", to: "work"},
        %{id: "p2", from: "work", to: "check"},
        %{id: "p3", from: "work", to: "done"},
        %{id: "p4", from: "check", to: "start"}
      ]

      routes = Route.routes(%{boxes: boxes, edges: edges})

      refute cuts_any?(routes["p4"], [boxes["work"], boxes["done"]])
      refute cuts_any?(routes["p3"], [boxes["check"]])
    end

    test "many arrows out of one column to cards far behind others keep off every card" do
      column = for i <- 0..5, into: %{}, do: {"c#{i}", %{x: 8, y: 8 + i * 180, w: 262, h: 140}}
      middle = for i <- 0..5, into: %{}, do: {"m#{i}", %{x: 366, y: 8 + i * 180, w: 262, h: 140}}
      far = for i <- 0..5, into: %{}, do: {"f#{i}", %{x: 1082, y: 8 + i * 180, w: 262, h: 140}}
      boxes = column |> Map.merge(middle) |> Map.merge(far)

      edges = for i <- 0..5, do: %{id: "e#{i}", from: "c#{i}", to: "f#{5 - i}"}
      routes = Route.routes(%{boxes: boxes, edges: edges})

      for %{id: id, from: from, to: to} <- edges do
        others = boxes |> Map.drop([from, to]) |> Map.values()
        refute cuts_any?(routes[id], others), "#{id} cuts a card"
      end
    end

    property "no arrow runs through a card that is not one of its ends" do
      check all(
              spots <-
                StreamData.uniq_list_of(
                  StreamData.tuple({StreamData.integer(0..3), StreamData.integer(0..3)}),
                  min_length: 3,
                  max_length: 7
                ),
              pairs <-
                StreamData.list_of(
                  StreamData.tuple({StreamData.integer(0..6), StreamData.integer(0..6)}),
                  min_length: 1,
                  max_length: 8
                )
            ) do
        boxes =
          for {{col, row}, i} <- Enum.with_index(spots),
              into: %{},
              do: {"b#{i}", %{x: 8 + col * 400, y: 8 + row * 260, w: 262, h: 140}}

        n = map_size(boxes)

        edges =
          for {{f, t}, i} <- Enum.with_index(pairs),
              f < n,
              t < n,
              f != t,
              do: %{id: "e#{i}", from: "b#{f}", to: "b#{t}"}

        routes = Route.routes(%{boxes: boxes, edges: edges})

        for %{id: id, from: from, to: to} <- edges do
          others = boxes |> Map.drop([from, to]) |> Map.values()
          refute cuts_any?(routes[id], others), "#{id} #{from}->#{to} cuts a card"
          assert straight?(routes[id].points)
        end
      end
    end
  end

  describe "lanes" do
    defp middle_legs(route) do
      legs = Enum.chunk_every(route.points, 2, 1, :discard)
      legs |> Enum.drop(1) |> Enum.drop(-1)
    end

    defp shared?([{ax1, ay1}, {ax2, ay2}], [{bx1, by1}, {bx2, by2}]) do
      cond do
        ax1 == ax2 and bx1 == bx2 and ax1 == bx1 ->
          min(max(ay1, ay2), max(by1, by2)) > max(min(ay1, ay2), min(by1, by2))

        ay1 == ay2 and by1 == by2 and ay1 == by1 ->
          min(max(ax1, ax2), max(bx1, bx2)) > max(min(ax1, ax2), min(bx1, bx2))

        true ->
          false
      end
    end

    test "arrows that turn in one channel run in lanes, not on top of each other" do
      boxes = %{
        "a" => %{x: 8, y: 8, w: 262, h: 140},
        "b" => %{x: 8, y: 300, w: 262, h: 140},
        "c" => %{x: 600, y: 150, w: 262, h: 140},
        "d" => %{x: 600, y: 500, w: 262, h: 140}
      }

      edges = [
        %{id: "ac", from: "a", to: "c"},
        %{id: "ad", from: "a", to: "d"},
        %{id: "bc", from: "b", to: "c"},
        %{id: "bd", from: "b", to: "d"}
      ]

      routes = Route.routes(%{boxes: boxes, edges: edges})

      for {id, one} <- routes, {other, two} <- routes, id < other do
        for leg <- middle_legs(one),
            leg2 <- middle_legs(two),
            do: refute(shared?(leg, leg2), "#{id} and #{other} share a leg")
      end

      for {_id, route} <- routes, do: assert(straight?(route.points))
    end
  end

  describe "labels" do
    defp pill({x, y}, text) do
      w = String.length(text) * 7 + 22
      {x - div(w, 2), y - 11, x + div(w, 2), y + 11}
    end

    defp on_line?({x, y}, points) do
      points
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.any?(fn [{x1, y1}, {x2, y2}] ->
        x in min(x1, x2)..max(x1, x2) and y in min(y1, y2)..max(y1, y2)
      end)
    end

    defp overlap?({l1, t1, r1, b1}, {l2, t2, r2, b2}),
      do: l1 < r2 and l2 < r1 and t1 < b2 and t2 < b1

    test "a label sits on its line, off every card and every other label, given room" do
      boxes = %{
        "start" => %{x: 8, y: 8, w: 262, h: 92},
        "work" => %{x: 366, y: 8, w: 262, h: 148},
        "check" => %{x: 900, y: 8, w: 262, h: 148},
        "done" => %{x: 900, y: 196, w: 262, h: 96}
      }

      edges = [
        %{id: "p1", from: "start", to: "work", label: nil},
        %{id: "p2", from: "work", to: "check", label: "saved"},
        %{id: "p3", from: "work", to: "done", label: "failed"},
        %{id: "p4", from: "check", to: "work", label: "retry · 3×"}
      ]

      routes = Route.routes(%{boxes: boxes, edges: edges})
      labelled = for %{id: id, label: text} <- edges, text, do: {id, pill(routes[id].label, text)}

      for {id, pill} <- labelled do
        for {name, box} <- boxes, do: refute(overlap?(pill, Search.rect(box)), "#{id} on #{name}")

        for {other, pill2} <- labelled,
            other != id,
            do: refute(overlap?(pill, pill2), "#{id} on #{other}")

        assert on_line?(routes[id].label, routes[id].points)
      end
    end

    test "a condition, a plain pipe and a loop back between two close groups keep their labels apart" do
      boxes = %{
        "pause" => %{x: 8, y: 8, w: 262, h: 92},
        "call" => %{x: 470, y: 8, w: 262, h: 92}
      }

      edges = [
        %{id: "plain", from: "pause", to: "call", label: nil},
        %{id: "ok", from: "pause", to: "call", label: "if ok"},
        %{id: "loop", from: "call", to: "pause", label: "try again, max 3"}
      ]

      routes = Route.routes(%{boxes: boxes, edges: edges})
      labelled = for %{id: id, label: text} <- edges, text, do: {id, pill(routes[id].label, text)}

      for {id, pill} <- labelled, {other, pill2} <- labelled, id < other do
        refute overlap?(pill, pill2), "#{id} on #{other}"
      end

      for {id, pill} <- labelled, {name, box} <- boxes do
        refute overlap?(pill, Search.rect(box)), "#{id} on #{name}"
      end

      for id <- ~w(plain ok), do: assert(clearance(routes[id], routes["loop"]) >= 24)
    end

    test "labels of a pair each way, and after an end is moved back, never overlap" do
      boxes = %{
        "start" => %{x: 8, y: 8, w: 262, h: 92},
        "work" => %{x: 366, y: 8, w: 262, h: 148},
        "check" => %{x: 760, y: 8, w: 262, h: 148},
        "done" => %{x: 760, y: 196, w: 262, h: 96}
      }

      edges = [
        %{id: "p1", from: "start", to: "work", label: "go on"},
        %{id: "p2", from: "work", to: "check", label: "saved"},
        %{id: "p3", from: "work", to: "start", label: "failed"},
        %{id: "p4", from: "check", to: "work", label: "retry · 3×"}
      ]

      routes = Route.routes(%{boxes: boxes, edges: edges})
      labelled = for %{id: id, label: text} <- edges, do: {id, pill(routes[id].label, text)}

      for {id, pill} <- labelled, {other, pill2} <- labelled, id < other do
        refute overlap?(pill, pill2), "#{id} on #{other}"
      end

      for {id, pill} <- labelled, {name, box} <- boxes do
        refute overlap?(pill, Search.rect(box)), "#{id} on #{name}"
      end
    end
  end

  describe "labels of lines out of one port" do
    @texts ["1. Success", "2. Failure", "3. Approved"]

    # The badge the canvas draws round a label: as wide as its text and its padding, 24 px high.
    defp badge({x, y}, text) do
      w = String.length(text) * 7 + 38
      {x - div(w, 2), y - 12, x + div(w, 2), y + 12}
    end

    defp leg_rects(points) do
      points
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.map(fn [{x1, y1}, {x2, y2}] ->
        {min(x1, x2), min(y1, y2), max(x1, x2), max(y1, y2)}
      end)
    end

    defp touches?({l1, t1, r1, b1}, {l2, t2, r2, b2}),
      do: l1 <= r2 and l2 <= r1 and t1 <= b2 and t2 <= b1

    defp fan(source, targets, opts) do
      boxes = Map.new([{"source", source} | Enum.with_index(targets, &{"t#{&2}", &1})])

      edges =
        for {text, n} <- Enum.with_index(@texts),
            do: %{id: "e#{n}", from: "source", to: "t#{n}", label: text}

      {boxes, edges, Route.routes(%{boxes: boxes, edges: edges}, opts)}
    end

    defp assert_spread({boxes, edges, routes}) do
      badges = for %{id: id, label: text} <- edges, do: {id, badge(routes[id].label, text)}

      for {id, badge} <- badges,
          {other, route} <- routes,
          other != id,
          leg <- leg_rects(route.points) do
        refute touches?(badge, leg), "the badge of #{id} sits on #{other}'s line #{inspect(leg)}"
      end

      for {id, badge} <- badges, {other, badge2} <- badges, id < other do
        refute touches?(badge, badge2), "the badge of #{id} sits on #{other}'s"
      end

      for {id, badge} <- badges, {name, box} <- boxes do
        refute touches?(badge, Search.rect(box)), "the badge of #{id} sits on #{name}"
      end

      for %{id: id} <- edges, do: assert(on_line?(routes[id].label, routes[id].points))
    end

    @down [direction: :down, edge: [stub: 16]]

    test "three lines out of a card's foot each keep their badge off the others' lines and bends" do
      source = %{x: 300, y: 0, w: 262, h: 140}
      targets = for x <- [300, 620, 940], do: %{x: x, y: 300, w: 262, h: 140}

      assert_spread(fan(source, targets, @down))
    end

    test "three lines out of a card's head, to groups above it, keep their badges apart" do
      source = %{x: 300, y: 400, w: 262, h: 140}
      targets = for x <- [300, 620, 940], do: %{x: x, y: 0, w: 262, h: 140}

      assert_spread(fan(source, targets, @down))
    end

    test "three lines out of a card's right side keep their badges off each other's lines" do
      source = %{x: 0, y: 300, w: 262, h: 140}
      targets = for y <- [300, 520, 740], do: %{x: 640, y: y, w: 262, h: 140}

      assert_spread(fan(source, targets, []))
    end

    test "three lines out of a card's left side keep their badges off each other's lines" do
      source = %{x: 900, y: 300, w: 262, h: 140}
      targets = for y <- [300, 520, 740], do: %{x: 0, y: y, w: 262, h: 140}

      assert_spread(fan(source, targets, []))
    end
  end

  describe "a graph that flows down" do
    @decide %{x: 300, y: 40, w: 262, h: 140}
    @publish %{x: 0, y: 300, w: 262, h: 140}
    @back %{x: 300, y: 300, w: 262, h: 140}
    @learn %{x: 150, y: 560, w: 262, h: 140}
    @boxes %{"decide" => @decide, "publish" => @publish, "back" => @back, "learn" => @learn}
    @down [direction: :down, edge: [stub: 16]]

    defp pipe(id, from, to, data \\ %{}), do: %{id: id, from: from, to: to, data: data}

    defp design(data \\ %{}) do
      edges = [
        pipe("ok", "decide", "publish", Map.get(data, "ok", %{})),
        pipe("no", "decide", "back"),
        pipe("p", "publish", "learn"),
        pipe("b", "back", "learn")
      ]

      Route.routes(%{boxes: @boxes, edges: edges}, @down)
    end

    test "a target below and to the side is reached foot to head, not side to side" do
      assert {Route.path(@decide, @publish, @down).from_side,
              Route.path(@decide, @publish, @down).to_side} ==
               {:bottom, :top}

      assert Route.path(@decide, @publish).from_side == :left
    end

    test "a branch leaves its card's foot on one grey trunk and splits under it, each label on its own branch" do
      routes = design()
      %{"ok" => ok, "no" => no} = routes
      foot = {431, 180}

      assert hd(ok.points) == foot and hd(no.points) == foot
      assert ok.trunks == [{foot, {431, 220}}]
      assert no.trunks == [{foot, {431, 220}}]
      assert Enum.at(ok.points, 1) == {431, 220}
      assert straight?(ok.points) and straight?(no.points)

      {_x, ly} = no.label
      assert ly > 220 and ly < 300
    end

    test "a join meets on one trunk over its card's head" do
      %{"p" => p, "b" => b} = design()
      head = {281, 560}

      assert List.last(p.points) == head and List.last(b.points) == head
      assert p.trunks == [{{281, 520}, head}] and b.trunks == [{{281, 520}, head}]
    end

    # Four starts side by side over two groups: the first three meet "main", the last meets "side".
    @starts for n <- 0..3, into: %{}, do: {"s#{n}", %{x: n * 320, y: 0, w: 262, h: 140}}
    @main %{x: 320, y: 300, w: 262, h: 140}
    @side %{x: 960, y: 300, w: 262, h: 140}
    @meets %{"main" => @main, "side" => @side} |> Map.merge(@starts)

    defp meet_routes(pairs) do
      edges = for {id, to} <- pairs, do: pipe("to_" <> id, id, to, %{"kind" => "meet"})
      Route.routes(%{boxes: @meets, edges: edges}, @down)
    end

    defp track(route) do
      route.points |> Enum.chunk_every(2, 1, :discard) |> Enum.find_value(&flat_leg/1)
    end

    defp flat_leg([{x1, y}, {x2, y}]) when x1 != x2, do: y
    defp flat_leg(_leg), do: nil

    test "lines that meet one group run along one track toward it, each label on its own drop" do
      routes = meet_routes([{"s0", "main"}, {"s2", "main"}, {"s3", "main"}])
      [s0, s2, s3] = Enum.map(~w(to_s0 to_s2 to_s3), &Map.fetch!(routes, &1))

      assert track(s0) == track(s2) and track(s2) == track(s3)
      assert [s0, s2, s3] |> Enum.map(&List.last(&1.points)) |> Enum.uniq() |> length() == 1

      for route <- [s2, s3] do
        {lx, ly} = route.label
        {sx, sy} = hd(route.points)
        assert lx == sx and ly > sy and ly < track(route), "the label is on its own drop"
      end
    end

    test "lines that meet different groups never share a track" do
      routes = meet_routes([{"s0", "side"}, {"s2", "main"}, {"s3", "main"}])
      [far, near, nearer] = Enum.map(~w(to_s0 to_s2 to_s3), &track(Map.fetch!(routes, &1)))

      assert near == nearer, "the lines to one group still share theirs"
      assert far != near, "the line to the other group runs on its own"
    end

    test "a graph that flows right shares no trunk" do
      routes =
        Route.routes(%{
          boxes: @boxes,
          edges: [pipe("ok", "decide", "publish"), pipe("no", "decide", "back")]
        })

      assert Enum.all?(routes, fn {_id, route} -> route.trunks == [] end)
    end
  end

  describe "a line set by hand" do
    @left %{x: 0, y: 40, w: 262, h: 140}
    @right %{x: 500, y: 40, w: 262, h: 140}

    defp one(data, boxes \\ %{"a" => @left, "b" => @right}) do
      %{boxes: boxes, edges: [%{id: "e", from: "a", to: "b", data: data}]}
      |> Route.routes([])
      |> Map.fetch!("e")
    end

    test "a pinned side is kept, wherever the cards go" do
      plain = one(%{})
      pinned = one(%{"route" => %{"from" => "bottom", "to" => "top"}})
      moved = one(%{"route" => %{"from" => "bottom"}}, %{"a" => @left, "b" => %{@right | y: 400}})

      assert {plain.from_side, plain.to_side} == {:right, :left}
      assert {pinned.from_side, pinned.to_side} == {:bottom, :top}
      assert on_side?(hd(pinned.points), @left, :bottom)
      assert moved.from_side == :bottom
      assert straight?(pinned.points)
    end

    test "a bend moves the leg it turns on that far across itself, and nothing else" do
      apart = %{"a" => @left, "b" => %{@right | y: 200}}
      plain = one(%{}, apart)
      bent = one(%{"route" => %{"bend" => 40}}, apart)

      [{x1, _}, {mx, _}, {mx, _}, {x4, _}] = plain.points
      assert [{^x1, _}, {bx, _}, {bx, _}, {^x4, _}] = bent.points
      assert bx == mx + 40
    end

    test "a side the kind's ports do not allow is not pinned" do
      line =
        %{
          boxes: %{"a" => @left, "b" => @right},
          edges: [%{id: "e", from: "a", to: "b", data: %{"route" => %{"from" => "top"}}}]
        }
        |> Route.routes(ports: [sides: [:left, :right]])
        |> Map.fetch!("e")

      assert line.from_side == :right
    end
  end

  test "the SVG d draws the points, one H or V per leg" do
    assert Route.d([{8, 8}, {40, 8}, {40, 90}]) == "M8 8 H40 V90"
  end
end
