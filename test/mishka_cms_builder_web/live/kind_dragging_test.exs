# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindDraggingTest do
  @moduledoc """
  A container dragged on the graph canvas, on `MishkaCmsBuilder.Dev.GraphDemo`: while it moves,
  `graph_drag` answers the hook with its lines there and changes nothing; on release
  `graph_place` answers whether the server took the move, so the hook can put the card back; a
  placed card's lines are routed again and are the same after a reload.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Dev.GraphDemo
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Scene

  @path "/admin/dashboard/runtime/builder/builder.graph_demo/drag"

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

  defp session do
    [token] =
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, %DocumentSession{}}, DocumentSession.fetch(token)),
          do: token

    {:ok, session} = DocumentSession.fetch(token)
    session
  end

  defp held(graph, id), do: Enum.map(Graph.members(graph, id), & &1.id)

  # What the container's card draws between its header and its drop box, top to bottom: each
  # node's row by its id and the room kept for each container inside it as `slot:<id>`.
  defp drawn(view, id) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(
      "#pb-graph-container-#{id} > [data-graph-node], #pb-graph-container-#{id} > [data-graph-slot]"
    )
    |> Enum.map(fn row ->
      case {LazyHTML.attribute(row, "data-graph-node"),
            LazyHTML.attribute(row, "data-graph-slot")} do
        {[node], _slot} -> node
        {[], [slot]} -> "slot:" <> slot
      end
    end)
  end

  defp d(view, edge) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#pb-graph-edge-#{edge}")
    |> LazyHTML.attribute("d")
    |> hd()
  end

  test "a drag is answered with the lines of the card's edges there, and changes nothing",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    before = session()

    view
    |> element("#pb-graph")
    |> render_hook("graph_drag", %{"ids" => ["work"], "dx" => 40, "dy" => 300, "seq" => 7})

    graph = before.document
    work = Graph.get(graph, "work")

    moved = %{
      graph
      | containers:
          Enum.map(
            graph.containers,
            &if(&1.id == "work", do: %{&1 | x: work.x + 40, y: work.y + 300}, else: &1)
          )
    }

    there = Scene.build(moved, Scene.options(GraphDemo))

    assert_reply(view, %{seq: 7, routes: routes})
    assert routes |> Map.keys() |> Enum.sort() == ~w(p1 p2 p3 p4)
    assert routes["p1"].d == there.routes["p1"].d
    assert routes["p1"].points == Enum.map(there.routes["p1"].points, &Tuple.to_list/1)

    after_drag = session()
    assert after_drag.document == before.document
    assert after_drag.past == before.past
    assert d(view, "p1") == Scene.build(graph, Scene.options(GraphDemo)).routes["p1"].d
  end

  test "a place the server takes is answered ok, and its lines are routed again", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    before = d(view, "p3")

    view
    |> element("#pb-graph")
    |> render_hook("graph_place", %{"id" => "done", "x" => 700, "y" => 600})

    assert_reply(view, %{ok: true})
    assert view |> has_element?("#pb-graph-container-done[data-x='700'][data-y='600']")

    placed = Scene.build(session().document, Scene.options(GraphDemo))
    assert d(view, "p3") == placed.routes["p3"].d
    refute d(view, "p3") == before
  end

  test "a place the server refuses is answered not ok, and nothing moves", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    before = session()

    view
    |> element("#pb-graph")
    |> render_hook("graph_place", %{"id" => "nowhere", "x" => 700, "y" => 600})

    assert_reply(view, %{ok: false})
    assert session().document == before.document
  end

  test "a placed card's lines are the same after a reload", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view
    |> element("#pb-graph")
    |> render_hook("graph_place", %{"id" => "check", "x" => 640, "y" => 420})

    drawn = for edge <- ~w(p1 p2 p3 p4), into: %{}, do: {edge, d(view, edge)}

    {:ok, again, _html} = live(conn, @path)

    assert again |> has_element?("#pb-graph-container-check[data-x='640'][data-y='420']")
    for edge <- ~w(p1 p2 p3 p4), do: assert(d(again, edge) == drawn[edge])
  end

  describe "a card carried left of and above every other" do
    defp put(view, id, x, y) do
      view
      |> element("#pb-graph")
      |> render_hook("graph_place", %{"id" => id, "x" => x, "y" => y})

      assert_reply(view, %{ok: true})
    end

    test "stays there, on stage that reaches there, after a reload and in a second editor",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      {:ok, second, _html} = live(conn, @path)

      assert view |> has_element?("#pb-graph-stage[data-left='0'][data-top='0']")
      put(view, "done", -350, -240)
      {:ok, again, _html} = live(conn, @path)

      for page <- [view, second, again] do
        settled(page)
        assert page |> has_element?("#pb-graph-container-done[data-x='-350'][data-y='-240']")

        assert page
               |> has_element?(
                 "#pb-graph-stage[data-left='358'][data-top='248'][style*='margin-left:358px'][style*='margin-top:248px']"
               )
      end

      assert d(again, "p3") == d(view, "p3")
      assert d(second, "p3") == d(view, "p3")
    end

    test "is on the minimap, and Tidy up brings it back beside the rest", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      put(view, "done", -350, -240)

      places =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("[data-testid=graph-minimap-box]")
        |> LazyHTML.attribute("style")
        |> Enum.map(&Regex.run(~r/^left:(-?\d+)px; top:(-?\d+)px/, &1, capture: :all_but_first))
        |> Enum.map(fn place -> Enum.map(place, &String.to_integer/1) end)

      assert length(places) == length(session().document.containers)
      assert Enum.all?(places, fn [x, y] -> x >= 0 and y >= 0 end)
      assert [[_x, 1]] = Enum.filter(places, fn [x, _y] -> x <= 2 end)

      view |> element("#pb-kind-tool-tidy") |> render_click()
      assert Enum.all?(session().document.containers, &(&1.x >= 8 and &1.y >= 8))
      assert view |> has_element?("#pb-graph-stage[data-left='0'][data-top='0']")
    end
  end

  describe "where a held card lands" do
    test "is answered when another card is in its way, and is where the release puts it",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      graph = session().document
      check = Graph.get(graph, "check")
      done = Graph.get(graph, "done")
      {dx, dy} = {check.x + 20 - done.x, check.y + 20 - done.y}

      view
      |> element("#pb-graph")
      |> render_hook("graph_drag", %{"ids" => ["done"], "dx" => dx, "dy" => dy})

      assert_reply(view, %{lands: %{"done" => [x, y]} = lands})
      assert map_size(lands) == 1
      refute {x, y} == {check.x + 20, check.y + 20}
      assert session().document == graph

      put(view, "done", check.x + 20, check.y + 20)
      assert %{x: ^x, y: ^y} = Graph.get(session().document, "done")
    end

    test "is not answered over free stage", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      view
      |> element("#pb-graph")
      |> render_hook("graph_drag", %{"ids" => ["done"], "dx" => -5000, "dy" => -5000})

      assert_reply(view, %{lands: lands})
      assert lands == %{}
    end

    test "is answered for a card carried out of the one that holds it", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      canvas = element(view, "#pb-graph")
      render_hook(canvas, "graph_nest", %{"id" => "done", "container" => "check"})
      scene = Scene.build(session().document, Scene.options(GraphDemo))
      {held, start} = {scene.boxes["done"], scene.boxes["start"]}

      render_hook(canvas, "graph_drag", %{
        "ids" => ["done"],
        "dx" => start.x + 20 - held.x,
        "dy" => start.y + 20 - held.y
      })

      assert_reply(view, %{lands: %{"done" => [x, y]}})

      render_hook(canvas, "graph_nest", %{
        "id" => "done",
        "container" => "",
        "x" => start.x + 20,
        "y" => start.y + 20
      })

      assert %{parent: nil, x: ^x, y: ^y} = Graph.get(session().document, "done")
    end
  end

  test "the canvas hands the hook the kind's guide distance and grid", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    assert view |> has_element?("#pb-graph[data-snap-guides='6'][data-snap-grid='0']")
  end

  describe "a line dragged from a port" do
    test "every card shows its ports, and a joined side's port shows without a hover",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert view |> has_element?("#pb-graph-port-start-right[data-port-of=start]")
      assert view |> has_element?("#pb-graph-port-done-top")
      assert view |> has_element?("#pb-graph-port-start-right [data-port-dot].opacity-100")
    end

    test "the start is answered with the cards the kind takes, and changes nothing",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = session()

      view |> element("#pb-graph") |> render_hook("graph_connect_start", %{"from" => "start"})

      assert_reply(view, %{targets: targets})
      assert Enum.sort(targets) == ~w(check done work)
      assert session().document == before.document
      assert session().past == before.past
    end

    test "a line let go on another card is an edge, chosen, and one undo step", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = length(session().past)

      view
      |> element("#pb-graph")
      |> render_hook("graph_connect", %{"from" => "start", "to" => "done"})

      assert_reply(view, %{ok: true})

      assert [%{id: id}] =
               Enum.filter(session().document.edges, &(&1.from == "start" and &1.to == "done"))

      assert session().selection == {:edge, id}
      assert view |> has_element?("#pb-graph-edge-#{id}[stroke-width='3']")
      assert length(session().past) == before + 1

      render_hook(view, "shortcut", %{"key" => "undo"})
      refute view |> has_element?("#pb-graph-edge-#{id}")
    end

    test "a line let go on its own card, or on a card that is not there, makes nothing",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = session()

      view
      |> element("#pb-graph")
      |> render_hook("graph_connect", %{"from" => "start", "to" => "start"})

      assert_reply(view, %{ok: false})
      assert render(view) =~ "Drag the line to another card."

      view
      |> element("#pb-graph")
      |> render_hook("graph_connect", %{"from" => "start", "to" => "nowhere"})

      assert_reply(view, %{ok: false})
      assert session().document == before.document
    end
  end

  test "a chosen arrow shows a handle on each end, and its end carried to another card moves it",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    refute view |> has_element?("[data-edge-end]")

    view |> element("#pb-graph-edge-hit-p3") |> render_click()
    assert view |> has_element?("#pb-graph-edge-end-p3-from[data-edge-end=from]")
    assert view |> has_element?("#pb-graph-edge-end-p3-to[data-edge-end=to]")
    before = length(session().past)

    view
    |> element("#pb-graph")
    |> render_hook("graph_reconnect", %{"id" => "p3", "end" => "to", "to" => "start"})

    assert_reply(view, %{ok: true})
    assert %{from: "work", to: "start"} = Graph.get(session().document, "p3")
    assert length(session().past) == before + 1
    assert view |> has_element?("#pb-graph-edge-p3[data-to=start]")
  end

  describe "a line's route set by hand" do
    defp route(id), do: Graph.Route.route_of(Graph.get(session().document, id))

    test "a chosen line shows its bend; a bend dragged is kept as one undo step",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      refute view |> has_element?("[data-edge-bend]")

      view |> element("#pb-graph-edge-hit-p3") |> render_click()
      before = length(session().past)
      plain = d(view, "p3")

      hook = element(view, "#pb-graph")
      render_hook(hook, "graph_route", %{"id" => "p3", "bend" => 30})
      assert_reply(view, %{ok: true})
      assert length(session().past) == before + 1
      render_hook(hook, "graph_route", %{"id" => "p3", "bend" => -10})

      assert route("p3") == %{"bend" => 20}
      refute d(view, "p3") == plain
      assert view |> has_element?("#pb-graph-edge-bend-p3[data-axis]")
    end

    test "an end let go on another port of its card keeps that side, and Reset the route forgets it",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      hook = element(view, "#pb-graph")
      plain = d(view, "p3")

      render_hook(hook, "graph_route", %{"id" => "p3", "end" => "from", "side" => "bottom"})
      assert route("p3") == %{"from" => "bottom"}
      assert view |> has_element?("#pb-graph-edge-p3[data-from-side=bottom]")

      render_hook(hook, "graph_route", %{"id" => "p3", "end" => "from", "side" => "inside"})
      assert route("p3") == %{"from" => "bottom"}

      before = length(session().past)
      render_hook(hook, "ctx", %{"action" => "reset_route", "type" => "edge", "id" => "p3"})

      assert route("p3") == %{}
      assert length(session().past) == before + 1
      assert d(view, "p3") == plain
    end

    test "an end carried to a port of another card moves there and keeps that side, one undo step",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = length(session().past)

      view
      |> element("#pb-graph")
      |> render_hook("graph_reconnect", %{
        "id" => "p3",
        "end" => "to",
        "to" => "start",
        "side" => "top"
      })

      assert_reply(view, %{ok: true})
      assert %{from: "work", to: "start"} = Graph.get(session().document, "p3")
      assert route("p3") == %{"to" => "top"}
      assert length(session().past) == before + 1
    end
  end

  describe "a node or a library entry carried to a place" do
    test "a node let go between two nodes of another container lands there, one undo step",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = length(session().past)

      view
      |> element("#pb-graph")
      |> render_hook("graph_move", %{"id" => "log", "container" => "work", "index" => 1})

      assert_reply(view, %{ok: true})
      graph = session().document
      assert graph |> Graph.nodes_of("work") |> Enum.map(& &1.id) == ~w(fetch log save)
      refute graph |> Graph.nodes_of("check") |> Enum.any?(&(&1.id == "log"))
      assert length(session().past) == before + 1
    end

    test "a node let go above another in its own container comes first", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      view
      |> element("#pb-graph")
      |> render_hook("graph_move", %{"id" => "save", "container" => "work", "index" => 0})

      assert session().document |> Graph.nodes_of("work") |> Enum.map(& &1.id) == ~w(save fetch)
    end

    test "a node or an entry let go under a container inside another lands under it",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      canvas = element(view, "#pb-graph")

      render_hook(canvas, "graph_nest", %{"id" => "done", "container" => "work"})
      assert held(session().document, "work") == ~w(fetch save done)

      render_hook(canvas, "graph_move", %{"id" => "log", "container" => "work", "index" => 3})
      assert_reply(view, %{ok: true})
      assert held(session().document, "work") == ~w(fetch save done log)

      render_hook(canvas, "graph_drop", %{
        "entry" => "steps:http",
        "container" => "work",
        "index" => 2
      })

      assert ["fetch", "save", added, "done", "log"] = held(session().document, "work")
      refute added in ~w(fetch save done log)

      assert drawn(view, "work") == ["fetch", "save", added, "slot:done", "log"]
    end

    test "the browser's own drag and drop is off the nodes, so the pointer carries them",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert view |> has_element?("#pb-graph-node-fetch[draggable=false]")
    end
  end

  describe "a container put inside another by a drag" do
    test "held over another and let go, it goes inside; dragged out, it comes out where it lands",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = length(session().past)

      view
      |> element("#pb-graph")
      |> render_hook("graph_nest", %{"id" => "done", "container" => "check"})

      assert_reply(view, %{ok: true})
      assert %{parent: "check"} = Graph.get(session().document, "done")
      assert view |> has_element?("#pb-graph-container-done[data-parent=check]")
      assert view |> has_element?("#pb-graph-container-head-done[data-grip]")

      view
      |> element("#pb-graph")
      |> render_hook("graph_nest", %{"id" => "done", "container" => "", "x" => 700, "y" => 600})

      assert_reply(view, %{ok: true})
      assert %{parent: nil, x: 700, y: 600} = Graph.get(session().document, "done")
      assert length(session().past) == before + 2

      render_hook(view, "shortcut", %{"key" => "undo"})
      assert %{parent: "check"} = Graph.get(session().document, "done")
    end

    test "let go where the line shows among another's steps, it lands at that place",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      view
      |> element("#pb-graph")
      |> render_hook("graph_nest", %{"id" => "done", "container" => "work", "index" => 1})

      assert_reply(view, %{ok: true})
      assert held(session().document, "work") == ~w(fetch done save)
      assert drawn(view, "work") == ~w(fetch slot:done save)
    end

    test "a container the graph refuses to nest is answered not ok, and stays", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      view
      |> element("#pb-graph")
      |> render_hook("graph_nest", %{"id" => "done", "container" => "done"})

      assert_reply(view, %{ok: false})
      assert %{parent: nil} = Graph.get(session().document, "done")
    end
  end

  describe "several containers chosen together" do
    test "let go together, they are placed as one undo step", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = length(session().past)

      places = [
        %{"id" => "check", "x" => 900, "y" => 40},
        %{"id" => "done", "x" => 900, "y" => 400}
      ]

      view
      |> element("#pb-graph")
      |> render_hook("graph_place_many", %{"places" => places})

      assert_reply(view, %{ok: true})
      assert %{x: 900, y: 40} = Graph.get(session().document, "check")
      assert %{x: 900, y: 400} = Graph.get(session().document, "done")
      assert length(session().past) == before + 1

      render_hook(view, "shortcut", %{"key" => "undo"})
      refute match?(%{x: 900}, Graph.get(session().document, "check"))
      refute match?(%{x: 900}, Graph.get(session().document, "done"))
    end

    test "removed together, the kind's refusal of one keeps them all", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      view
      |> element("#pb-graph")
      |> render_hook("graph_remove_many", %{"ids" => ["check", "done"]})

      assert_reply(view, %{ok: false})
      assert Graph.get(session().document, "check")
      assert Graph.get(session().document, "done")
    end

    test "steps chosen with groups are removed first, then the groups, as one undo step",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = length(session().past)

      view
      |> element("#pb-graph")
      |> render_hook("graph_remove_many", %{"ids" => ["check", "mail", "log", "end"]})

      assert_reply(view, %{ok: true})
      document = session().document

      for id <- ~w(check mail log end), do: refute(Graph.get(document, id))
      assert Graph.get(document, "done")
      assert length(session().past) == before + 1

      render_hook(view, "shortcut", %{"key" => "undo"})
      for id <- ~w(check mail log end), do: assert(Graph.get(session().document, id))
    end

    test "a step among the places of a group drag is left where it is", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      fetch = Graph.get(session().document, "fetch")

      places = [
        %{"id" => "check", "x" => 900, "y" => 40},
        %{"id" => "fetch", "x" => 900, "y" => 400}
      ]

      view
      |> element("#pb-graph")
      |> render_hook("graph_place_many", %{"places" => places})

      assert_reply(view, %{ok: true})
      assert %{x: 900} = Graph.get(session().document, "check")
      assert Graph.get(session().document, "fetch") == fetch
    end

    test "a group inside another, removed with it, goes first", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      canvas = element(view, "#pb-graph")

      render_hook(canvas, "graph_remove_many", %{"ids" => ["end"]})
      render_hook(canvas, "graph_nest", %{"id" => "done", "container" => "check"})
      assert %{parent: "check"} = Graph.get(session().document, "done")

      render_hook(canvas, "graph_remove_many", %{"ids" => ["check", "done", "mail", "log"]})
      assert_reply(view, %{ok: true})
      refute Graph.get(session().document, "check")
      refute Graph.get(session().document, "done")
    end

    test "the chosen container carries data-selected, for the hook's Shift-click", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      view |> element("#pb-graph-container-head-work") |> render_click()
      assert view |> has_element?("#pb-graph-container-work[data-selected]")
      refute view |> has_element?("#pb-graph-container-done[data-selected]")
    end
  end

  describe "room made after a change, in the same undo step" do
    test "a group let go on another settles beside it", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      check = Graph.get(session().document, "check")

      view
      |> element("#pb-graph")
      |> render_hook("graph_place", %{"id" => "done", "x" => check.x + 20, "y" => check.y + 20})

      assert_reply(view, %{ok: true})
      scene = Scene.build(session().document, Scene.options(GraphDemo))
      refute overlap?(scene.boxes["done"], scene.boxes["check"])
    end

    test "a step a kind's own form adds pushes the group under it down", %{conn: conn} do
      {:ok, _view, _html} = live(conn, @path)
      %{token: token, document: graph} = session()
      done_y = Graph.get(graph, "done").y

      for n <- 1..4 do
        {:ok, _session} =
          DocumentSession.apply_op(token, %{
            "kind" => "add_node",
            "container" => "check",
            "item" => %{"type" => "log", "label" => "Log #{n}"}
          })
      end

      graph = session().document
      scene = Scene.build(graph, Scene.options(GraphDemo))
      check = scene.boxes["check"]
      done = scene.boxes["done"]

      assert Graph.get(graph, "done").y > done_y
      assert done.y >= check.y + check.h

      pushed = Graph.get(graph, "done").y
      {:ok, _session} = DocumentSession.undo(token)
      assert length(Graph.nodes_of(session().document, "check")) == 5
      assert Graph.get(session().document, "done").y < pushed
    end
  end

  defp overlap?(a, b),
    do: a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end
