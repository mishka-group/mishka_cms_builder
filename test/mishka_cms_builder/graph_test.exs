# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.GraphTest do
  @moduledoc """
  The graph document: it refuses a graph that does not hold together, every op keeps it whole,
  and the patch of every op takes the graph back to where it was.
  """
  use ExUnit.Case, async: true

  alias MishkaCmsBuilder.Document
  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Op
  alias MishkaCmsBuilder.Graph.Patch

  @moduletag :unit

  defp graph do
    {:ok, graph} =
      Graph.builder(%{
        containers: [
          %{id: "start", label: "Start", x: 8, y: 8},
          %{id: "work", label: "Work", x: 300, y: 8, data: %{"mode" => "in_order"}}
        ],
        nodes: [
          %{id: "trigger", container: "start", type: "trigger", label: "When"},
          %{id: "fetch", container: "work", type: "http", label: "Fetch", data: %{"url" => "x"}},
          %{id: "save", container: "work", type: "db", label: "Save"}
        ],
        edges: [%{id: "pipe", from: "start", to: "work", tone: "ok", label: "then"}],
        meta: %{"name" => "Demo"}
      })

    graph
  end

  defp run(graph, params) do
    {:ok, op} = Op.build(params)

    case Op.apply_to(op, graph) do
      {:ok, next} -> next
      {:ok, next, _focus} -> next
    end
  end

  describe "builder/1" do
    test "keeps the kind's ids, order and data, and dump/1 gives the same graph back" do
      graph = graph()

      assert Enum.map(graph.nodes, & &1.id) == ~w(trigger fetch save)
      assert Graph.get(graph, "fetch").data == %{"url" => "x"}
      assert Graph.get(graph, "pipe").tone == :ok
      assert Graph.builder(Graph.dump(graph)) == {:ok, graph}
    end

    test "refuses a node in a container that is not there" do
      assert {:error, [%{field: :nodes}]} =
               Graph.builder(%{nodes: [%{id: "lost", container: "nowhere"}]})
    end

    test "refuses an edge to nothing" do
      assert {:error, [%{field: :edges}]} =
               Graph.builder(%{
                 containers: [%{id: "a"}],
                 edges: [%{id: "e", from: "a", to: "nothing"}]
               })
    end

    test "refuses two items with one id" do
      assert {:error, [%{field: :id}]} =
               Graph.builder(%{containers: [%{id: "a"}], nodes: [%{id: "a"}]})
    end

    test "reads a graph by container and by edge" do
      graph = graph()

      assert Enum.map(Graph.nodes_of(graph, "work"), & &1.id) == ~w(fetch save)
      assert [%{id: "pipe"}] = Graph.edges_from(graph, "start")
      assert Enum.map(Graph.walk(graph), & &1.id) == ~w(start trigger work fetch save)
    end
  end

  describe "Op.build/1" do
    test "refuses an unknown kind and a kind without what it needs" do
      assert {:error, [%{field: :kind}]} = Op.build(%{"kind" => "explode"})
      assert {:error, [%{field: :x}]} = Op.build(%{"kind" => "place", "id" => "a", "y" => "4"})
      assert {:error, _missing} = Op.build(%{"kind" => "set_data", "id" => "a"})
    end

    test "reads numbers and a dotted path off the wire" do
      assert {:ok, %Op{kind: :place, x: 40, y: 12}} =
               Op.build(%{"kind" => "place", "id" => "a", "x" => "40", "y" => "12"})

      assert {:ok, %Op{path: ["settings", "url"]}} =
               Op.build(%{"kind" => "set_data", "id" => "a", "path" => "settings.url"})
    end
  end

  @ops [
    %{"kind" => "add_container", "item" => %{"label" => "Later"}},
    %{"kind" => "add_node", "container" => "work", "index" => "1", "item" => %{"id" => "mid"}},
    %{"kind" => "move_node", "id" => "save", "container" => "start", "index" => 0},
    %{"kind" => "place", "id" => "work", "x" => 420, "y" => 96},
    %{"kind" => "rename", "id" => "pipe", "label" => "after"},
    %{"kind" => "set_data", "id" => "fetch", "path" => "settings.url", "value" => "https://a"},
    %{"kind" => "set_data", "id" => "fetch", "path" => ["url"], "value" => nil},
    %{"kind" => "remove_node", "id" => "fetch"},
    %{"kind" => "remove_container", "id" => "start"},
    %{"kind" => "add_edge", "item" => %{"from" => "work", "to" => "work", "tone" => "loop"}},
    %{"kind" => "set_edge", "id" => "pipe", "item" => %{"to" => "start", "max_visits" => 3}},
    %{"kind" => "remove_edge", "id" => "pipe"},
    %{"kind" => "replace", "graph" => %{"containers" => [%{"id" => "only"}]}}
  ]

  describe "every op" do
    for {params, at} <- Enum.with_index(@ops) do
      test "#{at}: #{params["kind"]} keeps the graph whole and its patch takes it back" do
        before = graph()
        after_op = run(before, unquote(Macro.escape(params)))

        refute after_op == before
        assert Graph.builder(Graph.dump(after_op)) == {:ok, after_op}

        patch = Document.Graph.patch(before, after_op)
        assert Document.Graph.apply_patch(after_op, patch) == before
        assert Document.Graph.bytes(patch) > 0
      end
    end
  end

  describe "what each op does" do
    test "a node lands at its index among its container's nodes" do
      graph = run(graph(), %{kind: :add_node, container: "work", index: 1, item: %{id: "mid"}})
      assert Enum.map(Graph.nodes_of(graph, "work"), & &1.id) == ~w(fetch mid save)
    end

    test "removing a container takes its nodes and every edge that joins it" do
      graph = run(graph(), %{kind: :remove_container, id: "work"})

      assert Graph.get(graph, "fetch") == nil
      assert graph.edges == []
    end

    test "set_data writes inside data and nil takes the key out" do
      graph = run(graph(), %{kind: :set_data, id: "fetch", path: ["settings", "url"], value: "u"})
      assert Graph.get(graph, "fetch").data == %{"url" => "x", "settings" => %{"url" => "u"}}

      graph = run(graph, %{kind: :set_data, id: "fetch", path: ["url"], value: nil})
      assert Graph.get(graph, "fetch").data == %{"settings" => %{"url" => "u"}}
    end

    test "a change that would break the graph is refused with a sentence" do
      graph = graph()

      for params <- [
            %{kind: :add_node, container: "nowhere", item: %{id: "x"}},
            %{kind: :add_node, container: "work", item: %{id: "fetch"}},
            %{kind: :add_edge, item: %{from: "work", to: "nothing"}},
            %{kind: :move_node, id: "ghost", container: "work"},
            %{kind: :rename, id: "ghost", label: "x"},
            %{kind: :replace, graph: %{nodes: [%{id: "n", container: "c"}]}}
          ] do
        {:ok, op} = Op.build(params)
        assert {:error, message} = Op.apply_to(op, graph)
        assert message =~ ~r/\w+/
      end
    end

    test "an added container gets an id and is the one selected next" do
      {:ok, op} = Op.build(%{kind: :add_container, item: %{label: "New"}})
      assert {:ok, graph, id} = Op.apply_to(op, graph())
      assert %{label: "New"} = Graph.get(graph, id)
    end
  end

  test "a patch carries what changed, not the whole graph" do
    before = graph()
    after_op = run(before, %{kind: :rename, id: "fetch", label: "Get"})

    assert %Patch{restore: restore, drop: []} = Patch.build(before, after_op)
    assert Map.keys(restore) == ["fetch"]
    assert Patch.bytes(Patch.build(before, after_op)) < :erlang.external_size(before)
  end

  test "the document names what it holds" do
    graph = graph()

    assert Document.Graph.label(graph, "fetch") == "Fetch"
    assert Document.Graph.has?(graph, "pipe")
    refute Document.Graph.has?(graph, "ghost")
    assert Document.Graph.label(graph, "ghost") == nil
    assert %Patch{drop: [], restore: restore} = Patch.build(graph, graph)
    assert restore == %{}
  end
end
