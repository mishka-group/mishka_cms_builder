# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.ClipboardTest do
  @moduledoc """
  The graph's clipboard: a copy takes the parts named, what they hold and the edges among them;
  a paste adds them again with new ids where theirs are taken, and as they were after a cut.
  """
  use ExUnit.Case, async: true

  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Clipboard
  alias MishkaCmsBuilder.Graph.Op
  alias MishkaCmsBuilder.Graph.Splice

  @moduletag :unit

  defp graph do
    {:ok, graph} =
      Graph.builder(%{
        containers: [
          %{id: "a", label: "A", x: 8, y: 8},
          %{id: "b", label: "B", x: 400, y: 8},
          %{id: "c", label: "C", x: 800, y: 8}
        ],
        nodes: [
          %{id: "a1", container: "a", label: "One", data: %{"k" => 1}},
          %{id: "a2", container: "a", label: "Two"},
          %{id: "b1", container: "b", label: "Three"}
        ],
        edges: [
          %{id: "ab", from: "a", to: "b", label: "then", tone: :ok},
          %{id: "bc", from: "b", to: "c"}
        ]
      })

    graph
  end

  # The ops made, one by one, as the session makes them.
  defp made(graph, {:ops, ops, _label}) do
    Enum.reduce(ops, graph, fn params, acc ->
      {:ok, op} = Op.build(params)

      case Op.apply_to(op, acc) do
        {:ok, next} -> next
        {:ok, next, _focus} -> next
      end
    end)
  end

  test "a copy of two groups keeps their steps and the edge between them, not the edges out" do
    clip = Clipboard.copy(graph(), ["a", "b"])

    assert Enum.map(clip.containers, & &1.id) == ["a", "b"]
    assert Enum.map(clip.nodes, & &1.id) == ["a1", "a2", "b1"]
    assert Enum.map(clip.edges, & &1.id) == ["ab"]
  end

  test "a paste adds new ids, the same data, and the inner edge between the new groups" do
    graph = graph()
    clip = graph |> Clipboard.copy(["a", "b"]) |> Jason.encode!() |> Jason.decode!()

    pasted = made(graph, Clipboard.paste(graph, clip, at: {100, 500}))

    new = pasted.containers -- graph.containers
    assert length(new) == 2
    assert Enum.all?(new, &(&1.id not in ["a", "b"] and String.ends_with?(&1.label, "copy")))
    assert Enum.any?(new, &({&1.x, &1.y} == {100, 500}))

    [one] = Enum.filter(pasted.nodes -- graph.nodes, &(&1.data == %{"k" => 1}))
    assert one.label == "One copy" and one.id != "a1"

    ids = MapSet.new(new, & &1.id)
    assert [%{label: "then", tone: :ok} = edge] = pasted.edges -- graph.edges
    assert MapSet.member?(ids, edge.from) and MapSet.member?(ids, edge.to)
  end

  test "a pasted group keeps a group inside it at its place among its steps" do
    {:ok, op} = Op.build(%{kind: :nest, id: "b", container: "a", index: 1})
    {:ok, graph} = Op.apply_to(op, graph())
    assert graph |> Graph.members("a") |> Enum.map(& &1.id) == ~w(a1 b a2)

    clip = graph |> Clipboard.copy(["a"]) |> Jason.encode!() |> Jason.decode!()
    pasted = made(graph, Clipboard.paste(graph, clip, at: {100, 500}))
    [copy] = Enum.filter(pasted.containers -- graph.containers, &is_nil(&1.parent))

    assert pasted |> Graph.members(copy.id) |> Enum.map(& &1.label) ==
             ["One copy", "B copy", "Two copy"]
  end

  test "a duplicate lands 24 px off its source" do
    graph = graph()
    pasted = made(graph, Clipboard.paste(graph, Clipboard.copy(graph, ["c"]), shift: 24))

    assert [%{x: 824, y: 32, label: "C copy"}] = pasted.containers -- graph.containers
  end

  test "the undo step names what was pasted or duplicated, in the kind's words" do
    graph = graph()
    words = %{Op.words(nil) | container: "group", containers: "groups", node: "step"}

    assert {:ops, _ops, "Duplicated a group"} =
             Clipboard.paste(graph, Clipboard.copy(graph, ["c"]),
               shift: 24,
               words: words,
               verb: :duplicated
             )

    assert {:ops, _ops, "Pasted 2 groups"} =
             Clipboard.paste(graph, Clipboard.copy(graph, ["b", "c"]), shift: 24, words: words)

    assert {:ops, _ops, "Pasted a node"} =
             Clipboard.paste(graph, Clipboard.copy(graph, ["b1"]), into: "a")
  end

  test "after a cut, a paste brings the parts back as they were, into the group named" do
    graph = graph()
    clip = Clipboard.copy(graph, ["b1"])
    {:ok, cut} = Op.apply_to(%Op{kind: :remove_node, id: "b1"}, graph)

    pasted = made(cut, Clipboard.paste(cut, clip, into: "c"))

    assert [%{id: "b1", label: "Three", container: "c"}] = Graph.nodes_of(pasted, "c")
  end

  test "two copies a kind hands the same id get ids of their own" do
    graph = graph()
    same = fn node -> node |> Map.put("id", "step") |> Map.delete("label") end

    pasted = made(graph, Clipboard.paste(graph, Clipboard.copy(graph, ["a"]), fresh: same))

    assert pasted.nodes |> Enum.map(& &1.id) |> Enum.filter(&String.starts_with?(&1, "step")) ==
             ["step", "step_2"]
  end

  test "a copy the kind refuses refuses the paste with the kind's sentence" do
    graph = graph()
    once = fn _node -> {:error, "A workflow has one trigger."} end

    assert {:error, "A workflow has one trigger."} =
             Clipboard.paste(graph, Clipboard.copy(graph, ["a1"]), into: "b", fresh: once)
  end

  describe "the builder's rule for a step put on an edge" do
    test "the edge keeps its id and label and leads into the new group, a plain edge goes on" do
      graph = graph()

      pasted =
        made(graph, Splice.ops(graph, %{"type" => "log", "label" => "Log"}, "ab", width: 262))

      ab = Enum.find(pasted.edges, &(&1.id == "ab"))
      assert ab.from == "a" and ab.label == "then" and ab.tone == :ok
      assert [%{label: "Log"}] = Graph.nodes_of(pasted, ab.to)
      assert Enum.any?(pasted.edges, &(&1.from == ab.to and &1.to == "b" and &1.tone == :plain))
    end

    test "a step already on the canvas leaves its group for the new one" do
      pasted = made(graph(), Splice.ops(graph(), "b1", "bc"))
      bc = Enum.find(pasted.edges, &(&1.id == "bc"))
      assert Graph.get(pasted, "b1").container == bc.to
    end

    test "an edge that left is refused with a sentence" do
      assert {:error, _sentence} = Splice.ops(graph(), "a1", "gone")
    end
  end
end
