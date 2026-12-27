# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindOverlayTest do
  @moduledoc """
  What a kind draws over its document and hands its parts, on `MishkaCmsBuilder.Test.LiveKind`:
  the overlay its `overlay/3` makes of what it hears on its `topics/1`, a `:toggle_overlay` button
  that hides it, the acting user handed to a rail tab, a part's toast, and a library drawn in
  sections and tiles.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Test.LiveKind

  @path "/admin/dashboard/runtime/builder/test.live/demo"

  setup do
    plugin = LiveKind.Plugin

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

  test "a message on the kind's topic is drawn on its node, and the button hides it", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, @path)
    assert view |> has_element?("[data-live=fetch][data-marked=false]")

    Phoenix.PubSub.broadcast(MishkaCmsCore.PubSub, LiveKind.Document.topic(), {:mark, "fetch"})

    assert view |> has_element?("[data-live=fetch][data-marked=true]")
    assert view |> has_element?("#pb-kind-tool-run", "Hide the run")

    view |> element("#pb-kind-tool-run") |> render_click()

    assert view |> has_element?("[data-live=fetch][data-marked=false]")
    assert view |> has_element?("#pb-kind-tool-run", "Show the run")
  end

  test "the Outline draws each row with the kind's own component, overlay and all", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path <> "?view=outline")
    assert view |> has_element?("#pb-outline-node-fetch [data-live=fetch][data-marked=false]")

    Phoenix.PubSub.broadcast(MishkaCmsCore.PubSub, LiveKind.Document.topic(), {:mark, "fetch"})

    assert view |> has_element?("#pb-outline-node-fetch [data-live=fetch][data-marked=true]")
  end

  test "a Layers row is drawn with the kind's node component, its run state following the overlay",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path <> "?left=layers")
    row = "#pb-kind-tree-node-fetch [data-tree-pick]"
    assert view |> has_element?("#{row} [data-live=fetch][data-marked=false]")

    Phoenix.PubSub.broadcast(MishkaCmsCore.PubSub, LiveKind.Document.topic(), {:mark, "fetch"})

    assert view |> has_element?("#{row} [data-live=fetch][data-marked=true]")
    assert view |> has_element?("#pb-graph [data-live=fetch][data-marked=true]")
  end

  test "a kind's part says a sentence as a toast on the builder page", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    send(view.pid, {:kind_flash, :info, "The step is called Fetch now."})

    assert flashes(view) =~ "The step is called Fetch now."
  end

  test "an error leaves after eight seconds, an info after five, and choosing keeps both",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    send(view.pid, {:kind_flash, :error, "That line was refused."})
    send(view.pid, {:kind_flash, :info, "The step is called Fetch now."})

    assert view |> has_element?("#flash-error-close[phx-click]")
    assert view |> has_element?("#flash-error[data-dismiss-after='8000']")
    assert view |> has_element?("#flash-info[data-dismiss-after='5000']")

    view |> element("#pb-graph-node-fetch") |> render_click()

    assert flashes(view) =~ "That line was refused."
    assert flashes(view) =~ "The step is called Fetch now."
  end

  test "a kind's window closes itself once its work is done", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    view |> element("#pb-kind-top-open") |> render_click()
    assert view |> has_element?("#pb-kind-window")

    send(view.pid, :kind_close_window)

    refute view |> has_element?("#pb-kind-window")
  end

  test "a press outside closes a kind's window with nothing to fill in", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    view |> element("#pb-kind-top-open") |> render_click()
    assert view |> has_element?("#pb-kind-window")

    press_outside(view)

    refute view |> has_element?("#pb-kind-window")
  end

  test "Escape closes a kind's window, even with the focus in one of its fields", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    view |> element("#pb-kind-top-open") |> render_click()

    assert view |> has_element?("#pb-kind-window[data-pb-modal]"),
           "the window owns Escape, so the editor's keys stand back while it is open"

    view |> element("#pb-kind-window") |> render_keydown(%{"key" => "Escape"})

    refute view |> has_element?("#pb-kind-window")
  end

  test "reveal/1 asks the calling page to bring a part into view on the canvas", %{conn: conn} do
    assert MishkaCmsBuilderWeb.Live.KindHost.reveal("fetch") == :ok
    assert_received {:kind_reveal, "fetch"}

    {:ok, view, _html} = live(conn, @path)
    send(view.pid, {:kind_reveal, "fetch"})

    assert_push_event(view, "pb:graph-reveal", %{id: "fetch"})
  end

  test "close_window/0 asks the calling page to close its window" do
    assert MishkaCmsBuilderWeb.Live.KindHost.close_window() == :ok
    assert_received :kind_close_window
  end

  test "flash/3 asks the calling page for the toast, with Undo when it says so" do
    assert MishkaCmsBuilderWeb.Live.KindHost.flash(:error, "It stays.") == :ok
    assert_received {:kind_flash, :error, "It stays."}

    assert MishkaCmsBuilderWeb.Live.KindHost.flash(:info, "Removed.", undo: true) == :ok
    assert_received {:kind_flash, :info, "Removed.", :undo}

    open = {"Edit settings", {:select, {:node, "fetch"}}}

    assert MishkaCmsBuilderWeb.Live.KindHost.flash(:info, "Added.", undo: true, action: open) ==
             :ok

    assert_received {:kind_flash, :info, "Added.", :undo, ^open}
  end

  test "a toast's own button chooses what it names and opens the Inspector, then closes",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    open = {"Edit settings", {:inspect, {:node, "fetch"}, "pb-kind-inspector-head"}}

    send(view.pid, {:kind_flash, :info, "Made it a loop.", :undo, open})

    assert view |> element("#flash-info-action") |> render() =~ "Edit settings"
    assert has_element?(view, "#flash-info-undo")

    view |> element("#flash-info-action") |> render_click()

    assert live_assigns(view).session.selection == {:node, "fetch"}
    assert view |> element("[data-focus-to]") |> render() =~ "#pb-kind-inspector-head"
    refute has_element?(view, "#flash-info-action")
    refute flashes(view) =~ "Made it a loop."
  end

  test "a toast's own button that would do anything but choose a part is not offered",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    send(view.pid, {:kind_flash, :info, "Changed.", nil, {"Do it", {:ops, [], "Nothing"}}})
    assert flashes(view) =~ "Changed."
    refute has_element?(view, "#flash-info-action")

    send(view.pid, {:kind_flash, :info, "Chosen.", nil, {"Open", {:select, {:node, "fetch"}}}})
    assert has_element?(view, "#flash-info-action")
    refute has_element?(view, "#flash-info-undo")

    send(view.pid, {:kind_flash, :info, "The step is called Fetch now."})
    refute has_element?(view, "#flash-info-action")
  end

  test "a toast said with Undo steps back as ⌘Z does, and the next toast without it has none",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    send(view.pid, {:kind_flash, :info, "Removed the step.", :undo})

    undo =
      view
      |> render()
      |> LazyHTML.from_document()
      |> LazyHTML.query("#flash-info-undo")
      |> LazyHTML.attribute("phx-click")
      |> hd()
      |> JSON.decode!()

    assert [
             "dispatch",
             %{"event" => "pb:step", "to" => "#pb-root", "detail" => %{"step" => "undo"}}
           ] in undo

    assert ["push", %{"event" => "lv:clear-flash", "value" => %{"key" => "info"}}] in undo

    send(view.pid, {:kind_flash, :info, "The step is called Fetch now."})

    assert flashes(view) =~ "The step is called Fetch now."
    refute view |> has_element?("#flash-info-undo")
  end

  test "the address names what is chosen in the kind's own words", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view |> element("#pb-graph-node-fetch") |> render_click()
    assert_patch(view, @path <> "?step=fetch&view=canvas")

    view |> element("#pb-graph-container-head-check") |> render_click()
    assert_patch(view, @path <> "?group=check&view=canvas")

    {:ok, again, _html} = live(conn, @path <> "?step=save")
    assert again |> has_element?("#pb-graph-node-save.ring-2")
  end

  test "an entry that sets something is made at once when pressed, as one undo step", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, @path)
    entry = "#pb-kind-entry-steps-name_fetch"
    assert view |> has_element?(entry <> "[draggable=false]")
    assert view |> has_element?(entry <> "[data-drag-tip='Press it to name the fetch.']")
    assert view |> has_element?("#pb-graph[data-note-press-only]")

    view |> element(entry) |> render_click()

    assert view |> has_element?("#pb-graph-node-fetch", "Named")
    refute view |> has_element?("#pb-kind-library-picked")

    view |> element("#pb-root") |> render_hook("shortcut", %{"key" => "undo"})
    refute view |> has_element?("#pb-graph-node-fetch", "Named")
  end

  test "an entry that sets something is handed the part the page has chosen", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    render_click(view, "select", %{"type" => "node", "id" => "log"})

    view |> element("#pb-kind-entry-steps-name_fetch") |> render_click()

    assert view |> has_element?("#pb-graph-node-log", "Named")
    refute view |> has_element?("#pb-graph-node-fetch", "Named")
  end

  test "the frame is drawn as the kind says: left panel width, window box, edge colours", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, @path)

    assert view |> has_element?("#pb-left[style*='292px']")
    assert view |> has_element?("#pb-graph-arrow-loop path[fill='#e0a23a']")
    assert view |> has_element?("#pb-graph-arrow-ok path[fill='#1f9d6b']")

    view |> element("#pb-kind-top-open") |> render_click()
    assert view |> has_element?("#pb-kind-window-box[style*='max-width:620px']")
    assert view |> has_element?("#pb-kind-window-box[style*='border-radius:20px']")
  end

  test "on a phone the editor says it needs a larger screen, in the kind's words",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    assert view
           |> has_element?("#pb-kind-narrow.max-\\[560px\\]\\:flex", "Open it on a wide screen.")
  end

  test "a tile's name is never cut short", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    refute view |> has_element?("#pb-kind-entry-steps-http span.truncate")
  end

  test "a rail tab is handed the acting user", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    view |> element("#pb-rail-who") |> render_click()

    assert view
           |> render()
           |> LazyHTML.from_fragment()
           |> LazyHTML.query("#live-rail-user")
           |> LazyHTML.text() =~ ~r/^[0-9a-f-]{36}$/
  end

  test "entries that name a section are drawn under it, as tiles with their own icon", %{
    conn: conn
  } do
    {:ok, view, html} = live(conn, @path)

    assert view |> has_element?("[data-testid=kind-library-section] h3", "Actions")
    assert view |> has_element?("[data-testid=kind-library-section] h3", "Logic")
    assert html =~ ~s(d="M4 4h16")
  end
end
