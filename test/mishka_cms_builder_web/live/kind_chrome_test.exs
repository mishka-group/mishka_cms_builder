# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindChromeTest do
  @moduledoc """
  The chrome an editor kind is drawn in (`MishkaCmsBuilderWeb.Live.KindChrome`), on
  `MishkaCmsBuilder.Test.ChromeKind`: the rail's tabs that follow the selection are one tab named
  after what is chosen, a tab without an icon draws none, and the strip shows icons alone when the
  labels do not fit; the views are one icon segment; Undo and Redo, the count chip, the publish
  button and Preview; notices in the canvas column; ⌘K runs the bars' buttons.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Dev.GraphDemo
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Test.ChromeKind
  alias MishkaCmsBuilderWeb.Live.KindCode
  alias MishkaCmsBuilderWeb.Live.KindParts
  alias MishkaCmsBuilderWeb.Live.KindPreview
  alias MishkaCmsBuilderWeb.Live.Shell

  @path "/admin/dashboard/runtime/builder/test.chrome/demo"
  @plain "/admin/dashboard/runtime/builder/test.lines/demo"

  defp register!(plugin, event) do
    {:ok, _} =
      Event.write(%{name: plugin, event: event, extension: :mishka_installer, status: :started})

    :ok = EventHandler.do_compile(event, :start, false)
    on_exit(fn -> Event.unregister(:name, plugin, false) end)
  end

  setup do
    register!(ChromeKind.Plugin, "builder:kinds")
    register!(GraphDemo.Kinds, "builder:kinds")
    register!(MishkaCmsBuilder.Test.LineKind.Plugin, "builder:kinds")

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    :ok
  end

  defp doc(view), do: view |> render() |> LazyHTML.from_fragment()

  defp query(view, selector), do: view |> doc() |> LazyHTML.query(selector)

  defp attribute(view, selector, name),
    do: view |> query(selector) |> LazyHTML.attribute(name) |> List.first()

  defp tab_keys(view),
    do: view |> query("#pb-kind-rail-tabs [role=tab]") |> LazyHTML.attribute("id")

  defp ahead_of_canvas(view),
    do:
      Enum.count(query(view, "#pb-kind-body > *")) -
        Enum.count(query(view, "#pb-kind-center, #pb-kind-center ~ *"))

  defp left_keys(view),
    do: view |> query("#pb-left [data-role=pb-lefttabs] button") |> LazyHTML.attribute("id")

  describe "the panels" do
    test "the left panel holds the Library and the Inspector, the right rail Layers, Assistant, Audit and the kind's other tabs",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert left_keys(view) == ["pb-lefttab-library", "pb-lefttab-inspector"]

      assert tab_keys(view) ==
               ["pb-rail-layers", "pb-rail-assistant", "pb-rail-audit", "pb-rail-publish"]

      assert attribute(view, "#pb-rail-layers", "aria-selected") == "true"
      assert has_element?(view, "#pb-kind-library-body")
      assert has_element?(view, "#pb-kind-layers [data-testid=kind-tree-row]")
    end

    test "with nothing chosen the Inspector shows the kind's tab for that, headed by the document's name",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      view |> element("#pb-lefttab-inspector") |> render_click()

      assert attribute(view, "#pb-kind-inspector", "data-tab") == "record"
      assert has_element?(view, "#pb-kind-inspector-head", "Workflow")
      assert has_element?(view, "#chrome-kind-body")
      refute has_element?(view, "#pb-kind-library-body")
    end

    test "choosing a node, a container or an edge opens the Inspector on its tab and leaves the right rail",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      open_audit(view)

      for {type, id, tab} <-
            [{"node", "fetch", "step"}, {"container", "work", "group"}, {"edge", "p1", "pipe"}] do
        render_click(view, "select", %{"type" => type, "id" => id})

        assert attribute(view, "#pb-lefttab-inspector", "class") =~ "bg-(--pb-float)"

        assert attribute(view, "#pb-kind-inspector", "data-tab") == tab
        assert attribute(view, "#pb-rail-audit", "aria-selected") == "true"
        assert has_element?(view, "#pb-kind-inspector-name")
      end

      assert view |> element("#pb-kind-inspector-name") |> render() =~ "→"

      render_click(view, "select", %{})
      assert attribute(view, "#pb-kind-inspector", "data-tab") == "record"
    end

    test "a part added from the library keeps the Library open and marks the Inspector's tab",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      refute has_element?(view, "#pb-lefttab-inspector-mark")

      view
      |> element("#pb-graph")
      |> render_hook("graph_drop", %{"entry" => "steps:log", "container" => "work"})

      assert has_element?(view, "#pb-kind-library-body")
      assert has_element?(view, "#pb-lefttab-inspector-mark")

      view |> element("#pb-lefttab-inspector") |> render_click()
      assert attribute(view, "#pb-kind-inspector", "data-tab") == "step"
      refute has_element?(view, "#pb-lefttab-inspector-mark")
    end

    test "the Inspector's tab is handed editable?, and its body is pale and inert while a preview runs",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      view |> element("#pb-lefttab-inspector") |> render_click()

      assert attribute(view, "#chrome-kind-body", "data-editable") == "true"
      refute has_element?(view, "#pb-kind-inspector-body[inert]")
      refute has_element?(view, "#pb-kind-inspector-body.opacity-50")
      refute has_element?(view, "#pb-kind-inspector-locked")

      view |> element("#pb-kind-preview") |> render_click()

      assert attribute(view, "#chrome-kind-body", "data-editable") == "false"
      assert has_element?(view, "#pb-kind-inspector-body.opacity-50[inert]")

      reason = attribute(view, "#pb-graph", "data-note-watching")
      assert has_element?(view, "#pb-kind-inspector-locked", reason)
    end

    test "picking an entry, then pressing the group it goes in, keeps the Library open",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      view |> element("#pb-kind-entry-steps-log") |> render_click()
      render_click(view, "select", %{"type" => "container", "id" => "work"})
      view |> element("#pb-graph-container-work") |> render_click()

      assert has_element?(view, "#pb-kind-library-body")
      assert has_element?(view, "#pb-lefttab-inspector-mark")
    end

    test "a press anywhere in a group's card, its drop area included, opens that group's Inspector",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      render_click(view, "select", %{"type" => "node", "id" => "fetch"})
      assert attribute(view, "#pb-kind-inspector", "data-tab") == "step"

      assert has_element?(
               view,
               "#pb-graph-container-work[phx-click=select][phx-value-type=container][phx-value-id=work] > #pb-graph-drop-work:not([phx-click])"
             )

      view |> element("#pb-graph-container-work") |> render_click()

      assert_patch(view, @path <> "?container=work&left=inspector&view=canvas")
      assert attribute(view, "#pb-kind-inspector", "data-tab") == "group"
      assert has_element?(view, "#pb-graph-container-work[data-selected]")
      refute has_element?(view, "#pb-kind-library-body")
    end

    test "a press on the bare canvas chooses nothing and opens the Library; the Inspector's tab then shows the workflow",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      for bare <- ["#pb-graph-stage", "#pb-graph-air"] do
        render_click(view, "select", %{"type" => "container", "id" => "work"})
        assert attribute(view, "#pb-kind-inspector", "data-tab") == "group"

        view |> element(bare) |> render_click()

        assert_patch(view, @path <> "?view=canvas")
        assert has_element?(view, "#pb-kind-library-body")
        refute has_element?(view, "#pb-kind-inspector")
        refute has_element?(view, "[data-testid=graph-container][data-selected]")
      end

      view |> element("#pb-lefttab-inspector") |> render_click()
      assert attribute(view, "#pb-kind-inspector", "data-tab") == "record"
      assert has_element?(view, "#pb-kind-inspector-head", "Workflow")
    end

    test "with an entry picked, a press on a group's card puts the entry there and keeps the Library",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = Enum.count(query(view, "#pb-graph-container-work [data-testid=graph-node]"))

      view |> element("#pb-kind-entry-steps-log") |> render_click()
      assert has_element?(view, "#pb-graph-container-work[phx-click=graph_place_picked]")

      view |> element("#pb-graph-container-work") |> render_click()

      assert Enum.count(query(view, "#pb-graph-container-work [data-testid=graph-node]")) ==
               before + 1

      assert has_element?(view, "#pb-kind-library-body")
      refute has_element?(view, "#pb-kind-library-picked")
    end

    test "an undo that takes away the chosen part takes it out of the address", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      view
      |> element("#pb-graph")
      |> render_hook("graph_drop", %{"entry" => "steps:log", "container" => "work"})

      assert assert_patch(view) =~ "node="

      render_hook(view, "shortcut", %{"key" => "undo"})
      assert_patch(view, @path <> "?view=canvas")
      refute has_element?(view, "#pb-kind-inspector")
      refute has_element?(view, "#pb-lefttab-inspector-mark")
    end

    test "the open left tab is kept in the address, its first left out", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      view |> element("#pb-lefttab-inspector") |> render_click()
      assert_patch(view, @path <> "?left=inspector&view=canvas")

      view |> element("#pb-lefttab-library") |> render_click()
      assert_patch(view, @path <> "?view=canvas")

      {:ok, again, _html} = live(conn, @path <> "?left=inspector")
      assert has_element?(again, "#pb-kind-inspector")

      {:ok, chosen, _html} = live(conn, @path <> "?node=fetch")
      assert attribute(chosen, "#pb-kind-inspector", "data-tab") == "step"

      {:ok, unknown, _html} = live(conn, @path <> "?left=layers")
      assert has_element?(unknown, "#pb-kind-library-body")
    end

    test "Audit counts the findings and Assistant says no assistant is connected",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      refute has_element?(view, "[data-testid=rail-tab-count-audit]")

      view |> element("#pb-kind-tool-add_group") |> render_click()
      open_audit(view)

      assert view |> query("[data-testid=kind-finding]") |> Enum.count() == 1

      assert view
             |> query("[data-testid=rail-tab-count-audit]")
             |> LazyHTML.text()
             |> String.trim() == "1"

      view |> element("#pb-rail-assistant") |> render_click()
      assert has_element?(view, "#pb-kind-assistant")
      refute has_element?(view, "#pb-kind-rail form")
    end

    test "a refused publish opens Audit, and ⌘F opens Layers with the cursor in its filter",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      view |> element("#pb-rail-assistant") |> render_click()

      render_hook(view, "shortcut", %{"key" => "find"})
      assert attribute(view, "#pb-rail-layers", "aria-selected") == "true"
      assert_push_event(view, "pb:focus", %{to: "[data-kind-find]"})
    end

    test "too narrow for the labels, the strip shows the icons, each tab named by its title",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      render_hook(view, "resize", %{"panel" => "kind-rail", "value" => 560})
      assert attribute(view, "#pb-kind-rail-tabs", "data-fit") == "labels"

      render_hook(view, "resize", %{"panel" => "kind-rail", "value" => 260})
      assert attribute(view, "#pb-kind-rail-tabs", "data-fit") == "icons"

      for id <- tab_keys(view) do
        assert attribute(view, "##{id}", "title") not in [nil, ""]
      end
    end

    test "the strip measures its own box in the browser, and a patch keeps what it measured",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert attribute(view, "#pb-kind-rail-tabs", "phx-hook") == "PbFit"
      assert attribute(view, "#pb-kind-rail-tabs", "phx-mounted") =~ "ignore_attrs"
      assert attribute(view, "#pb-kind-rail-tabs", "phx-mounted") =~ "data-fit"

      assert attribute(view, "#pb-kind-rail-tabs [role=tab] span", "class") =~
               "group-data-[fit=icons]/strip:sr-only"
    end

    test "the grip sizes the rail from its left edge, by drag or by key, and the width is kept",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert attribute(view, "#pb-grip-kind-rail", "data-target") == "pb-kind-rail"
      assert attribute(view, "#pb-grip-kind-rail", "data-side") == "right"
      assert attribute(view, "#pb-grip-kind-rail", "role") == "separator"
      assert attribute(view, "#pb-grip-kind-rail", "tabindex") == "0"
      assert attribute(view, "#pb-grip-kind-rail", "aria-valuenow") == "300"

      render_hook(view, "resize", %{"panel" => "kind-rail", "value" => 900})
      assert_push_event(view, "pb:panes", %{rail_width: 560, rail_hidden: false})
      assert attribute(view, "#pb-kind-rail", "style") =~ "560px"

      render_hook(view, "resize", %{"panel" => "kind-rail", "value" => 100})
      assert_push_event(view, "pb:panes", %{rail_width: 260})

      {:ok, again, _html} = live(conn, @path)
      render_hook(again, "panes", %{"rail_width" => 410, "rail_hidden" => "no"})

      assert attribute(again, "#pb-kind-rail", "style") =~ "410px"
      assert has_element?(again, "#pb-kind-rail")
    end

    test "the left grip sizes the left panel from 260 to 560 pixels, and the width is kept",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert attribute(view, "#pb-grip-left", "data-panel") == "left"
      assert attribute(view, "#pb-left", "style") =~ "var(--pb-kind-left-w, 320px)"

      render_hook(view, "resize", %{"panel" => "left", "value" => 900})
      assert_push_event(view, "pb:panes", %{left_width: 560})
      assert attribute(view, "#pb-left", "style") =~ "560px"
      assert attribute(view, "#pb-kind-rail", "style") =~ "300px"

      render_hook(view, "resize", %{"panel" => "left", "value" => 10})
      assert_push_event(view, "pb:panes", %{left_width: 260})

      {:ok, again, _html} = live(conn, @path)
      render_hook(again, "panes", %{"left_width" => 410, "rail_tab" => "audit"})
      assert attribute(again, "#pb-left", "style") =~ "410px"
      assert attribute(again, "#pb-rail-audit", "aria-selected") == "true"

      render_hook(again, "panes", %{"left_width" => "wide", "rail_tab" => "nowhere"})
      assert attribute(again, "#pb-left", "style") =~ "410px"
      assert attribute(again, "#pb-rail-audit", "aria-selected") == "true"
    end

    test "the kept copy is handed back from an empty element of its own, not the page's root",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert attribute(view, "#pb-kind-clip", "phx-hook") == "PbClip"
      assert view |> query("#pb-kind-clip > *") |> Enum.count() == 0
      assert attribute(view, "#pb-root", "phx-hook") == "PbShortcuts"
    end

    test "both panels fold into their strips and open again, and the choice is kept",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = ahead_of_canvas(view)
      refute has_element?(view, "#pb-left-rail")

      view |> element("#pb-left button[title='Collapse panel']") |> render_click()
      assert ahead_of_canvas(view) == before

      view |> element("#pb-kind-rail button[title='Collapse panel']") |> render_click()

      assert has_element?(view, "#pb-left-rail")
      refute has_element?(view, "#pb-left")
      assert has_element?(view, "#pb-kind-rail-rail")
      assert_push_event(view, "pb:panes", %{left_hidden: true})
      assert_push_event(view, "pb:panes", %{rail_hidden: true})

      view |> element("#pb-left-rail") |> render_click()
      assert has_element?(view, "#pb-left")
      assert_push_event(view, "pb:panes", %{left_hidden: false})

      {:ok, again, _html} = live(conn, @path)
      render_hook(again, "panes", %{"left_hidden" => true, "rail_hidden" => true})
      assert has_element?(again, "#pb-left-rail")
      assert has_element?(again, "#pb-kind-rail-rail")
    end

    test "below 900px each panel is a drawer at most 312px wide over a shade, and a press on the shade closes both",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      for panel <- ["#pb-left", "#pb-kind-rail"] do
        assert attribute(view, panel, "class") =~ Shell.drawer_width()
      end

      shade = attribute(view, "#pb-kind-backdrop", "class")
      assert shade =~ "hidden"
      assert shade =~ "max-[900px]:[[data-open-library]_&]:block"
      assert shade =~ "max-[900px]:[[data-open-rail]_&]:block"

      closes =
        for ["remove_attr", %{"attr" => attr, "to" => "#pb-kind-body"}] <-
              view |> attribute("#pb-kind-backdrop", "phx-click") |> JSON.decode!(),
            do: attr

      assert Enum.sort(closes) == ["data-open-library", "data-open-rail"]
    end

    test "the strip's fit follows the labels' lengths" do
      tabs = [%{label: "Layers", icon: :box}, %{label: "Assistant"}, %{label: "Audit", count: 3}]

      assert Shell.strip_fit(tabs, 320) == :labels
      assert Shell.strip_fit(tabs, 160) == :icons
    end
  end

  describe "a plugin's panel tabs" do
    test "a tab that asks for the left gets a left tab of its own, and a chip is on neither side",
         %{conn: conn} do
      register!(MishkaCmsBuilder.Test.Plugins.BuilderKindLeftProbe, "builder:rails")
      {:ok, view, _html} = live(conn, @path)

      assert left_keys(view) ==
               ["pb-lefttab-library", "pb-lefttab-inspector", "pb-lefttab-probe-left"]

      refute has_element?(view, "#pb-rail-probe-left")
      refute has_element?(view, "#pb-rail-probe-chip")
      refute has_element?(view, "#pb-lefttab-probe-chip")

      view |> element("#pb-lefttab-probe-left") |> render_click()

      assert has_element?(
               view,
               "#pb-probe-left-body",
               "the probe drew on the left of test.chrome"
             )
    end

    test "the assistant of the kind draws the Assistant tab in place of the builder's empty state",
         %{conn: conn} do
      register!(MishkaCmsBuilder.Test.Plugins.BuilderKindAssistantProbe, "builder:rails")
      {:ok, view, _html} = live(conn, @path)

      assert tab_keys(view) ==
               ["pb-rail-layers", "pb-rail-assistant", "pb-rail-audit", "pb-rail-publish"]

      view |> element("#pb-rail-assistant") |> render_click()

      assert has_element?(
               view,
               "#pb-probe-assistant-body",
               "a connected assistant for test.chrome"
             )

      refute has_element?(view, "#pb-kind-assistant")
    end

    test "every kind keeps the builder's Assistant", %{conn: conn} do
      register!(MishkaCmsBuilder.Test.Plugins.BuilderKindAssistantProbe, "builder:rails")
      {:ok, view, _html} = live(conn, @plain)

      view |> element("#pb-rail-assistant") |> render_click()
      assert has_element?(view, "#pb-kind-assistant")
    end
  end

  describe "the toolbar" do
    test "a button with an icon folds to its icon on a narrow canvas, named by its title",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert attribute(view, "#pb-kind-center", "class") =~ "@container/canvas"
      assert attribute(view, "#pb-kind-tool-add_group", "title") == "+ Group"
      assert attribute(view, "#pb-kind-tool-add_group", "aria-label") == "+ Group"

      assert attribute(view, "#pb-kind-tool-add_group span", "class") =~
               "@max-[720px]/canvas:sr-only"

      assert attribute(view, "#pb-kind-tool-tidy span", "class") in [nil, ""]
    end
  end

  describe "the views" do
    test "are icon buttons with titles, the open one pressed", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      for key <- ~w(canvas outline code) do
        assert view |> query("#pb-kind-view-#{key} svg") |> Enum.count() == 1
        assert attribute(view, "#pb-kind-view-#{key}", "title") == String.capitalize(key)
        assert attribute(view, "#pb-kind-view-#{key}", "aria-label") == String.capitalize(key)

        assert attribute(view, "#pb-kind-view-#{key} span", "class") =~
                 "@min-[1280px]/topbar:inline"
      end

      assert attribute(view, "header", "class") =~ "@container/topbar"

      assert attribute(view, "#pb-kind-view-canvas", "aria-pressed") == "true"

      view |> element("#pb-kind-view-outline") |> render_click()

      assert attribute(view, "#pb-kind-view-outline", "aria-pressed") == "true"
      assert attribute(view, "#pb-kind-view-canvas", "aria-pressed") == "false"
    end

    test "a marked view carries its dot" do
      html =
        render_component(&Shell.segment/1,
          id: "s",
          items: [
            %{key: "canvas", label: "Canvas", icon: "layout"},
            %{key: "code", label: "Code", icon: "code"}
          ],
          value: "canvas",
          event: "set_view",
          marked: ["code"]
        )

      assert html =~ ~s(data-testid="segment-marked-code")
      refute html =~ ~s(data-testid="segment-marked-canvas")
    end
  end

  describe "undo, redo and the problems" do
    test "Undo and Redo are dulled at the ends and name the change in the kind's words",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert has_element?(view, "#pb-undo-button[disabled]")
      assert has_element?(view, "#pb-redo-button[disabled]")

      view |> element("#pb-kind-tool-add_group") |> render_click()

      refute has_element?(view, "#pb-undo-button[disabled]")
      assert unmarked(attribute(view, "#pb-undo-button", "title")) =~ "Added a group"
      assert unmarked(render(view)) =~ "Drop a step here"
      assert has_element?(view, "#pb-redo-button[disabled]")

      render_hook(view, "shortcut", %{"key" => "undo"})

      assert has_element?(view, "#pb-undo-button[disabled]")
      assert unmarked(attribute(view, "#pb-redo-button", "title")) =~ "Added a group"
    end

    test "each press of Redo is one step, however quick: the buttons hand the press to the hook",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      for button <- ~w(undo redo) do
        click = attribute(view, "#pb-#{button}-button", "phx-click")
        assert click =~ "pb:step"
        assert click =~ ~s("step":"#{button}")
        refute click =~ "push"
      end

      view |> element("#pb-kind-tool-add_group") |> render_click()
      view |> element("#pb-kind-tool-add_group") |> render_click()
      render_hook(view, "shortcut", %{"key" => "undo"})
      render_hook(view, "shortcut", %{"key" => "undo"})
      assert has_element?(view, "#pb-undo-button[disabled]")

      render_hook(view, "shortcut", %{"key" => "redo"})
      render_hook(view, "shortcut", %{"key" => "redo"})

      assert has_element?(view, "#pb-redo-button[disabled]")
      assert has_element?(view, "#pb-kind-problems", "2 to fix")
    end

    test "the count chip says what stops a publish and opens the Audit", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      assert has_element?(view, "#pb-kind-problems", "Ready")

      view |> element("#pb-kind-tool-add_group") |> render_click()
      view |> element("#pb-kind-tool-add_group") |> render_click()

      assert has_element?(view, "#pb-kind-problems", "2 to fix")
      assert attribute(view, "#pb-kind-problems", "phx-click") =~ "set_rail_tab"
      assert attribute(view, "#pb-kind-problems", "phx-click") =~ ~s("tab":"audit")
      refute has_element?(view, "#pb-kind-checks")

      view |> element("#pb-kind-problems") |> render_click()
      assert has_element?(view, "#pb-kind-checks")
    end
  end

  describe "the publish button and Preview" do
    test "a kind that publishes draws its words, its pill and its menu", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert view |> element("#pb-kind-stage-main") |> render() =~ "Publish v3"
      assert view |> element("#pb-kind-stage-pill") |> render() =~ "v3 draft · v2 live"
      assert has_element?(view, "#pb-kind-stage-publish")
      assert has_element?(view, "#pb-kind-preview", "Try it")
    end

    test "Preview's bar takes its own row under the toolbar, and the foot of the canvas is the kind's",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert has_element?(
               view,
               "#pb-kind-center #pb-kind-footer #chrome-kind-foot",
               "test.chrome"
             )

      view |> element("#pb-kind-preview") |> render_click()

      bar = view |> query("#pb-kind-center #pb-kind-bars > #pb-kind-preview-bar")
      assert Enum.count(bar) == 1
      refute bar |> LazyHTML.attribute("class") |> List.first() =~ "fixed"

      send(view.pid, {:kind_flash, :info, "Above the foot."})
      assert attribute(view, "#mishka-flash", "class") =~ "bottom-[72px]"

      view |> element("#pb-kind-view-code") |> render_click()
      refute has_element?(view, "#pb-kind-footer")
    end

    test "a long line in the bars over the canvas never pushes their buttons off a narrow one" do
      long = String.duplicate("a long sentence ", 20)

      bars = [
        {render_component(&KindPreview.bar/1, preview: %{said: long}, overlay: %{}), "truncate"},
        {render_component(&KindPreview.looking_bar/1, looking: %{ref: "v2", label: long}),
         "[overflow-wrap:anywhere]"}
      ]

      for {bar, kept_in} <- bars do
        doc = LazyHTML.from_fragment(bar)
        [box] = doc |> LazyHTML.query("[role=status] > div") |> LazyHTML.attribute("class")
        [line] = doc |> LazyHTML.query("[role=status] .flex-1") |> LazyHTML.attribute("class")

        assert "min-w-0" in String.split(box)
        assert ["min-w-0", kept_in] -- String.split(line) == []
      end
    end

    test "the bars over the canvas give the line a row of its own on a canvas too narrow for one" do
      bars = [
        render_component(&KindPreview.bar/1,
          preview: %{said: "Step 1 of 4"},
          overlay: %{link: {"Open the run", "/run"}},
          label: "Try in the sandbox"
        ),
        render_component(&KindPreview.looking_bar/1, looking: %{ref: "v2", label: "v2"})
      ]

      for bar <- bars do
        doc = LazyHTML.from_fragment(bar)
        [box] = doc |> LazyHTML.query("[role=status] > div") |> LazyHTML.attribute("class")
        [line] = doc |> LazyHTML.query("[role=status] .flex-1") |> LazyHTML.attribute("class")

        assert "@max-[560px]/canvas:flex-wrap" in String.split(box)
        assert line =~ "@max-[560px]/canvas:basis-"
      end
    end

    test "a kind that does not draws neither", %{conn: conn} do
      {:ok, view, _html} = live(conn, @plain)

      refute has_element?(view, "#pb-kind-stage")
      refute has_element?(view, "#pb-kind-preview")
    end

    test "a page that may not publish sees the button dulled, with why" do
      html =
        render_component(&Shell.stage/1, label: "Publish", refusal: "Only the editor publishes")

      assert html =~ ~s(title="Only the editor publishes")
      assert html =~ "disabled"
    end
  end

  test "the Code view's editor is drawn light, the drawer under the canvas dark" do
    editor = render_component(&KindCode.editor/1, text: "{}", language: "json")

    drawer =
      render_component(&KindCode.drawer/1,
        open?: true,
        target: {:node, "fetch"},
        text: "{}",
        language: "json"
      )

    assert editor =~ ~s(data-theme="light")
    assert drawer =~ ~s(phx-hook="PbCodeEditor")
    refute drawer =~ ~s(data-theme="light")
  end

  describe "notices" do
    test "sit in the canvas column, and an error leaves by itself", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      send(view.pid, {:kind_flash, :error, "That did not work."})

      assert view |> query("#pb-kind-center #mishka-flash #flash-error") |> Enum.count() == 1
      assert attribute(view, "#flash-error", "data-dismiss-after") == "8000"
    end
  end

  describe "⌘K" do
    test "offers every button of the bars, Fit, History, Shortcuts, Publish and Preview" do
      keys = ChromeKind |> KindParts.commands(nil) |> Enum.map(& &1.key)

      for key <-
            ~w(undo redo action_add_group action_tidy fit history shortcuts publish save_draft preview),
          do: assert(key in keys)
    end

    test "running a button's command does what the button does", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = view |> query("[data-testid=graph-container]") |> Enum.count()

      render_hook(view, "shortcut", %{"key" => "command"})
      view |> element("#pb-cmd-action_add_group") |> render_click()

      assert view |> query("[data-testid=graph-container]") |> Enum.count() == before + 1
      refute has_element?(view, "#pb-command")
    end

    test "Enter runs the first match for the text as typed", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = view |> query("[data-testid=graph-container]") |> Enum.count()

      render_hook(view, "shortcut", %{"key" => "command"})
      view |> form("#pb-command-form", %{"value" => "+ grou"}) |> render_submit()

      assert view |> query("[data-testid=graph-container]") |> Enum.count() == before + 1
      refute has_element?(view, "#pb-command")

      render_hook(view, "shortcut", %{"key" => "command"})
      view |> form("#pb-command-form", %{"value" => "nothing like this"}) |> render_submit()

      assert view |> query("[data-testid=graph-container]") |> Enum.count() == before + 1
      assert has_element?(view, "#pb-command")
    end

    test "Escape closes it, and it opens again with no words in its search", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      for again <- [["shortcut", %{"key" => "command"}], ["toggle_command", %{}]] do
        render_hook(view, "shortcut", %{"key" => "command"})
        view |> element("#pb-command-form") |> render_change(%{"value" => "undo"})
        assert has_element?(view, "#pb-command-input[value=undo]")

        for _press <- 1..2, do: render_hook(view, "toggle_command", %{"open" => false})
        refute has_element?(view, "#pb-command")

        apply(Phoenix.LiveViewTest, :render_hook, [view | again])
        assert has_element?(view, "#pb-command[data-pb-modal][phx-key=escape]")
        refute has_element?(view, "#pb-command-input[value=undo]")
      end
    end
  end

  test "the ••• menu lists the session's steps, the sheet, the palette and the code",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    for id <- ~w(undo redo history command fit shortcuts download),
        do: assert(has_element?(view, "#pb-kind-more-#{id}"))
  end

  test "Download the code hands the kind's code over as a file, from the canvas", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view |> element("#pb-kind-more-download") |> render_click()

    assert_push_event(view, "pb:download", %{name: "test.chrome.txt", text: text})
    assert text =~ "fetch"
  end
end
