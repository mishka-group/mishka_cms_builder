# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindChromeTest do
  @moduledoc """
  The chrome an editor kind is drawn in (`MishkaCmsBuilderWeb.Live.KindChrome`), on
  `MishkaCmsBuilder.Test.ChromeKind`: the rail's tabs that follow the selection are one tab named
  after what is chosen, a tab without an icon draws none, and the strip shows icons alone when the
  labels do not fit; the views are one icon segment; Undo and Redo, the problems dot, the publish
  button and Preview; notices in the canvas column; ⌘K runs the bars' buttons.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Dev.GraphDemo
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Test.ChromeKind
  alias MishkaCmsBuilderWeb.Live.KindChrome
  alias MishkaCmsBuilderWeb.Live.KindCode
  alias MishkaCmsBuilderWeb.Live.KindParts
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

  describe "the rail's tabs" do
    test "with nothing chosen, one tab stands for the selection: the kind's own", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert tab_keys(view) == ["pb-rail-record", "pb-rail-publish", "pb-rail-checks"]
      assert attribute(view, "#pb-rail-record", "aria-selected") == "true"
      assert has_element?(view, "#chrome-kind-body")
    end

    test "choosing a node, a container and an edge names that one tab Step, Group, Pipe",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      for {type, id, tab} <-
            [{"node", "fetch", "step"}, {"container", "work", "group"}] ++
              [{"edge", "p1", "pipe"}] do
        render_click(view, "select", %{"type" => type, "id" => id})

        assert tab_keys(view) == ["pb-rail-#{tab}", "pb-rail-publish", "pb-rail-checks"]
        assert attribute(view, "#pb-rail-#{tab}", "aria-selected") == "true"
      end

      render_click(view, "select", %{})
      assert tab_keys(view) == ["pb-rail-record", "pb-rail-publish", "pb-rail-checks"]
    end

    test "a tab with an icon draws it, one without draws none", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert view |> query("#pb-rail-record svg") |> Enum.count() == 1
      assert view |> query("#pb-rail-publish svg") |> Enum.count() == 0
    end

    test "Checks counts the findings", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      refute has_element?(view, "[data-testid=rail-tab-count-checks]")

      view |> element("#pb-kind-tool-add_group") |> render_click()
      view |> element("#pb-rail-checks") |> render_click()
      findings = view |> query("[data-testid=kind-finding]") |> Enum.count()

      assert findings == 1

      assert view
             |> query("[data-testid=rail-tab-count-checks]")
             |> LazyHTML.text()
             |> String.trim() ==
               "1"
    end

    test "too narrow for the labels, the strip shows the icons, each tab named by its title",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      assert attribute(view, "#pb-kind-rail-tabs", "data-fit") == "labels"

      render_hook(view, "resize", %{"value" => 260})
      assert attribute(view, "#pb-kind-rail-tabs", "data-fit") == "icons"

      for id <- tab_keys(view) do
        assert attribute(view, "##{id}", "title") not in [nil, ""]
      end

      render_hook(view, "resize", %{"value" => 560})
      assert attribute(view, "#pb-kind-rail-tabs", "data-fit") == "labels"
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
      assert attribute(view, "#pb-grip-kind-rail", "aria-valuenow") == "320"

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

    test "the kept copy is handed back from an empty element of its own, not the page's root",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert attribute(view, "#pb-kind-clip", "phx-hook") == "PbClip"
      assert view |> query("#pb-kind-clip > *") |> Enum.count() == 0
      assert attribute(view, "#pb-root", "phx-hook") == "PbShortcuts"
    end

    test "the left panel folds into its strip and opens again, and the choice is kept",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = view |> query("#pb-kind-body > *") |> Enum.count()
      assert attribute(view, "#pb-kind-library-rail", "class") =~ "hidden"
      refute attribute(view, "#pb-kind-library-rail", "class") =~ ~r/(^|\s)flex(\s|$)/

      view |> element("#pb-kind-library-collapse") |> render_click()

      assert attribute(view, "#pb-kind-library-rail", "class") =~ ~r/(^|\s)flex(\s|$)/
      assert attribute(view, "#pb-kind-library", "class") =~ "min-[900px]:hidden"
      assert view |> query("#pb-kind-body > *") |> Enum.count() == before
      assert_push_event(view, "pb:panes", %{left_hidden: true})

      view |> element("#pb-kind-library-rail") |> render_click()
      refute attribute(view, "#pb-kind-library-rail", "class") =~ ~r/(^|\s)flex(\s|$)/
      assert_push_event(view, "pb:panes", %{left_hidden: false})

      {:ok, again, _html} = live(conn, @path)
      render_hook(again, "panes", %{"left_hidden" => true})
      assert attribute(again, "#pb-kind-library-rail", "class") =~ ~r/(^|\s)flex(\s|$)/
    end

    test "the strip's fit follows the labels' lengths" do
      tabs = [%{label: "Workflow", icon: :box}, %{label: "Publish"}, %{label: "Checks", count: 3}]

      assert Shell.strip_fit(tabs, 320) == :labels
      assert Shell.strip_fit(tabs, 200) == :icons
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
      assert attribute(view, "#pb-undo-button", "title") =~ "Added a group"
      assert render(view) =~ "Drop a step here"
      assert has_element?(view, "#pb-redo-button[disabled]")

      render_hook(view, "shortcut", %{"key" => "undo"})

      assert has_element?(view, "#pb-undo-button[disabled]")
      assert attribute(view, "#pb-redo-button", "title") =~ "Added a group"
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
      assert view |> query("#pb-kind-problems-dot") |> LazyHTML.text() |> String.trim() == "2"
    end

    test "the dot counts what stops a publish and opens Checks", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      refute has_element?(view, "#pb-kind-problems-dot")

      view |> element("#pb-kind-tool-add_group") |> render_click()
      view |> element("#pb-kind-tool-add_group") |> render_click()

      assert view |> query("#pb-kind-problems-dot") |> LazyHTML.text() |> String.trim() == "2"
      refute has_element?(view, "#pb-kind-checks")

      view |> element("#pb-kind-problems-dot") |> render_click()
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
  end

  describe "the left panel" do
    test "offers Layers beside the library and draws the tree on it" do
      assigns = [
        kind: ChromeKind,
        canvas: MishkaCmsBuilderWeb.Live.GraphCanvas,
        palette: [{"steps", "Steps", []}],
        tab: "steps"
      ]

      library = render_component(&KindChrome.left_panel/1, assigns)
      layers = render_component(&KindChrome.left_panel/1, [{:left_tab, "layers"} | assigns])

      assert library =~ ~s(id="pb-kind-left-layers")
      assert library =~ ~s(id="pb-kind-library-body")
      refute library =~ ~s(id="pb-kind-layers")
      assert layers =~ ~s(id="pb-kind-layers")
      refute layers =~ ~s(id="pb-kind-library-body")
    end
  end

  test "the Layers tab draws the document's rows and is kept in the address", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    view |> element("#pb-kind-left-layers") |> render_click()

    assert has_element?(view, "#pb-kind-layers [data-testid=kind-tree-row]")
    assert has_element?(view, "#pb-kind-layers [data-testid=kind-tree-filter]")
    refute has_element?(view, "#pb-kind-library-body")

    {:ok, again, _html} = live(conn, @path <> "?left=layers")
    assert has_element?(again, "#pb-kind-left-layers[aria-selected=true]")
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
