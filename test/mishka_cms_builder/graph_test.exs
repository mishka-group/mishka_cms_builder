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

    test "keeps an edge tone a plugin names as its string or a hex colour, and refuses any other" do
      {:ok, graph} =
        Graph.builder(%{
          containers: [%{id: "a", label: "A"}, %{id: "b", label: "B"}],
          edges: [%{id: "late", from: "a", to: "b", tone: "on_timeout"}]
        })

      assert Graph.get(graph, "late").tone == "on_timeout"
      assert Graph.builder(Graph.dump(graph)) == {:ok, graph}

      moved = run(graph, %{"kind" => "set_edge", "id" => "late", "item" => %{"tone" => "loop"}})
      assert Graph.get(moved, "late").tone == :loop

      coloured =
        run(graph, %{"kind" => "set_edge", "id" => "late", "item" => %{"tone" => "#E5A50A"}})

      assert Graph.get(coloured, "late").tone == "#e5a50a"
      assert Graph.builder(Graph.dump(coloured)) == {:ok, coloured}
      assert Graph.Edge.hex?("#e5a50a")
      refute Graph.Edge.hex?("on_timeout")

      for wrong <- ["Not a name", "", :violet, 3, "#fff", "#e5a50g", "#e5a50a;x", "#e5a50a\"x"] do
        assert {:error, _errors} =
                 Graph.builder(%{
                   containers: [%{id: "a", label: "A"}, %{id: "b", label: "B"}],
                   edges: [%{id: "late", from: "a", to: "b", tone: wrong}]
                 })
      end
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

    test "keeps a set_data value as given, its keys never turned into atoms" do
      for value <- [
            %{"label" => "Retry", "max_attempts" => 2, "inner" => %{"id" => "x"}},
            [%{"key" => "email", "label" => "Email", "type" => "string"}],
            %{label: "atom keys stay atoms"},
            "text",
            7,
            false
          ] do
        params = %{"kind" => "set_data", "id" => "a", "path" => ["retry"], "value" => value}
        assert {:ok, %Op{value: ^value}} = Op.build(params)
      end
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

    test "set_data puts a whole map in data with the string keys it was given" do
      value = %{"max_attempts" => 2, "label" => "Retry"}
      graph = run(graph(), %{kind: :set_data, id: "fetch", path: ["retry"], value: value})
      assert Graph.get(graph, "fetch").data["retry"] == value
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

  describe "move_edge" do
    # Three lines leave "start", one leaves "work" between them in the list.
    defp fan do
      {:ok, graph} =
        Graph.builder(%{
          containers: [
            %{id: "start", x: 8, y: 8},
            %{id: "work", x: 300, y: 8},
            %{id: "done", x: 600, y: 8},
            %{id: "ask", x: 600, y: 200}
          ],
          edges: [
            %{id: "a", from: "start", to: "work"},
            %{id: "w", from: "work", to: "done"},
            %{id: "b", from: "start", to: "done"},
            %{id: "c", from: "start", to: "ask"}
          ]
        })

      graph
    end

    defp ids(graph), do: Enum.map(graph.edges, & &1.id)

    test "moves a line among the lines that leave its group only, the others stay put" do
      assert fan() |> run(%{kind: :move_edge, id: "c", index: 0}) |> ids() == ~w(c w a b)
      assert fan() |> run(%{kind: :move_edge, id: "a", index: 2}) |> ids() == ~w(b w c a)
      assert fan() |> run(%{kind: :move_edge, id: "a", index: 1}) |> ids() == ~w(b w a c)
      assert fan() |> run(%{kind: :move_edge, id: "w", index: 0}) |> ids() == ~w(a w b c)
    end

    test "its patch takes the order back, and its History line names the line" do
      before = fan()
      moved = run(before, %{kind: :move_edge, id: "c", index: 0})

      assert Graph.builder(Graph.dump(moved)) == {:ok, moved}
      patch = Document.Graph.patch(before, moved)
      assert Document.Graph.apply_patch(moved, patch) == before

      {:ok, op} = Op.build(%{kind: :move_edge, id: "c", index: 0})
      assert Op.label(op) == "Moved a connection in its order"
    end

    test "an index past the last line of its group, a line not there or no index is refused" do
      {:ok, past} = Op.build(%{kind: :move_edge, id: "a", index: 3})
      assert {:error, sentence} = Op.apply_to(past, fan())
      assert sentence =~ ~r/no such place/

      {:ok, ghost} = Op.build(%{kind: :move_edge, id: "ghost", index: 0})
      assert {:error, _sentence} = Op.apply_to(ghost, fan())

      assert {:error, _errors} = Op.build(%{kind: :move_edge, id: "a"})
      assert {:error, _errors} = Op.build(%{kind: :move_edge, id: "a", index: -1})
    end
  end

  describe "what a container holds, in the order the canvas draws it" do
    # g2 holds wait, fan, then g3 (empty) and g4 (holding g5, which holds pick): the shape of a
    # workflow with groups three deep.
    defp nested do
      {:ok, graph} =
        Graph.builder(%{
          containers: [
            %{id: "g2", x: 8, y: 8},
            %{id: "g3", parent: "g2"},
            %{id: "g4", parent: "g2"},
            %{id: "g5", parent: "g4"}
          ],
          nodes: [
            %{id: "wait", container: "g2"},
            %{id: "fan", container: "g2"},
            %{id: "pick", container: "g5"}
          ]
        })

      graph
    end

    defp held(graph, id), do: Enum.map(Graph.members(graph, id), & &1.id)

    test "an inner container sits after the nodes its place counts, after all of them without one" do
      graph = nested()
      assert held(graph, "g2") == ~w(wait fan g3 g4)

      placed = %{graph | containers: Enum.map(graph.containers, &place(&1, %{"g4" => 1}))}
      assert held(placed, "g2") == ~w(wait g4 fan g3)

      first = %{graph | containers: Enum.map(graph.containers, &place(&1, %{"g3" => 0}))}
      assert held(first, "g2") == ~w(g3 wait fan g4)
    end

    test "a node let go at the bottom of a container lands after its inner containers" do
      graph = run(nested(), %{kind: :add_node, container: "g2", index: 4, item: %{id: "log"}})

      assert held(graph, "g2") == ~w(wait fan g3 g4 log)
      assert Enum.map(Graph.nodes_of(graph, "g2"), & &1.id) == ~w(wait fan log)
      assert Graph.get(graph, "g3").place == 2
      assert Graph.get(graph, "g4").place == 2
    end

    test "every slot of a container puts the node exactly there" do
      for {index, order} <- [
            {0, ~w(log wait fan g3 g4)},
            {1, ~w(wait log fan g3 g4)},
            {2, ~w(wait fan log g3 g4)},
            {3, ~w(wait fan g3 log g4)},
            {4, ~w(wait fan g3 g4 log)},
            {nil, ~w(wait fan log g3 g4)}
          ] do
        graph =
          run(nested(), %{kind: :add_node, container: "g2", index: index, item: %{id: "log"}})

        assert held(graph, "g2") == order, "index #{inspect(index)}"
        assert Graph.builder(Graph.dump(graph)) == {:ok, graph}
      end
    end

    test "the slots of a container two and three deep put the node exactly there" do
      graph = run(nested(), %{kind: :add_node, container: "g4", index: 1, item: %{id: "after"}})
      assert held(graph, "g4") == ~w(g5 after)

      graph = run(graph, %{kind: :add_node, container: "g4", index: 0, item: %{id: "before"}})
      assert held(graph, "g4") == ~w(before g5 after)

      graph = run(graph, %{kind: :add_node, container: "g5", index: 1, item: %{id: "deep"}})
      assert held(graph, "g5") == ~w(pick deep)
      assert held(graph, "g2") == ~w(wait fan g3 g4)
    end

    test "moving a node keeps the inner containers where they were drawn, in both containers" do
      graph = run(nested(), %{kind: :move_node, id: "wait", container: "g2", index: 2})
      assert held(graph, "g2") == ~w(fan g3 wait g4)

      graph = run(graph, %{kind: :move_node, id: "fan", container: "g4", index: 1})
      assert held(graph, "g2") == ~w(g3 wait g4)
      assert held(graph, "g4") == ~w(g5 fan)

      graph = run(graph, %{kind: :move_node, id: "fan", container: "g4", index: 0})
      assert held(graph, "g4") == ~w(fan g5)
    end

    test "removing a node keeps the inner containers where they were drawn" do
      graph = run(nested(), %{kind: :add_node, container: "g2", index: 4, item: %{id: "log"}})
      graph = run(graph, %{kind: :remove_node, id: "wait"})

      assert held(graph, "g2") == ~w(fan g3 g4 log)
    end

    test "nest puts a container at its slot, or last without one, and out takes its place away" do
      {:ok, graph} =
        Graph.builder(%{
          containers: [%{id: "g2", x: 8, y: 8}, %{id: "g3", parent: "g2"}, %{id: "g6", x: 900}],
          nodes: [%{id: "wait", container: "g2"}, %{id: "fan", container: "g2"}]
        })

      at_one = run(graph, %{kind: :nest, id: "g6", container: "g2", index: 1})
      assert held(at_one, "g2") == ~w(wait g6 fan g3)

      last = run(graph, %{kind: :nest, id: "g6", container: "g2"})
      assert held(last, "g2") == ~w(wait fan g3 g6)

      out = run(at_one, %{kind: :nest, id: "g6", container: ""})
      assert %{parent: nil, place: nil} = Graph.get(out, "g6")
      assert held(out, "g2") == ~w(wait fan g3)
    end

    test "walk lists every container then what it holds, depth first, in the drawn order" do
      graph = run(nested(), %{kind: :add_node, container: "g2", index: 3, item: %{id: "log"}})
      assert Enum.map(Graph.walk(graph), & &1.id) == ~w(g2 wait fan g3 log g4 g5 pick)
    end

    defp place(%{id: id} = container, places) when is_map_key(places, id),
      do: %{container | place: places[id]}

    defp place(container, _places), do: container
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
