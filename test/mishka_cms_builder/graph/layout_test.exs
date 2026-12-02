# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.LayoutTest do
  @moduledoc """
  Where containers sit and how edges run between them: tidy puts a chain in columns, a line runs
  right to left, bottom to top or as a loop, and nothing lands past the stage's 8 px edge.
  """
  use ExUnit.Case, async: true

  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Layout
  alias MishkaCmsBuilder.Graph.Op
  alias MishkaCmsBuilder.Graph.Route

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

  defp numbers(d),
    do: ~r/-?\d+/ |> Regex.scan(d) |> List.flatten() |> Enum.map(&String.to_integer/1)

  describe "tidy/2" do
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
      tidy = Layout.tidy(graph(~w(a b), [], nodes))
      %{h: h} = Layout.size(tidy, Graph.get(tidy, "a"))

      assert at(tidy, "b").y >= at(tidy, "a").y + h
    end
  end

  describe "the 8 px edge" do
    test "nothing tidied lands left of or above it, from anywhere" do
      tidy = Layout.tidy(graph(~w(a b c d e), [{"a", "b"}, {"c", "a"}, {"d", "e"}]))

      for %{x: x, y: y} <- tidy.containers, do: assert(x >= 8 and y >= 8)
    end

    test "a placed container is kept inside it" do
      {:ok, op} = Op.build(%{kind: :place, id: "a", x: -50, y: 3})
      assert {:ok, placed} = Op.apply_to(op, graph(~w(a), []))
      assert at(placed, "a") == %{x: 8, y: 8}
      assert Layout.clamp(120, 40) == {120, 40}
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

    for %{id: id} <- graph.containers,
        do: assert(Layout.inner_heights(graph, boxes)[id] == Layout.inner_height(graph, id))

    assert Layout.bounds(graph, boxes) == Layout.bounds(graph, width: 300)
  end

  describe "Route.path/3" do
    @left %{x: 8, y: 8, w: 262, h: 140}

    test "right to left when the target is to the right" do
      to = %{x: 400, y: 200, w: 262, h: 140}
      route = Route.path(@left, to)

      assert route.shape == :side
      assert route.d =~ ~r/^M270 78 H\d+ V270 H400$/
    end

    test "bottom to top when the target is below" do
      to = %{x: 40, y: 300, w: 262, h: 140}
      route = Route.path(@left, to)

      assert route.shape == :down
      assert route.d =~ ~r/^M139 148 V\d+ H171 V300$/
    end

    test "a loop along the right when the target is behind, or the box itself" do
      back = Route.path(%{@left | x: 400}, @left)
      self = Route.path(@left, @left)

      assert back.shape == :loop and self.shape == :loop
      [_sx, _sy, rx | _rest] = numbers(back.d)
      assert rx > 400 + 262
      assert self.d =~ ~r/^M270 54 H\d+ V101 H270$/
    end

    test "no line runs past the stage edge" do
      boxes = [@left, %{x: 8, y: 300, w: 262, h: 92}, %{x: 400, y: 8, w: 262, h: 92}]

      for from <- boxes, to <- boxes, n <- numbers(Route.path(from, to).d), do: assert(n >= 8)
    end

    test "the label sits on the line's middle stretch" do
      route = Route.path(@left, %{x: 400, y: 8, w: 262, h: 140})
      assert route.label == {335, 78}
    end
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

    test "tidy places only the containers at the top" do
      graph = Layout.tidy(nested())
      assert Map.take(Graph.get(graph, "b"), [:x, :y]) == %{x: 900, y: 900}
    end
  end
end
