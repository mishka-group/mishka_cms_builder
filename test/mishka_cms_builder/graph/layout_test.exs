# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.LayoutTest do
  @moduledoc """
  Where containers sit: tidy puts a chain in columns from the stage's 8 px corner, every box is
  worked out in one pass, and a container may be put to every side of the others.
  """
  use ExUnit.Case, async: true

  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Layout
  alias MishkaCmsBuilder.Graph.Layout.Order
  alias MishkaCmsBuilder.Graph.Layout.Place
  alias MishkaCmsBuilder.Graph.Op
  alias MishkaCmsBuilder.Graph.Route.SelfLoop

  @moduletag :unit

  defp graph(containers, edges, nodes \\ []) do
    {:ok, graph} =
      Graph.builder(%{
        containers: Enum.map(containers, &%{id: &1, x: -400, y: -90}),
        nodes: nodes,
        edges: for({from, to} <- edges, do: %{id: "#{from}-#{to}", from: from, to: to})
      })

    graph
  end

  defp at(graph, id), do: Graph.get(graph, id) |> Map.take([:x, :y])

  describe "tidy/2" do
    test "leaves room above a container for its arcs to itself, and more for several" do
      {:ok, graph} =
        Graph.builder(%{
          containers: Enum.map(~w(a b c), &%{id: &1, x: -400, y: -90}),
          edges: [
            %{id: "a-b", from: "a", to: "b"},
            %{id: "b-c", from: "b", to: "c"},
            %{id: "a-a", from: "a", to: "a"},
            %{id: "b-b1", from: "b", to: "b"},
            %{id: "b-b2", from: "b", to: "b"}
          ]
        })

      plain = Layout.tidy(graph(~w(a b c), [{"a", "b"}, {"b", "c"}]))
      tidy = Layout.tidy(graph)

      assert at(tidy, "a").y >= 8 + SelfLoop.room(1).top
      assert at(tidy, "b").y >= 8 + SelfLoop.room(2).top

      assert at(tidy, "c").x - at(tidy, "b").x > at(plain, "c").x - at(plain, "b").x,
             "the container after the one with two arcs moves out for their room"
    end

    test "puts a chain in columns, left to right, on one row" do
      tidy = Layout.tidy(graph(~w(c b a), [{"a", "b"}, {"b", "c"}]))

      assert [8, 8, 8] == Enum.map(~w(a b c), &at(tidy, &1).y)
      assert [xa, xb, xc] = Enum.map(~w(a b c), &at(tidy, &1).x)
      assert xa == 8 and xa < xb and xb < xc
      assert xb - xa == xc - xb
    end

    test "a container goes right of the furthest one that leads into it" do
      tidy = Layout.tidy(graph(~w(a b c d), [{"a", "b"}, {"b", "c"}, {"a", "c"}, {"a", "d"}]))

      assert at(tidy, "c").x > at(tidy, "b").x
      assert at(tidy, "d").x == at(tidy, "b").x
      assert at(tidy, "d").y > at(tidy, "b").y
    end

    test "a loop back does not push the earlier container right" do
      tidy = Layout.tidy(graph(~w(a b c), [{"a", "b"}, {"b", "c"}, {"c", "a"}, {"b", "b"}]))

      assert at(tidy, "a").x == 8
      assert at(tidy, "a").x < at(tidy, "b").x and at(tidy, "b").x < at(tidy, "c").x
    end

    test "an edge between nodes ranks their containers" do
      nodes = [%{id: "n1", container: "a"}, %{id: "n2", container: "b"}]
      tidy = Layout.tidy(graph(~w(b a), [{"n1", "n2"}], nodes))

      assert at(tidy, "a").x < at(tidy, "b").x
    end

    test "stacks one column by each container's height, with no overlap" do
      nodes = for i <- 1..3, do: %{id: "n#{i}", container: "a"}
      tidy = Layout.tidy(graph(~w(s a b), [{"s", "a"}, {"s", "b"}], nodes))
      %{h: h} = Layout.size(tidy, Graph.get(tidy, "a"))

      assert at(tidy, "b").y >= at(tidy, "a").y + h
    end
  end

  describe "tidy/2 orders and levels" do
    @fixtures [
      {~w(start work check done),
       [{"start", "work"}, {"work", "check"}, {"work", "done"}, {"check", "work"}]},
      {~w(a b c d), [{"a", "d"}, {"b", "c"}]},
      {~w(a b c x y z), [{"a", "z"}, {"b", "y"}, {"c", "x"}]},
      {~w(s m n t), [{"s", "n"}, {"s", "m"}, {"m", "t"}, {"n", "t"}]},
      {~w(a b c d e f g),
       [{"a", "b"}, {"a", "c"}, {"b", "g"}, {"c", "d"}, {"c", "e"}, {"e", "f"}, {"d", "f"}]}
    ]

    defp crossings(graph, order) do
      ids = Enum.map(graph.containers, & &1.id)
      links = Order.links(graph)
      ranks = Order.ranks(ids, links)
      Order.crossings(order.(ids, ranks), links, ranks)
    end

    defp as_given(ids, ranks) do
      for rank <- 0..Enum.max(Map.values(ranks)), do: Enum.filter(ids, &(ranks[&1] == rank))
    end

    defp as_drawn(tidy) do
      fn ids, ranks ->
        for rank <- 0..Enum.max(Map.values(ranks)),
            do: ids |> Enum.filter(&(ranks[&1] == rank)) |> Enum.sort_by(&at(tidy, &1).y)
      end
    end

    test "no two cards overlap, and a second tidy changes nothing" do
      for {ids, edges} <- @fixtures do
        tidy = Layout.tidy(graph(ids, edges))

        refute overlapping?(tidy)
        assert Layout.tidy(tidy) == tidy
      end
    end

    test "each column crosses its arrows no more than the graph's own order does" do
      for {ids, edges} <- @fixtures do
        graph = graph(ids, edges)
        tidy = Layout.tidy(graph)

        assert crossings(tidy, as_drawn(tidy)) <= crossings(graph, &as_given/2)
      end

      for {ids, edges} <- Enum.slice(@fixtures, 1..2) do
        tidy = Layout.tidy(graph(ids, edges))
        assert crossings(tidy, as_drawn(tidy)) == 0
      end
    end

    test "a card sits level with the card that feeds it when its column has room" do
      tidy = Layout.tidy(graph(~w(a b c x), [{"a", "b"}, {"b", "c"}, {"x", "c"}]))

      assert at(tidy, "b").y == at(tidy, "a").y
      assert at(tidy, "c").y >= at(tidy, "b").y
    end

    test "direction :down lays a branch out as the design does: targets side by side under it, the join centred under them" do
      edges = [{"decide", "publish"}, {"decide", "back"}, {"publish", "learn"}, {"back", "learn"}]
      tidy = Layout.tidy(graph(~w(decide publish back learn), edges), direction: :down)
      centre = &(at(tidy, &1).x + 131)

      assert at(tidy, "publish").y == at(tidy, "back").y
      assert at(tidy, "publish").y > at(tidy, "decide").y
      assert at(tidy, "learn").y > at(tidy, "publish").y
      assert centre.("publish") < centre.("decide") and centre.("decide") < centre.("back")
      assert centre.("decide") - centre.("publish") == centre.("back") - centre.("decide")
      assert centre.("learn") == centre.("decide")
      assert at(tidy, "back").x - (at(tidy, "publish").x + 262) > 0
    end

    test "on :down the first container with no edge still leads: on top, centred over the first row" do
      edges = [{"decide", "publish"}, {"decide", "back"}]
      tidy = Layout.tidy(graph(~w(start decide publish back), edges), direction: :down)

      assert at(tidy, "start").y == 8
      assert at(tidy, "decide").y > at(tidy, "start").y
      assert at(tidy, "start").x == at(tidy, "decide").x

      right = Layout.tidy(graph(~w(start a b), [{"a", "b"}]))
      assert at(right, "start").y > at(right, "a").y
    end

    test "a container with no edge that is not the first still goes in the row under the rest" do
      tidy = Layout.tidy(graph(~w(a b loose), [{"a", "b"}]), direction: :down)

      assert at(tidy, "loose").y > at(tidy, "b").y
    end

    test "direction :down puts the ranks in rows, top to bottom" do
      tidy = Layout.tidy(graph(~w(a b c), [{"a", "b"}, {"b", "c"}]), direction: :down)

      assert [8, 8, 8] == Enum.map(~w(a b c), &at(tidy, &1).x)
      assert at(tidy, "a").y < at(tidy, "b").y and at(tidy, "b").y < at(tidy, "c").y
    end
  end

  describe "tidy/2 makes room" do
    test "the gap between two columns grows a lane per arrow through it" do
      one = Layout.tidy(graph(~w(a b), [{"a", "b"}]))
      three = Layout.tidy(graph(~w(a b c d e f), [{"a", "b"}, {"c", "d"}, {"e", "f"}]))

      gap = fn tidy, from, to -> at(tidy, to).x - at(tidy, from).x - 262 end

      assert gap.(one, "a", "b") == 96 + 8
      assert gap.(three, "a", "b") == 96 + 3 * 8
    end

    test "a channel with labels is wide enough for its two widest side by side" do
      {:ok, graph} =
        Graph.builder(%{
          containers: Enum.map(~w(a b), &%{id: &1}),
          edges: [
            %{id: "go", from: "a", to: "b", label: "saved and sent on"},
            %{id: "back", from: "b", to: "a", label: "retry · 3×"}
          ]
        })

      tidy = Layout.tidy(graph)
      gap = at(tidy, "b").x - at(tidy, "a").x - 262

      assert gap >= 17 * 7 + 22 + (10 * 7 + 22)
    end

    test "groups with no arrow go in a row under the rest" do
      tidy = Layout.tidy(graph(~w(lone a b other), [{"a", "b"}]))
      %{h: h} = Layout.box(tidy, Graph.get(tidy, "a"))

      assert at(tidy, "a") == %{x: 8, y: 8}
      assert at(tidy, "lone").y >= 8 + h and at(tidy, "lone").y == at(tidy, "other").y
      assert at(tidy, "lone").x < at(tidy, "other").x
      refute overlapping?(tidy)
    end
  end

  describe "land/3" do
    defp placed(graph, ids) do
      boxes = Layout.boxes(graph)
      Enum.map(ids, &boxes[&1])
    end

    defp touches?(%{x: x, y: y}, size, boxes),
      do: Place.hits({x, y}, size, boxes, 0) != []

    test "a new group lands right of the chosen one, on no card" do
      graph = Layout.tidy(graph(~w(a b c), [{"a", "b"}, {"a", "c"}]))
      {x, y} = Layout.land(graph, %{}, near: "a")
      a = Layout.box(graph, Graph.get(graph, "a"))

      assert x > a.x + a.w
      refute touches?(%{x: x, y: y}, {262, 92}, placed(graph, ~w(a b c)))
    end

    test "without a chosen group it lands under the last one, and on an empty stage at the corner" do
      graph = Layout.tidy(graph(~w(a b), [{"a", "b"}]))
      b = Layout.box(graph, Graph.get(graph, "b"))
      {x, y} = Layout.land(graph, %{})

      assert x == b.x and y >= b.y + b.h
      refute touches?(%{x: x, y: y}, {262, 92}, placed(graph, ~w(a b)))
      assert Layout.land(graph(~w(), []), %{}) == {8, 8}
    end

    test "a crowded place gives the nearest free one" do
      {:ok, graph} =
        Graph.builder(%{
          containers: [
            %{id: "a", x: 8, y: 8},
            %{id: "b", x: 366, y: 8},
            %{id: "c", x: 366, y: 140},
            %{id: "d", x: 366, y: 272}
          ]
        })

      at = Layout.land(graph, %{}, near: "a")
      refute touches?(%{x: elem(at, 0), y: elem(at, 1)}, {262, 92}, placed(graph, ~w(a b c d)))
    end
  end

  describe "settle/3 after a group grew" do
    defp stacked do
      {:ok, graph} =
        Graph.builder(%{
          containers: [
            %{id: "a", x: 8, y: 8},
            %{id: "b", x: 8, y: 200},
            %{id: "c", x: 100, y: 350},
            %{id: "beside", x: 600, y: 120}
          ],
          nodes: [%{id: "n1", container: "a"}]
        })

      graph
    end

    defp overlapping?(graph) do
      boxes = graph |> Layout.boxes() |> Map.take(Enum.map(Graph.top(graph), & &1.id))

      for {one, a} <- boxes, {other, b} <- boxes, one < other, reduce: false do
        acc -> acc or Place.hits({a.x, a.y}, {a.w, a.h}, [b], 0) != []
      end
    end

    defp applied(graph, ops) do
      Enum.reduce(ops, graph, fn params, acc ->
        {:ok, op} = Op.build(params)

        case Op.apply_to(op, acc) do
          {:ok, next} -> next
          {:ok, next, _id} -> next
        end
      end)
    end

    test "a step added to a group pushes the groups under it down, in the same ops" do
      graph = stacked()
      refute overlapping?(graph)

      add = for i <- 1..3, do: %{kind: :add_node, container: "a", item: %{id: "s#{i}"}}
      ops = Enum.reduce(add, [], &(&2 ++ Layout.settled(applied(graph, &2), [&1])))
      grown = applied(graph, ops)

      refute overlapping?(grown)
      assert Graph.get(grown, "b").y > 200 and Graph.get(grown, "c").y > 350
      assert Graph.get(grown, "beside").y == 120
    end

    test "nothing moves when the group still fits" do
      graph = stacked()
      op = %{kind: :rename, id: "a", label: "Renamed"}

      assert Layout.settled(graph, [op]) == [op]
      assert Layout.settle(graph, ["a"], why: :grew) == []
    end
  end

  describe "settle/3 after a drop" do
    test "a group dropped on another settles in the nearest free place" do
      graph = Layout.tidy(graph(~w(a b c d), [{"a", "b"}, {"b", "c"}, {"b", "d"}]))
      c = Graph.get(graph, "c")
      drop = %{kind: :place, id: "d", x: c.x + 30, y: c.y + 20}

      assert [^drop, %{kind: :place, id: "d"}] = ops = Layout.settled(graph, [drop])
      landed = applied(graph, ops)

      refute overlapping?(landed)
      assert Map.take(Graph.get(landed, "c"), [:x, :y]) == Map.take(c, [:x, :y])
    end

    test "a group dropped in free space stays where it was let go" do
      graph = Layout.tidy(graph(~w(a b), [{"a", "b"}]))
      drop = %{kind: :place, id: "b", x: 900, y: 600}

      assert Layout.settled(graph, [drop]) == [drop]
    end
  end

  describe "settle/3 after an edge was added" do
    test "a labelled edge between two close groups side by side moves the right one and those after it" do
      {:ok, graph} =
        Graph.builder(%{
          containers: [%{id: "a", x: 8, y: 8}, %{id: "b", x: 374, y: 8}, %{id: "c", x: 740, y: 8}]
        })

      add = %{
        kind: :add_edge,
        item: %{id: "loop", from: "b", to: "a", label: "retry the call, max 3"}
      }

      ops = Layout.settled(graph, [add])
      widened = applied(graph, ops)
      gap = Graph.get(widened, "b").x - 8 - 262

      assert gap >= 21 * 7 + 22
      assert Graph.get(widened, "c").x - Graph.get(widened, "b").x == 740 - 374
      assert Graph.get(widened, "a").x == 8
    end

    test "an edge with room for its label moves nothing" do
      {:ok, graph} =
        Graph.builder(%{containers: [%{id: "a", x: 8, y: 8}, %{id: "b", x: 600, y: 8}]})

      add = %{kind: :add_edge, item: %{id: "go", from: "a", to: "b", label: "ok"}}

      assert Layout.settled(graph, [add]) == [add]
    end
  end

  describe "the 8 px edge" do
    test "nothing tidied lands left of or above it, from anywhere" do
      tidy = Layout.tidy(graph(~w(a b c d e), [{"a", "b"}, {"c", "a"}, {"d", "e"}]))

      for %{x: x, y: y} <- tidy.containers, do: assert(x >= 8 and y >= 8)
    end

    test "a new container wanted past it, with nothing out there, lands at it" do
      assert Layout.land(%Graph{}, %{}, at: {-5, 3}) == {-5, 3}
      assert Layout.land(%Graph{}, %{}) == {8, 8}
    end
  end

  describe "left of and above the others" do
    test "a placed container stays where it was put, a place past any stage is brought back" do
      {:ok, op} = Op.build(%{kind: :place, id: "a", x: -350, y: -240})
      assert {:ok, placed} = Op.apply_to(op, graph(~w(a), []))
      assert at(placed, "a") == %{x: -350, y: -240}

      assert Layout.clamp(120, -40) == {120, -40}
      assert Layout.clamp(-9_000_000, 9_000_000) == {-1_000_000, 1_000_000}
    end

    test "the bounds say how far the stage reaches there, and keep their size from zero" do
      {:ok, graph} =
        Graph.builder(%{containers: [%{id: "a", x: 300, y: 200}, %{id: "b", x: -350, y: -40}]})

      size = Layout.size(graph, Graph.get(graph, "a"))

      assert Layout.bounds(graph) ==
               %{w: 300 + size.w + 8, h: 200 + size.h + 8, left: 358, top: 48}

      {:ok, right} = Graph.builder(%{containers: [%{id: "a", x: 300, y: 200}]})
      assert %{left: 0, top: 0} = Layout.bounds(right)
    end

    test "the bounds hold a container's arcs to itself, over its top and beside it" do
      {:ok, bare} = Graph.builder(%{containers: [%{id: "a", x: 300, y: 8}]})

      {:ok, looped} =
        Graph.builder(%{
          containers: [%{id: "a", x: 300, y: 8}],
          edges: [%{id: "again", from: "a", to: "a"}]
        })

      %{top: top, right: right} = SelfLoop.room(1)
      assert %{top: 0, w: w, h: h, left: 0} = Layout.bounds(bare)
      assert Layout.bounds(looped) == %{top: top, w: w + right, h: h, left: 0}
    end

    test "one let go on another settles at the nearest free place, left of it or above it too" do
      {:ok, graph} =
        Graph.builder(%{containers: [%{id: "a", x: 8, y: 8}, %{id: "b", x: 900, y: 8}]})

      %{w: w, h: h} = Layout.size(graph, Graph.get(graph, "a"))

      assert [_drop, %{kind: :place, id: "b", x: x, y: 8}] =
               Layout.settled(graph, [%{kind: :place, id: "b", x: 20 - w, y: 8}])

      assert x + w < 8

      assert [_drop, %{kind: :place, id: "b", x: 8, y: y}] =
               Layout.settled(graph, [%{kind: :place, id: "b", x: 8, y: 20 - h}])

      assert y + h < 8
    end

    test "under everything is under the lowest box, also when all of them are above zero" do
      box = %{x: -300, y: -900, w: 262, h: 100}
      wall = for n <- 0..40, do: %{box | x: -6000 + n * 290, w: 290, h: 40_000, y: -41_000}

      assert {_x, y} = Place.free({0, -20_000}, {262, 100}, [box | wall], gap: 24, edge: nil)
      assert y < 0
    end
  end

  test "a container's height follows its node count, and the stage bounds every container" do
    nodes = for i <- 1..2, do: %{id: "n#{i}", container: "a"}
    graph = Layout.tidy(graph(~w(a b), [{"a", "b"}], nodes))
    a = Layout.size(graph, Graph.get(graph, "a"))
    b = Layout.size(graph, Graph.get(graph, "b"), width: 300)

    assert a.h > b.h and b.w == 300
    bounds = Layout.bounds(graph)

    for box <- Enum.map(graph.containers, &Layout.box(graph, &1)),
        do: assert(bounds.w > box.x + box.w)
  end

  test "a node's box is its row inside its container" do
    nodes = for i <- 1..2, do: %{id: "n#{i}", container: "a"}
    graph = Layout.tidy(graph(~w(a), [], nodes))
    container = Layout.box(graph, Graph.get(graph, "a"))
    [first, second] = Enum.map(~w(n1 n2), &Layout.box(graph, Graph.get(graph, &1)))
    %{row: row} = Layout.metrics()

    assert second.y - first.y == row
    assert first.x > container.x and first.x + first.w < container.x + container.w
    assert second.y + second.h < container.y + container.h
  end

  test "boxes/2 gives in one pass the box box/3 gives for every container and node" do
    {:ok, graph} =
      Graph.builder(%{
        containers: [
          %{id: "a", x: 40, y: 40},
          %{id: "b", parent: "a"},
          %{id: "c", parent: "b"},
          %{id: "d", parent: "a"},
          %{id: "e", x: 500, y: 90}
        ],
        nodes:
          for(
            {id, home} <- [n1: "a", n2: "a", n3: "b", n4: "c", n5: "d", n6: "e", n7: "e"],
            do: %{id: "#{id}", container: home}
          ) ++ [%{id: "loose"}]
      })

    boxes = Layout.boxes(graph, width: 300)

    for item <- graph.containers ++ graph.nodes,
        do: assert(boxes[item.id] == Layout.box(graph, item, width: 300))

    refute Map.has_key?(boxes, "loose")

    assert Layout.bounds(graph, boxes) == Layout.bounds(graph, width: 300)
  end

  describe "a container inside a container" do
    defp nested do
      {:ok, graph} =
        Graph.builder(%{
          containers: [%{id: "a", x: 40, y: 40}, %{id: "b", x: 900, y: 900}, %{id: "c"}],
          nodes: [%{id: "n1", container: "a"}, %{id: "n2", container: "b"}]
        })

      {:ok, op} = Op.build(%{kind: "nest", id: "b", container: "a"})
      {:ok, graph} = Op.apply_to(op, graph)
      graph
    end

    test "nest puts it inside, and nest with no container takes it out" do
      graph = nested()
      assert Graph.get(graph, "b").parent == "a"
      assert Enum.map(Graph.children(graph, "a"), & &1.id) == ["b"]

      {:ok, op} = Op.build(%{kind: "nest", id: "b"})
      {:ok, out} = Op.apply_to(op, graph)
      assert Graph.get(out, "b").parent == nil
    end

    test "a container never sits inside itself or inside one of its own" do
      graph = nested()

      for {id, into} <- [{"a", "a"}, {"a", "b"}, {"b", "nope"}] do
        {:ok, op} = Op.build(%{kind: "nest", id: id, container: into})
        assert {:error, message} = Op.apply_to(op, graph)
        assert message =~ ~r/\w/
      end
    end

    test "it is drawn in its parent's box, under the parent's nodes, and the parent grows by it" do
      graph = nested()
      parent = Layout.box(graph, Graph.get(graph, "a"))
      child = Layout.box(graph, Graph.get(graph, "b"))
      %{header: header, row: row, inset: inset} = Layout.metrics()

      assert child.x == parent.x + inset
      assert child.y == parent.y + header + row
      assert child.w == parent.w - 2 * inset
      assert parent.y + parent.h >= child.y + child.h
      assert Layout.box(graph, Graph.get(graph, "n2")).y > child.y
    end

    test "an inner container is drawn at its place among the parent's nodes, three deep" do
      {:ok, graph} =
        Graph.builder(%{
          containers: [
            %{id: "g2", x: 40, y: 40},
            %{id: "g3", parent: "g2", place: 1},
            %{id: "g4", parent: "g3"},
            %{id: "g5", parent: "g4", place: 0}
          ],
          nodes: [
            %{id: "wait", container: "g2"},
            %{id: "fan", container: "g2"},
            %{id: "deep", container: "g4"},
            %{id: "pick", container: "g5"}
          ]
        })

      boxes = Layout.boxes(graph)
      %{header: header, row: row, gap: gap} = Layout.metrics()

      for item <- graph.containers ++ graph.nodes,
          do: assert(boxes[item.id] == Layout.box(graph, item))

      assert boxes["g3"].y == boxes["wait"].y + row
      assert boxes["fan"].y == boxes["g3"].y + boxes["g3"].h + gap
      assert boxes["g4"].y == boxes["g3"].y + header
      assert boxes["g5"].y == boxes["g4"].y + header
      assert boxes["deep"].y == boxes["g5"].y + boxes["g5"].h + gap
      assert boxes["g2"].y + boxes["g2"].h > boxes["fan"].y + boxes["fan"].h
    end

    test "tidy places only the containers at the top" do
      graph = Layout.tidy(nested())
      assert Map.take(Graph.get(graph, "b"), [:x, :y]) == %{x: 900, y: 900}
    end
  end

  describe "a label's text" do
    test "is the edge's label, or what the kind's label_text answers" do
      edge = %{id: "e", from: "a", to: "b", label: "retry"}

      assert Layout.label_text(edge, []) == "retry"
      assert Layout.label_text(edge, label_text: &"#{&1.label}, max 3") == "retry, max 3"
      assert Layout.label_width("retry, max 3") > Layout.label_width("retry")
    end

    test "a new edge's gap is widened for the text the kind draws, not the bare label" do
      {:ok, graph} =
        Graph.builder(%{
          containers: [%{id: "a", label: "A", x: 8, y: 8}, %{id: "b", label: "B", x: 370, y: 8}],
          edges: [%{id: "e", from: "a", to: "b", label: "ok"}]
        })

      assert Layout.settle(graph, ["e"], why: :joined) == []

      long = fn _edge -> String.duplicate("x", 40) end

      assert [%{kind: :place, id: "b", x: x} | _rest] =
               Layout.settle(graph, ["e"], why: :joined, label_text: long)

      assert x > 370
    end
  end
end
