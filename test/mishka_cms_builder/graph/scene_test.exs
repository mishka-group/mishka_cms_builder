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
      with %{^from => a, ^to => b} <- boxes do
        points = [{a.x, a.y}, {b.x, b.y}]

        %{
          points: points,
          d: Route.d(points),
          from_side: :top,
          to_side: :top,
          shape: :straight,
          label: {a.x, a.y}
        }
      else
        _unplaced -> nil
      end
    end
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

      for id <- ~w(ab n1n2 in) do
        %{from: from, to: to} = Graph.get(graph, id)
        assert scene.routes[id] == Route.path(scene.boxes[from], scene.boxes[to])
      end

      assert scene.unplaced == ["lost"]
      assert scene.bounds == Layout.bounds(graph)
      assert Enum.map(scene.drawn, & &1.id) == ~w(a inner b)
      assert scene.inner["a"] == Layout.inner_height(graph, "a")
    end

    test "draws every line through the points it gives, each leg straight" do
      for {_id, %{points: points, d: d}} <- Scene.build(graph()).routes do
        assert d == Route.d(points)

        points
        |> Enum.chunk_every(2, 1, :discard)
        |> Enum.each(fn [{x1, y1}, {x2, y2}] -> assert x1 == x2 or y1 == y2 end)
      end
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
end
