# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.GraphCanvasTest.NoGroups do
  @moduledoc false
  use MishkaInstaller.Event.Hook, event: "builder:node:before_add_container"

  @impl true
  def call(payload), do: {:reply, Map.put(payload, :error, "No new groups.")}
end

defmodule MishkaCmsBuilderWeb.Live.GraphCanvasTest do
  @moduledoc """
  The graph canvas's second pass, on `MishkaCmsBuilder.Dev.GraphDemo`: a step put on an arrow
  (its "+", a tile or a step dropped on it), quick add on the bare canvas and after a card, the
  right-press menu and the clipboard, the Layers tree's rows and its drops and renames, and the
  run's walked arrows. Each change is one undo step.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Dev.GraphDemo
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilderWeb.Live.GraphCanvas
  alias MishkaCmsBuilderWeb.Live.KindTree
  alias MishkaCmsBuilderWeb.Live.Panels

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

  defp chosen(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#pb-root")
    |> LazyHTML.attribute("data-selection")
    |> case do
      [key] when is_binary(key) ->
        [type, id] = String.split(key, ":", parts: 2)
        {String.to_existing_atom(type), id}

      _none ->
        nil
    end
  end

  defp session do
    [token] =
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, %DocumentSession{}}, DocumentSession.fetch(token)),
          do: token

    {:ok, session} = DocumentSession.fetch(token)
    session
  end

  defp graph, do: session().document

  defp address_query(to), do: to |> URI.parse() |> Map.get(:query) |> URI.decode_query()

  defp hook(view, event, params), do: view |> element("#pb-graph") |> render_hook(event, params)

  defp undo(view), do: render_hook(view, "shortcut", %{"key" => "undo"})

  defp plus_point(view, selector) do
    ~r/translate\((-?\d+) (-?\d+)\)/
    |> Regex.run(attribute(view, selector, "transform"), capture: :all_but_first)
    |> Enum.map(&String.to_integer/1)
  end

  defp attribute(view, selector, name) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(selector)
    |> LazyHTML.attribute(name)
    |> List.first()
  end

  describe "a line of a colour of its own" do
    test "is drawn in it: line, arrowhead, glow and badge, the badge's words black or white",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      {:ok, _session} =
        DocumentSession.apply_op(session().token, %{
          "kind" => "set_edge",
          "id" => "p2",
          "item" => %{"tone" => "#F5D90A", "label" => "Paid"}
        })

      {:ok, _session} =
        DocumentSession.apply_op(session().token, %{
          "kind" => "set_edge",
          "id" => "p3",
          "item" => %{"tone" => "#1d3a8a", "label" => "Late"}
        })

      render_click(view, "select", %{"type" => "edge", "id" => "p2"})

      assert attribute(view, "#pb-graph-edge-p2", "stroke") == "#f5d90a"

      assert attribute(view, "#pb-graph-edge-p2", "marker-end") ==
               "url(#pb-graph-arrow-hex-f5d90a)"

      assert attribute(view, "#pb-graph-arrow-hex-f5d90a path", "fill") == "#f5d90a"
      assert attribute(view, "#pb-graph-edge-halo-p2", "stroke") == "#f5d90a"
      assert attribute(view, "#pb-graph-edge-halo-p2", "stroke-opacity") == ".34"

      paid = attribute(view, "[data-label-for=p2]", "style")
      assert paid =~ "color:#000000"
      assert paid =~ "background-color:#f5d90a"
      assert attribute(view, "[data-label-for=p3]", "style") =~ "color:#ffffff"

      assert attribute(view, "#pb-graph-edge-p1", "marker-end") =~
               ~r/^url\(#pb-graph-arrow-[a-z_]+\)$/
    end

    test "a tone that is no colour and no name is refused, the line kept as it was",
         %{conn: conn} do
      {:ok, _view, _html} = live(conn, @path)
      before = Enum.find(graph().edges, &(&1.id == "p2")).tone

      for tone <- ["#f5d90a\" onload=\"x", "#fff", "red;background:url(x)"] do
        assert {:error, _reason} =
                 DocumentSession.apply_op(session().token, %{
                   "kind" => "set_edge",
                   "id" => "p2",
                   "item" => %{"tone" => tone}
                 })
      end

      assert Enum.find(graph().edges, &(&1.id == "p2")).tone == before
    end

    test "a line just drawn opens its menu as fresh, so its name field takes the focus",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      hook(view, "graph_connect", %{"from" => "start", "to" => "done"})

      assert_push_event(view, "pb:graph-line-menu", %{id: id, fresh: true})
      assert Enum.any?(graph().edges, &(&1.id == id))
    end
  end

  describe "a step put on an arrow" do
    test "the arrow's \"+\" is drawn with it, for an editor only", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      assert has_element?(view, "[data-edge-plus=p2][role=button][tabindex='0']")
    end

    test "a pick from its quick add goes between the two cards, chosen: the arrow keeps its id, one undo step",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = graph()

      hook(view, "graph_insert", %{"edge" => "p2", "entry" => "steps:delay"})

      after_insert = graph()
      p2 = Enum.find(after_insert.edges, &(&1.id == "p2"))
      assert p2.from == "work" and p2.tone == :ok and p2.label == "saved"
      new = Graph.get(after_insert, p2.to)
      assert [%{type: "delay"}] = Graph.nodes_of(after_insert, new.id)
      assert Enum.any?(after_insert.edges, &(&1.from == new.id and &1.to == "check"))
      assert chosen(view) == {:container, new.id}
      assert %{"container" => container} = view |> assert_patch() |> address_query()
      assert container == new.id

      undo(view)
      assert graph().edges == before.edges
      assert length(graph().containers) == length(before.containers)
    end

    test "a splice is told on telemetry with the kind, the document and the arrow, never its data",
         %{conn: conn} do
      ref =
        :telemetry_test.attach_event_handlers(self(), [[:mishka_cms, :builder, :graph, :spliced]])

      on_exit(fn -> :telemetry.detach(ref) end)
      {:ok, view, _html} = live(conn, @path)

      hook(view, "graph_insert", %{"edge" => "p2", "entry" => "steps:delay"})

      assert_received {[:mishka_cms, :builder, :graph, :spliced], ^ref, %{count: 1},
                       %{kind: GraphDemo, resource_id: "demo", edge_id: "p2"} = meta}

      assert Map.keys(meta) |> Enum.sort() == [:edge_id, :kind, :resource_id]

      hook(view, "graph_insert", %{"edge" => "gone", "entry" => "steps:delay"})
      refute_received {[:mishka_cms, :builder, :graph, :spliced], ^ref, _measures, _meta}

      plugin = MishkaCmsBuilderWeb.Live.GraphCanvasTest.NoGroups

      {:ok, _} =
        Event.write(%{
          name: plugin,
          event: "builder:node:before_add_container",
          extension: :mishka_installer,
          status: :started
        })

      :ok = EventHandler.do_compile("builder:node:before_add_container", :start, false)
      on_exit(fn -> Event.unregister(:name, plugin, false) end)

      assert hook(view, "graph_insert", %{"edge" => "p1", "entry" => "steps:delay"}) =~
               "No new groups."

      refute_received {[:mishka_cms, :builder, :graph, :spliced], ^ref, _measures, _meta}
    end

    test "a step dragged out of a card onto an arrow leaves its group and goes between",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      hook(view, "graph_splice", %{"edge" => "p1", "node" => "log"})

      graph = graph()
      p1 = Enum.find(graph.edges, &(&1.id == "p1"))
      assert Graph.get(graph, "log").container == p1.to
      assert Enum.any?(graph.edges, &(&1.from == p1.to and &1.to == "work"))
      refute Enum.any?(Graph.nodes_of(graph, "check"), &(&1.id == "log"))

      undo(view)
      assert Graph.get(graph(), "log").container == "check"
    end

    test "an arrow that left is answered with a sentence and nothing changes", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = graph()

      hook(view, "graph_insert", %{"edge" => "gone", "entry" => "steps:log"})

      assert graph() == before
      assert render(view) =~ "That line is no longer on the canvas."
    end
  end

  describe "the keyboard" do
    test "groups are named, and ports, arrows and a chosen arrow's ends are buttons to focus",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert has_element?(view, "#pb-graph-container-work[role=group][aria-label='Do the work']")

      assert has_attribute?(
               view,
               "[data-port=right][data-port-of=work][role=button][tabindex='0']",
               "aria-label",
               "Draw a line from Do the work, right side"
             )

      assert has_attribute?(
               view,
               "#pb-graph-container-start [data-line-of=p1][role=button][tabindex='0']",
               "aria-label",
               "Line from Start to Do the work"
             )

      assert has_element?(view, "[data-edge-hit=p1][tabindex='-1']")

      refute has_element?(view, "[data-edge-end][tabindex='0']")

      view |> element("#pb-graph-edge-hit-p1") |> render_click()

      assert has_element?(
               view,
               "[data-edge-end=from][data-edge-of=p1][role=button][tabindex='0']"
             )

      assert has_element?(view, "[data-edge-end=to][data-edge-of=p1][role=button][tabindex='0']")
    end

    test "each line's stop sits in the card it leaves, after the card's own buttons, so Tab goes from a card to its lines",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      order =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query(
          "#pb-graph-container-work [data-grip], #pb-graph-container-work [data-line-of]"
        )
        |> Enum.map(&(LazyHTML.attribute(&1, "data-line-of") |> List.first()))

      assert order == [nil, "p2", "p3"]
      refute has_element?(view, "#pb-graph-container-work [data-line-of=p1]")
      refute has_element?(view, "[tabindex='0'][data-edge-hit]")

      focus = view |> attribute("#pb-graph-line-stop-p2", "phx-focus") |> JSON.decode!()
      blur = view |> attribute("#pb-graph-line-stop-p2", "phx-blur") |> JSON.decode!()

      assert [["set_attr", %{"attr" => ["data-focus", "true"], "to" => "#pb-graph-edge-hit-p2"}]] =
               focus

      assert [["remove_attr", %{"attr" => "data-focus", "to" => "#pb-graph-edge-hit-p2"}]] = blur
    end

    test "the canvas carries the drop pill's words and the name a new group gets",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert has_element?(view, "#pb-graph[data-new-name='New group']")
      assert has_attribute?(view, "#pb-graph", "data-say-add", "Add to {name}")
      assert has_attribute?(view, "#pb-graph", "data-say-nest", "Put inside {name}")
      assert has_attribute?(view, "#pb-graph", "data-say-splice", "Insert on this connection")
      assert has_attribute?(view, "#pb-graph", "data-say-refused", "Can't connect here: {reason}")
    end

    test "a line drawn with Enter goes through the events a drag pushes, so the kind decides",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      hook(view, "graph_connect_start", %{"from" => "done"})
      assert_reply(view, %{targets: targets})
      assert "start" in targets

      hook(view, "graph_connect", %{"from" => "done", "to" => "start"})

      assert Enum.any?(graph().edges, &(&1.from == "done" and &1.to == "start"))
    end
  end

  test "on a narrow canvas the minimap keeps only its zoom row, off the cards", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    doc = view |> render() |> LazyHTML.from_fragment()
    [canvas] = doc |> LazyHTML.query("#pb-graph") |> LazyHTML.attribute("class")

    [map] =
      doc |> LazyHTML.query("#pb-graph-minimap [data-minimap]") |> LazyHTML.attribute("class")

    assert "@container/graph" in String.split(canvas)
    assert "@max-[720px]/graph:hidden" in String.split(map)
    assert has_element?(view, "#pb-graph-minimap #pb-graph-zoom-in")
  end

  test "a long top-to-bottom stage makes a narrow minimap, never a tall one", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view
    |> element("#pb-graph")
    |> render_hook("graph_place", %{"id" => "done", "x" => 40, "y" => 4000})

    assert_reply(view, %{ok: true})

    [style] =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#pb-graph-minimap [data-minimap]")
      |> LazyHTML.attribute("style")

    [_, width, height] = Regex.run(~r/width:(\d+)px; height:(\d+)px/, style)
    assert String.to_integer(height) <= 120
    assert String.to_integer(width) < 134
  end

  describe "quick add" do
    test "the entries are the library's, as the editor may see them", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      hook(view, "graph_quick_entries", %{})
      assert_reply(view, %{entries: entries})

      assert Enum.map(entries, & &1.key) ==
               ~w(steps:http steps:record steps:email steps:log steps:delay)
    end

    test "a pick on the bare canvas is a new group there, one undo step", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      groups = length(graph().containers)

      hook(view, "graph_quick_add", %{"entry" => "steps:email", "x" => 1200, "y" => 900})

      new = Enum.find(graph().containers, &(&1.x == 1200 and &1.y == 900))
      assert [%{type: "email"}] = Graph.nodes_of(graph(), new.id)

      undo(view)
      assert length(graph().containers) == groups
    end

    test "a pick after a card is a new group joined from it by a plain arrow", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      hook(view, "graph_add_after", %{"container" => "done", "entry" => "steps:log"})

      graph = graph()
      edge = Enum.find(graph.edges, &(&1.from == "done"))
      assert edge.tone == :plain
      assert [%{type: "log"}] = Graph.nodes_of(graph, edge.to)
      assert has_element?(view, "[data-port-plus=done]")
    end
  end

  describe "the right-press menu and the clipboard" do
    test "the menu of a card, an arrow and the canvas", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      items = fn type ->
        view |> element("#pb-graph") |> render_hook("graph_ctx_menu", %{"type" => type})
        assert_reply(view, %{items: items})
        for %{kind: "item", key: key} <- items, do: key
      end

      assert items.("container") ==
               ~w(rename duplicate code copy cut paste group ungroup into remove)

      assert items.("edge") == ~w(insert condition reset_route remove)
      assert items.("canvas") == ~w(paste add_container tidy fit)
    end

    test "the menu is sections of items, each with its icon and keys, titled on the canvas",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      entries = fn type ->
        view |> element("#pb-graph") |> render_hook("graph_ctx_menu", %{"type" => type})
        assert_reply(view, %{items: entries, check: [_ | _]})

        Enum.map(entries, fn
          %{kind: "item", key: key} -> key
          %{kind: "heading", label: label} -> "# " <> label
          %{kind: "separator"} -> "---"
        end)
      end

      assert entries.("canvas") ==
               [
                 "# Add",
                 "paste",
                 "add_container",
                 "---",
                 "# Arrange",
                 "tidy",
                 "---",
                 "# View",
                 "fit"
               ]

      assert entries.("container") ==
               ~w(rename duplicate code --- copy cut paste ---) ++
                 ["# Arrange", "group", "ungroup", "---", "# View", "into", "---", "remove"]

      view |> element("#pb-graph") |> render_hook("graph_ctx_menu", %{"type" => "container"})
      assert_reply(view, %{items: items})
      by_key = for %{kind: "item"} = item <- items, into: %{}, do: {item.key, item}

      assert %{tone: "danger", shortcut: "⌫", icon: [_ | _]} = by_key["remove"]

      assert %{tone: "default", shortcut: "⌘C", icon: [[_tag, %{}] | _]} = by_key["copy"]
      assert %{shortcut: "F2"} = by_key["rename"]
      assert %{shortcut: "⌘G", icon: [_ | _]} = by_key["group"]
      assert %{shortcut: "⇧⌘G"} = by_key["ungroup"]
      assert %{shortcut: "↵"} = by_key["into"]

      assert Enum.all?(Map.values(by_key), &(&1.checked == false and &1.disabled == false))
    end

    test "a line's menu opens with which line it is, and offers Reset the route only once its route is drawn by hand",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      entries = fn ->
        hook(view, "graph_ctx_menu", %{"type" => "edge", "id" => "p1"})
        assert_reply(view, %{items: items})
        items
      end

      assert [%{kind: "title", label: title} | rest] = entries.()
      assert String.replace(title, ["\u2068", "\u2069"], "") == "From Start to Do the work"
      refute Enum.any?(rest, &(&1[:key] == "reset_route"))
      refute Enum.any?(rest, &(&1[:kind] == "title"))

      hook(view, "graph_route", %{"id" => "p1", "end" => "from", "side" => "bottom"})
      assert Enum.any?(entries.(), &(&1[:key] == "reset_route"))

      hook(view, "graph_ctx_menu", %{"type" => "container", "id" => "work"})
      assert_reply(view, %{items: items})
      refute Enum.any?(items, &(&1.kind == "title"))
    end

    test "a line's \"+\" sits off the middle of the line and takes a press only once the line is chosen",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      plus = "#pb-graph-edge-plus-p2"

      assert attribute(view, plus, "pointer-events") == "none"
      assert attribute(view, plus, "class") =~ "focus:[pointer-events:all]"

      hook(view, "graph_drag", %{"ids" => ["work"], "dx" => 0, "dy" => 0})
      assert_reply(view, %{routes: %{"p2" => %{label: [lx, ly]}}})

      refute attribute(view, plus, "transform") == "translate(#{lx} #{ly})",
             "the plus is not on the line's middle"

      view |> element("#pb-graph-edge-hit-p2") |> render_click()
      assert attribute(view, plus, "pointer-events") == "all"
    end

    test "a line's \"+\" keeps clear of both its ends, and a line too short for that has none",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      plus = "#pb-graph-edge-plus-p2"

      refute has_element?(view, "#pb-graph-edge-plus-p1"),
             "p1 is 104 px long: half way to its middle is on the group's \"Add the next group\""

      hook(view, "graph_drag", %{"ids" => ["work"], "dx" => 0, "dy" => 0})
      assert_reply(view, %{routes: %{"p2" => %{points: points}}})
      [x, y] = plus_point(view, plus)

      for [ex, ey] <- [hd(points), List.last(points)],
          do: assert(:math.sqrt((x - ex) ** 2 + (y - ey) ** 2) >= 48)

      %{boxes: %{"work" => box}} = GraphCanvas.scene(graph(), GraphDemo)
      hook(view, "graph_place", %{"id" => "check", "x" => box.x + box.w + 60, "y" => box.y})

      refute has_element?(view, plus)
      assert has_element?(view, "#pb-graph-edge-hit-p2")
    end

    test "the canvas carries the note a fit says when some groups stay off screen", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert has_attribute?(
               view,
               "#pb-graph",
               "data-note-fit-least",
               "Some groups are off screen at the smallest size. Tidy up or scroll."
             )
    end

    test "the canvas's note keeps showing through a patch, so a press on a watched line can say why",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      kept = view |> attribute("#pb-graph-note", "phx-mounted") |> JSON.decode!()

      assert Enum.any?(
               kept,
               &match?(["ignore_attrs", %{"attrs" => ["data-shown", "data-way"]}], &1)
             )
    end

    test "an icon a kind's menu item names is drawn when the set holds it, and leaves room when not" do
      for name <- ~w(chevr x split check trash),
          do: assert([[_tag, %{}] | _] = Panels.icon_shapes(name))

      assert Panels.icon_shapes("no-such-icon") == nil
    end

    test "a group copied with its steps and pasted gets new ids, keeps its inner arrows only",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      hook(view, "graph_copy", %{"ids" => ["work", "check"]})
      assert_reply(view, %{clip: clip, containers: 2, nodes: 4})
      assert String.starts_with?(clip, "clip_")

      before = graph()
      hook(view, "graph_paste", %{"clip" => clip, "x" => 1500, "y" => 1200})

      graph = graph()
      new = graph.containers -- before.containers
      assert length(new) == 2
      assert Enum.all?(new, &(&1.id not in ["work", "check"]))
      assert Enum.any?(new, &(&1.x == 1500 and &1.y == 1200))
      assert length(graph.nodes) == length(before.nodes) + 4
      added = graph.edges -- before.edges
      ids = MapSet.new(new, & &1.id)
      assert length(added) == 2
      assert Enum.all?(added, &(MapSet.member?(ids, &1.from) and MapSet.member?(ids, &1.to)))

      undo(view)
      assert graph() == before
    end

    test "a step cut and pasted into another group moves there", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      hook(view, "graph_copy", %{"ids" => ["mail"]})
      assert_reply(view, %{clip: clip, containers: 0})
      hook(view, "graph_remove", %{"ids" => ["mail"]})
      refute Graph.get(graph(), "mail")

      hook(view, "graph_paste", %{"clip" => clip, "into" => "done"})

      assert [_end, %{id: "mail", type: "email", label: "Email the buyer"}] =
               Graph.nodes_of(graph(), "done")
    end

    test "a paste the browser makes up is refused: only the server's own copy is pasted",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = graph()

      made_up = %{
        "containers" => [%{"id" => "x", "label" => "X", "x" => 40, "y" => 900}],
        "nodes" => [
          %{"id" => "evil", "container" => "x", "type" => "anything", "label" => "Evil"}
        ],
        "edges" => []
      }

      hook(view, "graph_paste", %{"clip" => made_up, "x" => 40, "y" => 900})
      hook(view, "graph_paste", %{"clip" => "clip_notmine0", "x" => 40, "y" => 900})

      assert graph() == before
      assert render(view) =~ "There is nothing to paste."
    end

    test "a pasted step of a type this person may not add from the library is refused",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = graph()

      hook(view, "graph_copy", %{"ids" => ["trigger"]})
      assert_reply(view, %{clip: clip})
      hook(view, "graph_paste", %{"clip" => clip, "into" => "done"})
      hook(view, "graph_duplicate", %{"ids" => ["start"]})

      assert graph() == before
      assert render(view) =~ "cannot be added here."
    end

    test "a duplicate lands beside its source, one undo step", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      check = Graph.get(graph(), "check")

      hook(view, "graph_duplicate", %{"ids" => ["check"]})

      copy = Enum.find(graph().containers, &(&1.label == "Check copy"))
      assert {copy.x, copy.y} == {check.x + 24, check.y + 24}
      refute Enum.any?(graph().edges, &(&1.to == copy.id or &1.from == copy.id))

      undo(view)
      refute Enum.find(graph().containers, &(&1.label == "Check copy"))
    end

    test "the menu's own items: rename, remove, add a group at the point", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_hook(view, "ctx", %{
        "action" => "rename",
        "type" => "container",
        "id" => "done",
        "value" => "All done"
      })

      assert Graph.get(graph(), "done").label == "All done"

      render_hook(view, "ctx", %{"action" => "remove", "type" => "edge", "id" => "p3"})
      refute Graph.get(graph(), "p3")

      render_hook(view, "ctx", %{"action" => "add_container", "x" => 1400, "y" => 300})
      assert Enum.any?(graph().containers, &(&1.x == 1400 and &1.y == 300))
    end
  end

  describe "the host's shortcuts and the toolbar" do
    test "⌘C, ⌘X and ⌘V the host forwards act on what is selected, through the server's copy",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_click(view, "select", %{"type" => "node", "id" => "log"})
      render_hook(view, "shortcut", %{"key" => "cut", "node_id" => "node:log"})
      refute Graph.get(graph(), "log")

      render_click(view, "select", %{"type" => "container", "id" => "done"})
      render_hook(view, "shortcut", %{"key" => "paste"})
      assert Graph.get(graph(), "log").container == "done"

      render_click(view, "select", %{"type" => "container", "id" => "check"})
      render_hook(view, "shortcut", %{"key" => "copy"})
      render_hook(view, "shortcut", %{"key" => "paste"})
      assert Enum.count(graph().containers, &(&1.label == "Check copy")) == 1
    end

    test "⌘A chooses every group on the stage, in the page", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_hook(view, "shortcut", %{"key" => "select_all"})
      assert_push_event(view, "pb:graph-choose", %{ids: ["start", "work", "check", "done"]})
    end

    test "three quick + Group presses are three undo steps", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      groups = length(graph().containers)

      for _press <- 1..3, do: render_click(view, "kind_action", %{"key" => "add_group"})
      assert length(graph().containers) == groups + 3

      undo(view)
      assert length(graph().containers) == groups + 2
    end
  end

  describe "the Layers tree" do
    test "its rows are the groups in order, their steps and their arrows' targets" do
      graph =
        elem(GraphDemo.Document.load(%{id: "demo"}), 1).document |> Graph.builder() |> elem(1)

      rows = GraphCanvas.tree(GraphCanvas.scene(graph, GraphDemo))

      assert [
               {:container, "start", 0},
               {:node, "trigger", 1},
               {:edge, "p1", 1},
               {:container, "work", 0},
               {:node, "fetch", 1},
               {:node, "save", 1},
               {:edge, "p2", 1},
               {:edge, "p3", 1} | _rest
             ] = Enum.map(rows, &{&1.type, &1.id, &1.depth})

      assert %{label: "→ Check · saved"} = Enum.find(rows, &(&1.id == "p2"))
    end

    test "a group inside a group sits among its parent's steps at its place, as on the canvas" do
      {:ok, graph} =
        Graph.builder(%{
          containers: [
            %{id: "g2", label: "Group 2", x: 8, y: 8},
            %{id: "g3", label: "Group 3", parent: "g2", place: 1},
            %{id: "g5", label: "Group 5", parent: "g3"},
            %{id: "g4", label: "Group 4", parent: "g2"}
          ],
          nodes: [
            %{id: "wait", container: "g2", label: "Wait"},
            %{id: "fan", container: "g2", label: "Fan out"},
            %{id: "pick", container: "g5", label: "Choose a path"}
          ]
        })

      rows = GraphCanvas.tree(GraphCanvas.scene(graph, GraphDemo))

      assert Enum.map(rows, &{&1.id, &1.depth, &1.parent}) == [
               {"g2", 0, nil},
               {"wait", 1, "g2"},
               {"g3", 1, "g2"},
               {"g5", 2, "g3"},
               {"pick", 3, "g5"},
               {"fan", 1, "g2"},
               {"g4", 1, "g2"}
             ]
    end

    test "a filter keeps the matching rows and the groups they sit in; a fold hides a group's rows" do
      graph =
        elem(GraphDemo.Document.load(%{id: "demo"}), 1).document |> Graph.builder() |> elem(1)

      rows = GraphCanvas.tree(GraphCanvas.scene(graph, GraphDemo))

      shown = fn assigns ->
        html = render_component(&KindTree.tree/1, Map.put(assigns, :rows, rows))

        html
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("[data-tree-row]")
        |> LazyHTML.attribute("data-tree-row")
      end

      assert shown.(%{filter: "email"}) == ["check", "mail"]
      refute "trigger" in shown.(%{collapsed: ["start"]})
      assert "start" in shown.(%{collapsed: ["start"]})
    end

    test "the chosen row alone is drawn chosen, by the row itself and not by the step's face" do
      rows = [
        %{
          type: :container,
          id: "g",
          label: "G",
          parent: nil,
          depth: 0,
          children?: true,
          dots: []
        },
        %{
          type: :node,
          id: "n",
          label: "N",
          parent: "g",
          depth: 1,
          children?: false,
          dots: [],
          item: %{id: "n", label: "N"}
        },
        %{type: :node, id: "m", label: "M", parent: "g", depth: 1, children?: false, dots: []}
      ]

      html =
        render_component(&KindTree.tree/1,
          rows: rows,
          selection: {:node, "n"},
          kind: MishkaCmsBuilder.Test.LiveKind
        )
        |> LazyHTML.from_fragment()

      assert html |> LazyHTML.query("[aria-selected=true]") |> LazyHTML.attribute("data-tree-row") ==
               ["n"]

      assert html
             |> LazyHTML.query("[data-face-selected]")
             |> LazyHTML.attribute("data-face-selected") ==
               ["false"]

      assert html |> LazyHTML.query("[data-face-tree]") |> LazyHTML.attribute("data-face-tree") ==
               ["true"]
    end

    test "a step chosen on the canvas unfolds its group in Layers and asks for its row in view",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?left=layers")

      render_click(view, "tree_toggle", %{"id" => "work"})
      refute has_element?(view, "[data-tree-row=fetch]")

      render_click(view, "select", %{"type" => "node", "id" => "fetch"})

      assert has_element?(view, "[data-tree-row=fetch][aria-selected=true]")
      assert_push_event(view, "pb:graph-tree-reveal", %{id: "fetch"})
    end

    test "Find matches a step's type as well as its name, and marks the rows it matched" do
      graph =
        elem(GraphDemo.Document.load(%{id: "demo"}), 1).document |> Graph.builder() |> elem(1)

      rows = GraphCanvas.tree(GraphCanvas.scene(graph, GraphDemo))
      [%{item: %{type: type}, id: id} | _rest] = Enum.filter(rows, &(&1.type == :node))

      html =
        render_component(&KindTree.tree/1, rows: rows, filter: type)
        |> LazyHTML.from_fragment()

      assert id in (html
                    |> LazyHTML.query("[data-tree-hit]")
                    |> LazyHTML.attribute("data-tree-row"))
    end

    test "a pipe's row reads its target with an arrow, in its tone", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?left=layers")

      assert has_element?(view, "[data-tree-row=p1] [data-tree-pipe]")
      refute view |> element("[data-tree-row=p1] [data-tree-pick]") |> render() =~ "→"
    end

    test "a pipe of a colour of its own shows that colour on its row, its arrow and its words", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, @path <> "?left=layers")

      {:ok, _session} =
        DocumentSession.apply_op(session().token, %{
          "kind" => "set_edge",
          "id" => "p1",
          "item" => %{"tone" => "#1D3A8A"}
        })

      row = view |> element("[data-tree-row=p1] [data-tree-pipe]") |> render()

      assert row =~ ~s(data-tree-pipe="#1d3a8a")
      assert row =~ "color:color-mix(in oklab, #1d3a8a 70%, var(--pb-text))"
      assert row =~ "color:#1d3a8a"
    end

    test "a row's part is on the canvas under the row's own id, a pipe naming its two ends, for the row's preview",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      for %{id: id, from: from, to: to} <- graph().edges do
        assert has_element?(view, "[data-tree-row='#{id}'][data-tree-type=edge]")

        assert has_element?(
                 view,
                 "#pb-graph-edge-#{id}[data-from='#{from}'][data-to='#{to}'][class*='data-[hover-preview]:']"
               )
      end

      for {type, part} <- [{"container", "work"}, {"node", "fetch"}] do
        assert has_element?(view, "[data-tree-row=#{part}][data-tree-type=#{type}]")

        assert has_element?(
                 view,
                 "#pb-graph-#{type}-#{part}[class*='data-[hover-preview]:outline-dashed']"
               )
      end

      refute has_element?(view, "[data-hover-preview]")
    end

    test "a row's trash button removes its part", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?left=layers")

      view |> element("[data-tree-row=save] [data-tree-remove]") |> render_click()
      refute Graph.get(graph(), "save")
    end

    test "the fold buttons fold and unfold every group at once", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?left=layers")

      view |> element("#pb-kind-tree-fold") |> render_click()
      refute has_element?(view, "[data-tree-row=fetch]")
      assert has_element?(view, "[data-tree-row=work][aria-expanded=false]")

      view |> element("#pb-kind-tree-unfold") |> render_click()
      assert has_element?(view, "[data-tree-row=fetch]")
    end

    test "a step dropped into another group is one move; a rename is one rename", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_hook(view, "tree_drop", %{
        "type" => "node",
        "id" => "save",
        "parent" => "done",
        "index" => 0
      })

      assert [%{id: "save"}, %{id: "end"}] = Graph.nodes_of(graph(), "done")

      render_hook(view, "tree_rename", %{"type" => "node", "id" => "save", "value" => " Keep it "})

      assert Graph.get(graph(), "save").label == "Keep it"

      undo(view)
      undo(view)
      assert Graph.get(graph(), "save").container == "work"
    end

    test "Alt+Up past the first place of a group sends a step to the end of the group before",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      place = %{"type" => "node", "id" => "end", "parent" => "work", "index" => nil}

      render_hook(view, "tree_drop", place)
      assert graph() |> Graph.nodes_of("work") |> List.last() |> Map.fetch!(:id) == "end"

      undo(view)
      render_hook(view, "tree_drop", %{place | "id" => "save", "index" => 0})
      assert %{id: "save"} = graph() |> Graph.nodes_of("work") |> hd()
    end

    test "a row the kind keeps in place is drawn fixed, the rest move", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?left=layers")

      assert has_element?(view, "[data-tree-row=trigger][data-tree-fixed=true]")
      refute has_element?(view, "[data-tree-row=save][data-tree-fixed]")
      refute has_element?(view, "[data-tree-row=work][data-tree-fixed]")
    end

    test "the canvas and the open tree give every element its own id, after a change too",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?left=layers")

      ids = fn ->
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("[id]")
        |> LazyHTML.attribute("id")
      end

      assert ids.() -- Enum.uniq(ids.()) == []
      assert has_element?(view, "#pb-kind-tree-node-fetch")

      render_hook(view, "tree_drop", %{"type" => "node", "id" => "save", "parent" => "done"})
      view |> element("#pb-graph-edge-hit-p2") |> render_click()

      found = ids.()
      assert found -- Enum.uniq(found) == []
    end

    test "a group dropped onto another goes inside it", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_hook(view, "tree_drop", %{"type" => "container", "id" => "done", "parent" => "check"})

      assert Graph.get(graph(), "done").parent == "check"
    end
  end

  test "a run's overlay marks the arrows it walked and dulls the rest", %{conn: conn} do
    {:ok, _view, _html} = live(conn, @path)

    html =
      render_component(&GraphCanvas.canvas/1,
        session: session(),
        kind: GraphDemo,
        overlay: %{walked: %{"p1" => true}}
      )

    assert html =~ ~s(data-edge="p1")
    walked = html |> LazyHTML.from_fragment() |> LazyHTML.query("path[data-edge][data-walked]")

    assert walked
           |> Enum.map(
             &{LazyHTML.attribute(&1, "data-edge"), LazyHTML.attribute(&1, "data-walked")}
           )
           |> Map.new(fn {[id], [state]} -> {id, state} end) ==
             %{"p1" => "yes", "p2" => "no", "p3" => "no", "p4" => "no"}

    for path <- walked do
      assert [style] = LazyHTML.attribute(path, "style")
      assert style =~ "--pb-edge-w:1.75px"
      assert [class] = LazyHTML.attribute(path, "class")
      assert class =~ "var(--pb-edge-w)"
    end
  end

  describe "a drawing of its own" do
    defp drawn(conn, assigns) do
      {:ok, _view, _html} = live(conn, @path)

      (&GraphCanvas.canvas/1)
      |> render_component([session: session(), kind: GraphDemo] ++ assigns)
      |> LazyHTML.from_fragment()
    end

    defp found(html, selector), do: html |> LazyHTML.query(selector) |> Enum.count()

    test "the lines end as this drawing says", %{conn: conn} do
      dots = drawn(conn, ends: :dots)

      assert found(dots, "path[data-edge][marker-end]") == 0
      assert found(dots, "[data-graph-dots]") == 1
    end

    test "with no ends given, the kind's own stay", %{conn: conn} do
      own = drawn(conn, [])

      assert found(own, "path[data-edge][marker-end]") == 4
      assert found(own, "[data-graph-dots]") == 0
    end

    test "a line into the step that runs is marked and moves its dashes", %{conn: conn} do
      overlay = %{walked: %{"p1" => true, "p2" => :now}}
      html = drawn(conn, overlay: overlay, csp_nonce: "abc")

      assert found(html, ~s(path[data-edge="p1"][data-walked="yes"])) == 1
      assert found(html, ~s(path[data-edge="p2"][data-walked="now"])) == 1
      assert found(html, ~s(path[data-edge="p3"][data-walked="no"])) == 1
      assert found(html, ~s(style#pb-graph-walk[nonce="abc"])) == 1

      css = html |> LazyHTML.query("style#pb-graph-walk") |> LazyHTML.text()
      assert css =~ "prefers-reduced-motion: no-preference"
    end

    test "no style is drawn with nothing running, or without the page's nonce", %{conn: conn} do
      walked = drawn(conn, overlay: %{walked: %{"p1" => true}}, csp_nonce: "abc")
      assert found(walked, "style") == 0

      bare = drawn(conn, overlay: %{walked: %{"p1" => :now}})
      assert found(bare, "style") == 0
      assert found(bare, ~s(path[data-walked="now"])) == 1
    end

    test "the event for a view moved by hand is named only when asked for", %{conn: conn} do
      assert found(drawn(conn, pan_event: "map_moved"), ~s(#pb-graph[data-pan-event="map_moved"])) ==
               1

      assert found(drawn(conn, []), "#pb-graph[data-pan-event]") == 0
    end
  end
end
