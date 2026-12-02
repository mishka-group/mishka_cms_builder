# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.SceneTest do
  @moduledoc """
  The scene the graph canvas draws from: the same boxes and lines `Layout` and `Route` give one by
  one, a kind's own router drawing the lines, an edge with an end that has no box kept apart, and
  a drag's lines routed at a trial place without touching the graph.
  """
  use ExUnit.Case, async: true

  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Layout
  alias MishkaCmsBuilder.Graph.Route
  alias MishkaCmsBuilder.Graph.Scene

  @moduletag :unit

  defmodule Straight do
    @moduledoc false
    def routes(%{edges: edges} = input, opts),
      do: for(edge <- edges, route = route(edge, input, opts), into: %{}, do: {edge.id, route})

    def route(%{from: from, to: to}, %{boxes: boxes}, _opts) do
      case boxes do
        %{^from => a, ^to => b} -> straight([{a.x, a.y}, {b.x, b.y}])
        _unplaced -> nil
      end
    end

    defp straight(points),
      do: %{
        points: points,
        d: Route.d(points),
        from_side: :top,
        to_side: :top,
        shape: :straight,
        label: hd(points)
      }
  end

  defp graph do
    {:ok, graph} =
      Graph.builder(%{
        containers: [
          %{id: "a", x: 8, y: 8},
          %{id: "b", x: 400, y: 8},
          %{id: "inner", parent: "a"}
        ],
        nodes: [
          %{id: "n1", container: "a"},
          %{id: "n2", container: "b"},
          %{id: "n3", container: "inner"},
          %{id: "loose"}
        ],
        edges: [
          %{id: "ab", from: "a", to: "b"},
          %{id: "n1n2", from: "n1", to: "n2"},
          %{id: "in", from: "n3", to: "b"},
          %{id: "lost", from: "loose", to: "b"}
        ]
      })

    graph
  end

  defp leg({_x, y}, {_to_x, y}), do: :across
  defp leg({x, _y}, {x, _to_y}), do: :down
  defp leg(_from, _to), do: :slanted

  defp telemetry(event) do
    test = self()
    id = make_ref()

    :telemetry.attach(
      id,
      event,
      fn _event, measured, meta, _cfg -> send(test, {id, measured, meta}) end,
      nil
    )

    on_exit(fn -> :telemetry.detach(id) end)
    id
  end

  describe "build/2" do
    test "has the boxes and lines Layout and Route give, and keeps an edge with no box apart" do
      graph = graph()
      scene = Scene.build(graph)

      for item <- graph.containers ++ Enum.reject(graph.nodes, &(&1.id == "loose")),
          do: assert(scene.boxes[item.id] == Layout.box(graph, item))

      placed = Enum.reject(graph.edges, &(&1.id == "lost"))
      assert scene.routes == Route.routes(%{boxes: scene.boxes, edges: placed})

      assert scene.unplaced == ["lost"]
      assert scene.bounds == Layout.bounds(graph)
      assert Enum.map(scene.drawn, & &1.id) == ~w(a inner b)
      assert scene.inner["a"] == Layout.inner_height(graph, "a")
    end

    test "draws every line through the points it gives, each leg straight" do
      for {_id, %{points: points, d: d}} <- Scene.build(graph()).routes do
        assert d == Route.d(points, 6)

        points
        |> Enum.chunk_every(2, 1, :discard)
        |> Enum.each(fn [from, to] -> assert leg(from, to) in [:across, :down] end)
      end
    end

    test "an edge it cannot draw is a warning pinned to that edge" do
      graph = graph()

      assert [%{edge: "lost", level: :warning, message: message}] =
               graph |> Scene.build() |> Scene.problems(graph)

      assert message =~ ~r/\w/
    end

    test "lets a kind's own router draw the lines" do
      scene = Scene.build(graph(), router: Straight)
      assert scene.routes["ab"].shape == :straight
    end

    test "says how long it took and how many edges it had" do
      id = telemetry([:mishka_cms, :builder, :graph, :scene, :stop])
      Scene.build(graph())

      assert_receive {^id, %{duration: _, edges: 4, unplaced: 1}, _meta}
    end
  end

  describe "around/4" do
    test "routes the lines of a dragged card, its nodes and the cards inside it, at the trial place" do
      graph = graph()
      scene = Scene.build(graph)

      routes = Scene.around(scene, graph, %{"a" => {8, 300}})

      moved = %{
        graph
        | containers: Enum.map(graph.containers, &if(&1.id == "a", do: %{&1 | y: 300}, else: &1))
      }

      there = Scene.build(moved)

      assert Map.keys(routes) |> Enum.sort() == ~w(ab in n1n2)
      for {id, route} <- routes, do: assert(route == there.routes[id])
      assert Graph.get(graph, "a").y == 8
    end

    test "a dragged card's lines leave their other ends on the slots they have at rest" do
      {:ok, graph} =
        Graph.builder(%{
          containers: [
            %{id: "a", x: 8, y: 8},
            %{id: "b", x: 500, y: 8},
            %{id: "c", x: 500, y: 400}
          ],
          edges: [%{id: "ab", from: "a", to: "b"}, %{id: "ac", from: "a", to: "c"}]
        })

      scene = Scene.build(graph)
      routes = Scene.around(scene, graph, %{"c" => {520, 420}})

      moved = %{
        graph
        | containers:
            Enum.map(graph.containers, &if(&1.id == "c", do: %{&1 | x: 520, y: 420}, else: &1))
      }

      assert Map.keys(routes) == ["ac"]
      assert hd(routes["ac"].points) == hd(Scene.build(moved).routes["ac"].points)
    end

    test "keeps a trial place inside the stage and says what it routed" do
      id = telemetry([:mishka_cms, :builder, :graph, :drag])
      graph = graph()

      scene = Scene.build(graph)
      routes = Scene.around(scene, graph, %{"b" => {-50, -50}})
      at_edge = %{scene.boxes["b"] | x: 8, y: 8}

      carried = Enum.filter(graph.edges, &(&1.id in ~w(ab n1n2 in)))
      there = Route.routes(%{boxes: %{scene.boxes | "b" => at_edge}, edges: carried})

      assert routes["ab"] == there["ab"]
      assert_receive {^id, %{edges: 3}, %{ids: ["b"]}}
    end
  end
end
