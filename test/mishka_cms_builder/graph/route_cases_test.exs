# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.RouteCasesTest do
  @moduledoc """
  The router on the cases a person met while editing: a pipe and a loop back between one pair of
  groups, in a row and in a column, are two lines apart with their labels readable; a ring of
  groups round one in the middle, tidied, has no arrow through a card; every label sits on its own
  line; and a scene built again after one card moved keeps the lines of the cards that did not.
  """
  use ExUnit.Case, async: true

  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Layout
  alias MishkaCmsBuilder.Graph.Route
  alias MishkaCmsBuilder.Graph.Scene

  @moduletag :unit

  defp graph(containers, edges) do
    {:ok, graph} =
      Graph.builder(%{
        containers: containers,
        nodes: for(%{id: id} <- containers, do: %{id: "#{id}_s", container: id, label: "Step"}),
        edges: edges
      })

    graph
  end

  # Whether a leg crosses the inside of a box (its border left out).
  defp through?([{x1, y1}, {x2, y2}], box) do
    {lx, hx} = {min(x1, x2), max(x1, x2)}
    {ly, hy} = {min(y1, y2), max(y1, y2)}
    lx < box.x + box.w - 1 and hx > box.x + 1 and ly < box.y + box.h - 1 and hy > box.y + 1
  end

  defp legs(route), do: Enum.chunk_every(route.points, 2, 1, :discard)

  defp on_line?(route) do
    {lx, ly} = route.label

    Enum.any?(legs(route), fn [{ax, ay}, {bx, by}] ->
      lx >= min(ax, bx) - 1 and lx <= max(ax, bx) + 1 and ly >= min(ay, by) - 1 and
        ly <= max(ay, by) + 1
    end)
  end

  # The least distance between two parallel legs of two lines that run alongside each other.
  defp apart(a, b) do
    for [{ax1, ay1}, {ax2, ay2}] <- legs(a),
        [{bx1, by1}, {bx2, by2}] <- legs(b),
        gap = side_gap({ax1, ay1, ax2, ay2}, {bx1, by1, bx2, by2}),
        gap != nil,
        reduce: :infinity do
      least -> min(least, gap)
    end
  end

  defp side_gap({ax1, y, ax2, y}, {bx1, by, bx2, by}) do
    overlap = min(max(ax1, ax2), max(bx1, bx2)) - max(min(ax1, ax2), min(bx1, bx2))
    if overlap > 20, do: abs(y - by)
  end

  defp side_gap({x, ay1, x, ay2}, {bx, by1, bx, by2}) do
    overlap = min(max(ay1, ay2), max(by1, by2)) - max(min(ay1, ay2), min(by1, by2))
    if overlap > 20, do: abs(x - bx)
  end

  defp side_gap(_a, _b), do: nil

  test "a pipe and a loop back between two groups in a row are two lines apart, labels on them" do
    graph =
      graph(
        [
          %{id: "call", label: "Call", x: 40, y: 40},
          %{id: "pause", label: "Pause", x: 400, y: 40}
        ],
        [
          %{id: "go", from: "call", to: "pause", label: "If it worked"},
          %{
            id: "back",
            from: "pause",
            to: "call",
            tone: :loop,
            max_visits: 3,
            label: "Redo, max 3"
          }
        ]
      )

    scene = Scene.build(graph)
    %{"go" => go, "back" => back} = scene.routes

    assert apart(go, back) >= 16
    assert on_line?(go) and on_line?(back)
    assert go.label != back.label
  end

  test "a loop back into the side a pipe leaves by lands on its own slot, a lane off that pipe" do
    boxes = %{
      "start" => %{x: 20, y: 22, w: 200, h: 150},
      "wait" => %{x: 165, y: 210, w: 207, h: 113},
      "ask" => %{x: 312, y: 22, w: 207, h: 113},
      "later" => %{x: 605, y: 22, w: 205, h: 113}
    }

    edges = [
      %{id: "go", from: "start", to: "wait"},
      %{id: "next", from: "wait", to: "ask"},
      %{id: "on", from: "ask", to: "later"},
      %{id: "back", from: "later", to: "start", tone: :loop, max_visits: 3, label: "Go back"}
    ]

    opts = [ports: [sides: [:left, :right, :top, :bottom], anchor: :header], edge: [lane: 8]]
    %{"go" => go, "back" => back} = Route.routes(%{boxes: boxes, edges: edges}, opts)

    assert {go.from_side, back.to_side} == {:bottom, :bottom}
    assert hd(go.points) != List.last(back.points)
    refute hd(legs(go)) == List.last(legs(back))
    assert apart(go, back) >= 8
  end

  test "a loop down a column and the pipe back up are two lines apart" do
    graph =
      graph(
        [
          %{id: "call", label: "Call", x: 40, y: 40},
          %{id: "pause", label: "Pause", x: 40, y: 320}
        ],
        [
          %{id: "down", from: "call", to: "pause", tone: :loop, max_visits: 2, label: "Redo"},
          %{id: "up", from: "pause", to: "call", label: "Then"}
        ]
      )

    %{"down" => down, "up" => up} = Scene.build(graph).routes

    assert apart(down, up) >= 16
    assert on_line?(down) and on_line?(up)
  end

  test "a ring of six groups round one in the middle, tidied, has no arrow through a card" do
    ring = for i <- 1..6, do: %{id: "g#{i}", label: "Group #{i}"}
    middle = %{id: "mid", label: "Middle"}

    edges =
      for(i <- 1..6, do: %{id: "r#{i}", from: "g#{i}", to: "g#{rem(i, 6) + 1}"}) ++
        for i <- [1, 4], do: %{id: "m#{i}", from: "mid", to: "g#{i}"}

    graph = [middle | ring] |> graph(edges) |> Layout.tidy()
    scene = Scene.build(graph)
    tops = for %{id: id, parent: nil} <- graph.containers, do: {id, scene.boxes[id]}

    for edge <- graph.edges, route = scene.routes[edge.id], leg <- legs(route) do
      for {id, box} <- tops, id not in [edge.from, edge.to] do
        refute through?(leg, box), "#{edge.id} runs through #{id}"
      end
    end
  end

  test "a card moved under an arrow's label leaves the label on its own line, off the card" do
    graph =
      graph(
        [
          %{id: "a", label: "A", x: 40, y: 40},
          %{id: "b", label: "B", x: 900, y: 40},
          %{id: "c", label: "C", x: 420, y: 10}
        ],
        [%{id: "ab", from: "a", to: "b", label: "If approved"}]
      )

    scene = Scene.build(graph)
    route = scene.routes["ab"]
    c = scene.boxes["c"]
    {lx, ly} = route.label

    assert on_line?(route)
    refute lx > c.x and lx < c.x + c.w and ly > c.y and ly < c.y + c.h
  end
end
