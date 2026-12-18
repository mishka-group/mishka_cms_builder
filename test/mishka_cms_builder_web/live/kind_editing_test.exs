# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindEditingTest do
  @moduledoc """
  Editing an editor kind's graph in the builder page, on `MishkaCmsBuilder.Dev.GraphDemo`: the
  library (pick and drop, and a drop from `PbGraph`), a container moved and a node moved by the
  hook's one push, the toolbar's group, tidy and fit, the zoom row and minimap, Delete with the
  kind's own refusal, undo and redo, and the outline and code views.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Dev.GraphDemo
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Graph

  @path "/admin/dashboard/runtime/builder/builder.graph_demo/demo"

  setup do
    plugin = GraphDemo.Kinds

    {:ok, _} =
      Event.write(%{
        name: plugin,
        event: "builder:kinds",
        extension: :mishka_installer,
        status: :started
      })

    :ok = EventHandler.do_compile("builder:kinds", :start, false)
    on_exit(fn -> Event.unregister(:name, plugin, false) end)

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    :ok
  end

  defp count(view, selector),
    do: view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query(selector) |> Enum.count()

  defp held(id), do: Enum.map(Graph.members(graph(), id), & &1.id)

  defp graph do
    [token] =
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, %DocumentSession{}}, DocumentSession.fetch(token)),
          do: token

    {:ok, session} = DocumentSession.fetch(token)
    session.document
  end

  test "the library lists the kind's entries, and pick then press puts one in a group",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    assert count(view, "[data-testid=kind-entry]") == 5

    view |> element("#pb-kind-entry-steps-email") |> render_click()
    assert view |> has_element?("#pb-kind-library-picked")

    view |> element("#pb-graph-container-done") |> render_click()

    assert count(view, "[data-testid=graph-node]") == 7
    refute view |> has_element?("#pb-kind-library-picked")

    assert [%{type: "email"}] =
             graph() |> Graph.nodes_of("done") |> Enum.filter(&(&1.type == "email"))
  end

  test "a second press on a picked entry puts it back, and the note does not move the entries",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    html = view |> element("#pb-kind-entry-steps-email") |> render_click()
    assert view |> has_element?("#pb-kind-entry-steps-email[aria-pressed=true]")

    last =
      html
      |> LazyHTML.from_document()
      |> LazyHTML.query("#pb-kind-library-body > :last-child")
      |> LazyHTML.attribute("id")

    assert last == ["pb-kind-library-picked"]

    view |> element("#pb-kind-entry-steps-email") |> render_click()
    refute view |> has_element?("#pb-kind-library-picked")
    assert view |> has_element?("#pb-kind-entry-steps-email[aria-pressed=false]")
  end

  test "a picked entry is put down by Escape, and by a drop of any entry, so it adds only once",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view |> element("#pb-kind-entry-steps-email") |> render_click()
    view |> element("#pb-kind-library-picked") |> render_keydown(%{"key" => "Escape"})
    refute view |> has_element?("#pb-kind-library-picked")
    refute view |> has_element?("#pb-graph-container-done[phx-click=graph_place_picked]")

    view |> element("#pb-kind-entry-steps-email") |> render_click()

    view
    |> element("#pb-graph")
    |> render_hook("graph_drop", %{"entry" => "steps:log", "container" => "start"})

    refute view |> has_element?("#pb-kind-library-picked")
    refute view |> has_element?("#pb-graph-container-done[phx-click=graph_place_picked]")
    assert count(view, "[data-testid=graph-node]") == 7
  end

  test "an entry dropped on a group lands there, and the search narrows the library",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view
    |> element("#pb-graph")
    |> render_hook("graph_drop", %{"entry" => "steps:log", "container" => "start"})

    assert Enum.map(Graph.nodes_of(graph(), "start"), & &1.type) == ["trigger", "log"]

    view |> element("#pb-kind-library-search") |> render_change(%{"search" => "mail"})
    assert count(view, "[data-testid=kind-entry]") == 1
  end

  test "an entry dropped between two steps lands at that place", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view
    |> element("#pb-graph")
    |> render_hook("graph_drop", %{"entry" => "steps:log", "container" => "work", "index" => 1})

    assert [%{id: "fetch"}, %{type: "log"}, %{id: "save"}] = Graph.nodes_of(graph(), "work")
  end

  test "an entry let go on the bare stage makes a container there holding it, one undo step",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    groups = length(graph().containers)

    view
    |> element("#pb-graph")
    |> render_hook("graph_drop", %{"entry" => "steps:http", "x" => 900, "y" => 640})

    graph = graph()
    assert length(graph.containers) == groups + 1
    new = Enum.find(graph.containers, &(&1.x == 900 and &1.y == 640))
    assert [%{type: "http"}] = Graph.nodes_of(graph, new.id)
    assert view |> has_element?("#pb-graph-container-#{new.id}")

    render_hook(view, "shortcut", %{"key" => "undo"})
    assert length(graph().containers) == groups
  end

  test "a container let go by PbGraph is placed there, and Tidy up puts it back in its column",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    before = Graph.get(graph(), "done")

    view
    |> element("#pb-graph")
    |> render_hook("graph_place", %{"id" => "done", "x" => 700, "y" => 600})

    assert view |> has_element?("#pb-graph-container-done[data-x='700'][data-y='600']")

    view |> element("#pb-kind-tool-tidy") |> render_click()
    assert %{x: x, y: y} = Graph.get(graph(), "done")
    assert {x, y} == {before.x, before.y}
  end

  test "a node dropped on another group moves there", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view
    |> element("#pb-graph")
    |> render_hook("graph_move", %{"id" => "log", "container" => "done"})

    assert Enum.map(Graph.nodes_of(graph(), "done"), & &1.id) == ["end", "log"]
  end

  test "each new group gets a name of its own: New group, New group 2, New group 3", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    for _press <- 1..3, do: view |> element("#pb-kind-tool-add_group") |> render_click()

    names = for %{label: "New group" <> _rest = label} <- graph().containers, do: label
    assert Enum.sort(names) == ["New group", "New group 2", "New group 3"]
  end

  test "+ Group adds an empty group, selected, and the minimap draws one box more",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    assert count(view, "[data-testid=graph-minimap-box]") == 4

    view |> element("#pb-kind-tool-add_group") |> render_click()

    assert count(view, "[data-testid=graph-container]") == 5
    assert count(view, "[data-testid=graph-minimap-box]") == 5

    [{_id, added}] =
      Enum.filter(Enum.map(graph().containers, &{&1.id, &1}), fn {id, _c} ->
        id not in ~w(start work check done)
      end)

    assert_patch(view, @path <> "?container=#{added.id}&view=canvas")
  end

  test "+ Group with a group chosen lands right of it, on no other group", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    view |> element("#pb-graph-container-head-start") |> render_click()
    start = Graph.get(graph(), "start")

    view |> element("#pb-kind-tool-add_group") |> render_click()

    [added] = Enum.reject(graph().containers, &(&1.id in ~w(start work check done)))
    assert added.x > start.x + 262
  end

  test "+ Group asks the browser to scroll the new group into view, and Tidy up to fit",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view |> element("#pb-kind-tool-add_group") |> render_click()
    [added] = Enum.reject(graph().containers, &(&1.id in ~w(start work check done)))
    assert_push_event(view, "pb:graph-reveal", %{id: id})
    assert id == added.id

    view |> element("#pb-kind-tool-tidy") |> render_click()
    assert_push_event(view, "pb:graph-fit", fit)
    refute Map.has_key?(fit, :say), "the fit after a tidy up says nothing over its toast"
  end

  test "the zoom row steps inside the kind's range, and fit asks the browser", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view |> element("#pb-graph-zoom-in") |> render_click()
    assert view |> has_element?("#pb-graph-zoom-label", "110%")

    for _press <- 1..2, do: view |> element("#pb-graph-zoom-in") |> render_click()
    assert view |> has_element?("#pb-graph-zoom-label", "130%")
    assert view |> has_element?("#pb-graph-zoom-in[disabled]")

    view |> element("#pb-graph-fit") |> render_click()
    assert_push_event(view, "pb:graph-fit", %{say: true})

    view |> element("#pb-graph") |> render_hook("graph_zoom", %{"zoom" => 70})
    assert view |> has_element?("#pb-graph-stage[data-zoom='70']")

    for step <- ["2", "x", "1.5", ""],
        do: view |> element("#pb-graph") |> render_hook("graph_zoom", %{"step" => step})

    assert view |> has_element?("#pb-graph-stage[data-zoom='70']")
  end

  test "Delete removes what is selected, the kind refuses a full group, and undo and redo walk it",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view |> element("#pb-graph-node-log") |> render_click()
    render_hook(view, "shortcut", %{"key" => "delete"})
    refute view |> has_element?("#pb-graph-node-log")

    render_hook(view, "shortcut", %{"key" => "undo"})
    assert view |> has_element?("#pb-graph-node-log")

    render_hook(view, "shortcut", %{"key" => "redo"})
    refute view |> has_element?("#pb-graph-node-log")

    view |> element("#pb-graph-container-head-work") |> render_click()
    render_hook(view, "shortcut", %{"key" => "delete"})
    assert flashes(view) =~ "Move or remove its nodes first."
    assert view |> has_element?("#pb-graph-container-work")
  end

  test "an empty group with one arrow in and one out, deleted from its menu, leaves them joined",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    view |> element("#pb-graph-node-end") |> render_click()
    render_hook(view, "shortcut", %{"key" => "delete"})

    view
    |> element("#pb-graph")
    |> render_hook("graph_connect", %{"from" => "done", "to" => "start"})

    before = graph().edges

    render_hook(view, "ctx", %{"action" => "remove", "type" => "container", "id" => "done"})

    refute view |> has_element?("#pb-graph-container-done")

    assert %{from: "work", to: "start", label: "failed"} =
             Enum.find(graph().edges, &(&1.id == "p3"))

    assert length(graph().edges) == length(before) - 1

    render_hook(view, "shortcut", %{"key" => "undo"})
    assert view |> has_element?("#pb-graph-container-done")
    assert graph().edges == before
  end

  describe "an empty graph" do
    test "the canvas, the Outline and Layers show one empty card whose actions add",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      refute view |> has_element?("[data-testid=graph-empty]")

      view
      |> element("#pb-graph")
      |> render_hook("graph_remove", %{"ids" => ~w(start work check done)})

      assert graph().containers == []
      assert view |> has_element?("#pb-graph-empty", "Nothing here yet.")
      assert view |> has_element?("#pb-graph-empty [data-testid=graph-empty-library]")

      render_hook(view, "set_rail_tab", %{"tab" => "layers"})
      assert view |> has_element?("#pb-kind-tree-empty [data-testid=graph-empty-group]")

      view |> element("#pb-graph-empty [data-testid=graph-empty-library]") |> render_click()
      assert view |> has_element?("#pb-left [data-testid=kind-entry]")

      view |> element("#pb-graph-empty [data-testid=graph-empty-group]") |> render_click()
      assert [%{label: "New group"}] = graph().containers
      refute view |> has_element?("[data-testid=graph-empty]")

      render_hook(view, "shortcut", %{"key" => "undo"})
      {:ok, outline, _html} = live(conn, @path <> "?view=outline")
      assert outline |> has_element?("#pb-outline-empty [data-testid=graph-empty-group]")
    end

    test "a library entry pressed with no group to press puts itself in a new group at once",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      view
      |> element("#pb-graph")
      |> render_hook("graph_remove", %{"ids" => ~w(start work check done)})

      view |> element("#pb-kind-entry-steps-email") |> render_click()

      refute view |> has_element?("#pb-kind-library-picked")
      assert [%{id: group}] = graph().containers
      assert [%{type: "email"}] = Graph.nodes_of(graph(), group)
      assert view |> has_element?("#pb-graph-container-#{group}")
    end
  end

  describe "groups made and undone from the keyboard and the menu" do
    test "⌘G puts steps side by side in a new group at the first one's place; ⇧⌘G gives them back",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      canvas = element(view, "#pb-graph")

      render_hook(canvas, "graph_group", %{"ids" => ["save", "fetch"]})

      assert [%{id: group, parent: "work", label: "New group"}] =
               Enum.reject(graph().containers, &(&1.id in ~w(start work check done)))

      assert held("work") == [group]
      assert held(group) == ~w(fetch save)
      assert view |> has_element?("#pb-graph-container-#{group}[data-selected]")

      render_hook(canvas, "graph_ungroup", %{"id" => group})
      assert held("work") == ~w(fetch save)
      refute Graph.get(graph(), group)

      render_hook(view, "shortcut", %{"key" => "undo"})
      assert held(group) == ~w(fetch save)
      render_hook(view, "shortcut", %{"key" => "undo"})
      assert held("work") == ~w(fetch save)
      refute Graph.get(graph(), group)
    end

    test "groups on the stage go into a new group where the first stood", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      %{x: x, y: y} = Graph.get(graph(), "check")

      view |> element("#pb-graph") |> render_hook("graph_group", %{"ids" => ["check"]})

      assert [%{id: group, parent: nil, x: ^x, y: ^y}] =
               Enum.reject(graph().containers, &(&1.id in ~w(start work check done)))

      assert held(group) == ["check"]
    end

    test "parts apart, or a group on the stage with steps, are refused with a sentence",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      canvas = element(view, "#pb-graph")
      before = graph()

      render_hook(canvas, "graph_group", %{"ids" => ["fetch", "mail"]})
      assert flashes(view) =~ "Choose steps or groups that sit side by side."

      render_hook(canvas, "graph_ungroup", %{"id" => "work"})
      assert flashes(view) =~ "Steps stay in a group."
      assert graph() == before
    end

    test "Enter goes to the first part of a group, Shift+Enter to the group a part sits in",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      canvas = element(view, "#pb-graph")

      render_hook(canvas, "graph_step", %{"id" => "work", "to" => "in"})
      assert view |> has_element?("#pb-graph-node-fetch[data-selected]")

      render_hook(canvas, "graph_step", %{"id" => "fetch", "to" => "out"})
      assert view |> has_element?("#pb-graph-container-work[data-selected]")

      render_hook(canvas, "graph_step", %{"id" => "work", "to" => "out"})
      assert view |> has_element?("#pb-graph-container-work[data-selected]")
    end

    test "the menu's Group takes the parts chosen together, and Choose its group shows inside one",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_hook(view, "ctx", %{
        "action" => "group",
        "type" => "container",
        "id" => "done",
        "ids" => ["check", "done"]
      })

      [%{id: group}] = Enum.reject(graph().containers, &(&1.id in ~w(start work check done)))
      assert held(group) == ~w(check done)

      menu = fn type, id ->
        view
        |> element("#pb-graph")
        |> render_hook("graph_ctx_menu", %{"type" => type, "id" => id})

        assert_reply(view, %{items: items})
        for %{kind: "item", key: key} <- items, do: key
      end

      assert "out" in menu.("container", "done")
      refute "out" in menu.("container", group)
      assert "out" in menu.("node", "fetch")

      render_hook(view, "ctx", %{"action" => "out", "type" => "container", "id" => "done"})
      assert view |> has_element?("#pb-graph-container-#{group}[data-selected]")
    end
  end

  test "an arrow with no label is chosen by pressing its line, and Delete removes it",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    refute view |> has_element?("#pb-graph-edge-label-p1")

    view |> element("#pb-graph-edge-hit-p1") |> render_click()
    assert view |> has_element?("#pb-graph-edge-p1[stroke-width='3']")
    assert view |> has_element?("#pb-graph-edge-p2[stroke-width='1.75']")

    render_hook(view, "shortcut", %{"key" => "delete"})
    refute view |> has_element?("#pb-graph-edge-p1")
    refute view |> has_element?("#pb-graph-edge-hit-p1")
    refute Enum.any?(graph().edges, &(&1.id == "p1"))

    render_hook(view, "shortcut", %{"key" => "undo"})
    assert view |> has_element?("#pb-graph-edge-hit-p1")
  end

  test "the outline lists where each group's arrows go, and an arrow is chosen from it",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path <> "?view=outline")

    assert view |> has_element?("#pb-outline-container-work #pb-outline-edge-p2", "Check")
    assert view |> has_element?("#pb-outline-container-work #pb-outline-edge-p3", "Done")
    assert view |> has_element?("#pb-outline-container-start #pb-outline-edge-p1")
    refute view |> has_element?("#pb-outline-container-done [id^=pb-outline-edge-]")

    view |> element("#pb-outline-edge-p3 button") |> render_click()
    assert view |> has_element?("#pb-outline-edge-p3 button[aria-current=true]")
  end

  test "the outline is a tree: a group inside a group sits under it at its place, rows chosen",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    canvas = element(view, "#pb-graph")
    render_hook(canvas, "graph_nest", %{"id" => "done", "container" => "work"})
    render_hook(canvas, "graph_move", %{"id" => "log", "container" => "work", "index" => 1})

    view |> element("#pb-kind-view-outline") |> render_click()

    rows =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#pb-graph-outline [role=treeitem]")
      |> Enum.map(&{hd(LazyHTML.attribute(&1, "id")), hd(LazyHTML.attribute(&1, "aria-level"))})
      |> Enum.filter(fn {id, _level} -> id =~ ~r/-(work|fetch|log|save|done)$/ end)

    assert rows == [
             {"pb-outline-container-work", "1"},
             {"pb-outline-node-fetch", "2"},
             {"pb-outline-node-log", "2"},
             {"pb-outline-node-save", "2"},
             {"pb-outline-container-done", "2"}
           ]

    assert view |> has_element?("#pb-outline-container-work #pb-outline-container-done")
    refute view |> has_element?("#pb-graph-outline > div > ul > #pb-outline-container-done")

    view |> element("#pb-outline-node-log > button") |> render_click()
    assert view |> has_element?("#pb-outline-node-log > button[aria-current=true]")

    view |> element("#pb-outline-container-done > button") |> render_click()
    assert view |> has_element?("#pb-outline-container-done > button[aria-current=true]")
  end

  test "an arrow the canvas cannot draw is listed with the problems", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    [token] =
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, %DocumentSession{}}, DocumentSession.fetch(token)),
          do: token

    {:ok, _session} =
      DocumentSession.apply_ops(
        token,
        [
          %{"kind" => "replace", "graph" => loose(graph())},
          %{"kind" => "add_edge", "item" => %{"id" => "lost", "from" => "start", "to" => "loose"}}
        ],
        "Loose"
      )

    open_audit(view)
    assert render(view) =~ "cannot be drawn"
    refute view |> has_element?("#pb-graph-edge-lost")
  end

  test "a problem pinned to an arrow is marked on it", %{conn: conn} do
    {:ok, _view, _html} = live(conn, @path)
    graph = graph()

    html =
      render_component(&MishkaCmsBuilderWeb.Live.GraphCanvas.canvas/1,
        session: %{document: graph, selection: nil, zoom: 100},
        kind: GraphDemo,
        problems: [%{edge: "p1", level: :warning, message: "This pipe has no cap."}]
      )

    assert html =~ ~s(id="pb-graph-edge-problem-p1")
    assert html =~ "This pipe has no cap."
    refute html =~ ~s(id="pb-graph-edge-problem-p2")
  end

  test "the code view shows the graph as data", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path <> "?view=code")

    assert view |> has_element?("#pb-kind-code", "Fetch the order")
    refute view |> has_element?("#pb-graph-stage")
  end

  test "the edge strips a tablet presses open both panels as drawers, even ones folded before",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    assert view |> element("#pb-left") |> render() =~ "max-[900px]:absolute"
    render_click(view, "toggle_rail", %{})
    render_click(view, "toggle_left", %{})
    refute view |> has_element?("#pb-kind-rail")
    refute view |> has_element?("#pb-left")

    view |> element("#pb-kind-rail-strip") |> render_click()
    assert view |> has_element?("#pb-kind-rail")

    view |> element("#pb-kind-left-strip") |> render_click()
    assert view |> has_element?("#pb-left")
    assert view |> element("#pb-kind-left-strip") |> render() =~ "data-open-library"
  end

  test "a kind whose save writes nowhere says its change is kept in the session, never saved",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view |> element("#pb-kind-tool-add_group") |> render_click()
    render_async(view)

    assert view |> has_element?("#pb-kind-saved", "Kept in this session")
    refute view |> has_element?("#pb-kind-saved", "Saved")
  end

  # The graph with a node that sits in no container, so an arrow to it has nowhere to end.
  defp loose(graph) do
    node = %{id: "loose", label: "Loose", type: "log"}

    graph
    |> Map.from_struct()
    |> Map.update!(:nodes, &(Enum.map(&1, fn n -> Map.from_struct(n) end) ++ [node]))
    |> Map.update!(:containers, &Enum.map(&1, fn c -> Map.from_struct(c) end))
    |> Map.update!(:edges, &Enum.map(&1, fn e -> Map.from_struct(e) end))
  end
end
