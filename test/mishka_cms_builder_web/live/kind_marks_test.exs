# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindMarksTest do
  @moduledoc """
  A kind's marks (`marks/2`), on `MishkaCmsBuilder.Test.MarkKind`: drawn on the node and the
  container they name, following every change of the document (a delete, undo, redo, another
  page's change), asked again only when the document changed, and never drawn for a kind without
  them. A mark about another part takes the reader there: its chip, or its row in a chip's list,
  chooses that part and scrolls it into view.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Dev.GraphDemo
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Test.MarkKind

  @path "/admin/dashboard/runtime/builder/test.marks/demo"

  defp register!(plugin) do
    {:ok, _} =
      Event.write(%{
        name: plugin,
        event: "builder:kinds",
        extension: :mishka_installer,
        status: :started
      })

    :ok = EventHandler.do_compile("builder:kinds", :start, false)
    on_exit(fn -> Event.unregister(:name, plugin, false) end)
  end

  setup do
    register!(MarkKind.Plugin)
    register!(GraphDemo.Kinds)

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    :ok
  end

  defp marked?(view) do
    has_element?(view, "#pb-graph-marks-fetch[data-testid=node-mark]", "start joins here") and
      has_element?(view, "#pb-graph-marks-work[data-testid=container-mark]", "Lines meet")
  end

  # Each `marks/2` call the page made so far: the page sends its message before it answers the
  # press that caused it, so the mailbox already holds it.
  defp asked do
    receive do
      :marks_asked -> 1 + asked()
    after
      0 -> 0
    end
  end

  defp session_token(view), do: live_assigns(view).session.token

  test "the step where two lines meet is marked, and the mark follows a delete, undo and redo",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    assert marked?(view)
    refute has_element?(view, "#pb-graph-marks-save")
    refute has_element?(view, "#pb-graph-marks-check")

    view |> element("#pb-graph-edge-hit-p4") |> render_click()
    render_hook(view, "shortcut", %{"key" => "delete"})
    refute marked?(view)
    refute has_element?(view, "[data-testid=node-mark]")

    render_hook(view, "shortcut", %{"key" => "undo"})
    assert marked?(view)

    render_hook(view, "shortcut", %{"key" => "redo"})
    refute marked?(view)
  end

  test "another page's change moves the mark", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    {:ok, _session} =
      DocumentSession.apply_op(session_token(view), %{"kind" => "remove_edge", "id" => "p1"})

    refute marked?(view)

    {:ok, _session} =
      DocumentSession.apply_op(session_token(view), %{
        "kind" => "add_edge",
        "item" => %{"id" => "p5", "from" => "start", "to" => "done"}
      })

    {:ok, _session} =
      DocumentSession.apply_op(session_token(view), %{
        "kind" => "add_edge",
        "item" => %{"id" => "p6", "from" => "check", "to" => "done"}
      })

    assert has_element?(view, "#pb-graph-container-done #pb-graph-marks-done")
    assert has_element?(view, "#pb-graph-container-done #pb-graph-marks-end[data-marks=\"3\"]")
    refute has_element?(view, "#pb-graph-marks-work")
  end

  test "one mark is one chip on the card's edge, outside the header and its text", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    chip = "#pb-graph-container-work > #pb-graph-marks-work[data-marks=\"1\"]"
    assert has_element?(view, chip, "Lines meet")
    refute has_element?(view, chip <> " button"), "one mark has nothing to open"
    refute has_element?(view, "#pb-graph-container-head-work [data-testid=container-mark]")
    assert has_element?(view, "#pb-graph-container-head-work", "Do the work")
  end

  test "several marks on one step are one chip whose list names each", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    chip = "#pb-graph-container-work > #pb-graph-marks-fetch[data-marks=\"2\"]"

    chips =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#pb-graph-container-work [data-testid=node-mark]")

    assert Enum.count(chips) == 1

    assert has_text?(view, chip <> " button[aria-expanded=false]", "+1")

    assert has_attribute?(
             view,
             chip <> " button[aria-expanded=false]",
             "aria-label",
             "2 marks: start joins here; check joins here"
           )

    assert has_text?(
             view,
             chip <> " #pb-graph-marks-fetch-list [data-mark]",
             "start joins here"
           )

    assert has_text?(
             view,
             chip <> " #pb-graph-marks-fetch-list [data-mark]",
             "check joins here"
           )

    # The step's own text stays in the node, which holds no mark and is not moved by one.
    assert has_text?(view, "#pb-graph-node-fetch", "Fetch the order")
    refute has_element?(view, "#pb-graph-node-fetch [data-testid=node-mark]")
    refute has_text?(view, "#pb-graph-node-fetch", "joins here")
  end

  test "a mark about another part is a chip that chooses that part and scrolls it into view",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    chip = "#pb-graph-marks-mail[data-testid=node-mark][data-marks=\"1\"]"
    assert has_text?(view, chip <> "[data-mark-target=fetch]", "Loops back to fetch")
    assert unmarked(attribute(view, chip, "aria-label")) == "Loops back to fetch: go to it"
    refute unmarked(attribute(view, chip, "class")) =~ "pointer-events-none"
    refute has_element?(view, "#pb-graph-node-fetch[data-selected]")

    assert [["push", %{"event" => "graph_goto", "value" => %{"id" => "fetch"}}]] =
             ops(view, chip, "phx-click")

    view |> element(chip) |> render_click()

    assert has_element?(view, "#pb-graph-node-fetch[data-selected]")
    assert_push_event(view, "pb:graph-reveal", %{selected: true})
  end

  test "a row of a chip's list that names a part takes the reader there and shuts the list",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    row = "#pb-graph-marks-fetch-list [data-mark] button[data-mark-target=start]"
    assert has_text?(view, row, "start joins here")
    assert unmarked(attribute(view, row, "aria-label")) == "start joins here: go to it"

    assert [["push", %{"event" => "graph_goto"}], ["exec", %{"attr" => "data-close"}]] =
             ops(view, row, "phx-click")

    assert ["remove_attr", %{"to" => "#pb-graph-marks-fetch", "attr" => "data-open"}] in ops(
             view,
             row,
             "data-close"
           )

    view |> element(row) |> render_click()
    assert has_element?(view, "#pb-graph-container-start[data-selected]")
    assert_push_event(view, "pb:graph-reveal", %{selected: true})

    view
    |> element("#pb-graph-marks-fetch-list [data-mark] button[data-mark-target=check]")
    |> render_click()

    assert has_element?(view, "#pb-graph-container-check[data-selected]")
    refute has_element?(view, "#pb-graph-container-start[data-selected]")
  end

  test "a mark with no target stays words, and a target that names no part does nothing",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    assert attribute(view, "#pb-graph-marks-work", "class") =~ "pointer-events-none"
    refute has_element?(view, "#pb-graph-marks-work[data-mark-target]")

    view |> element("#pb-graph-node-save") |> render_click()
    view |> element("#pb-graph") |> render_hook("graph_goto", %{"id" => "nowhere"})
    assert has_element?(view, "#pb-graph-node-save[data-selected]")
  end

  test "a chip is raised above the pipes, ports and buttons while its list is shown", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, @path)

    classes = attribute(view, "#pb-graph-marks-fetch", "class")
    assert classes =~ "z-[13]"

    for shown <- ["hover:z-30", "focus-within:z-30", "data-[open]:z-30"] do
      assert classes =~ shown, "a shown list sits above the stage's layers (#{shown})"
    end
  end

  test "a line is lit end to end, trunk and branches, while it is hovered or chosen, under its colour",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    hit = "#pb-graph-edge-hit-p4"

    assert attribute(view, hit, "class") =~ "hover:[stroke:"
    refute attribute(view, hit, "class") =~ ~r/(^|\s)\[stroke:/
    refute has_element?(view, "[data-edge-halo]")

    view |> element(hit) |> render_click()

    assert attribute(view, "#pb-graph-edge-halo-p4", "d") ==
             attribute(view, "#pb-graph-edge-p4", "d")

    refute has_element?(view, "#pb-graph-edge-halo-p1"), "only the chosen line stays lit"

    paths =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#pb-graph-edges > path")
      |> Enum.map(&(&1 |> LazyHTML.attribute("id") |> List.first()))

    halo = Enum.find_index(paths, &(&1 == "pb-graph-edge-halo-p4"))
    line = Enum.find_index(paths, &(&1 == "pb-graph-edge-p4"))
    assert halo < line, "the glow is drawn before the line, so the line's colour shows on it"
  end

  test "Escape shuts a chip's shown list over hover and focus and gives the focus back to the chip",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    chip = "#pb-graph-marks-fetch"
    shown = "#pb-graph-marks-fetch:is([data-open], :hover, :focus-within)"

    escape = ops(view, chip, "phx-window-keydown")

    assert ["set_attr", %{"to" => ^shown, "attr" => ["data-shut", "true"]}] = hd(escape),
           "the list is shut before the pin goes, so hover and focus no longer show it"

    assert ["focus", %{"to" => "#pb-graph-marks-fetch[data-open] [data-marks-chip]"}] in escape
    assert ["remove_attr", %{"to" => chip, "attr" => "data-open"}] in escape

    assert view |> attribute("#pb-graph-marks-fetch-list", "class") =~
             "group-data-[shut]/marks:hidden"

    reopen = ["remove_attr", %{"to" => chip, "attr" => "data-shut"}]
    assert reopen in ops(view, chip <> " [data-marks-chip]", "phx-click")
    assert reopen in ops(view, chip <> " [data-marks-chip]", "phx-blur")
    assert reopen in ops(view, chip, "phx-click-away")
  end

  defp attribute(view, selector, name),
    do:
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query(selector)
      |> LazyHTML.attribute(name)
      |> List.first()

  defp ops(view, selector, name), do: view |> attribute(selector, name) |> JSON.decode!()

  test "marks are asked again only when the document changed", %{conn: conn} do
    Process.register(self(), MarkKind.Document.waiter())
    {:ok, view, _html} = live(conn, @path)
    assert asked() > 0

    view |> element("#pb-graph-node-save") |> render_click()
    view |> element("#pb-graph") |> render_hook("graph_zoom", %{"step" => "1"})
    render_hook(view, "set_rail_tab", %{"tab" => "layers"})
    assert asked() == 0

    view |> element("#pb-graph-edge-hit-p4") |> render_click()
    assert asked() == 0

    render_hook(view, "shortcut", %{"key" => "delete"})
    assert asked() > 0
  end

  test "the outline marks the same rows", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path <> "?view=outline")

    assert has_element?(
             view,
             "#pb-outline-node-fetch [data-testid=node-mark][data-marks=\"2\"]",
             "start joins here"
           )

    assert has_element?(view, "#pb-outline-node-fetch [data-testid=node-mark] .sr-only", "check")

    assert has_element?(
             view,
             "#pb-outline-container-work [data-testid=container-mark]",
             "Lines meet"
           )

    refute has_element?(view, "#pb-outline-node-save [data-testid=node-mark]")
  end

  test "a kind without marks/2 draws none", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/admin/dashboard/runtime/builder/builder.graph_demo/demo")

    assert has_element?(view, "#pb-graph-node-fetch")
    refute has_element?(view, "[data-testid=node-mark]")
    refute has_element?(view, "[data-testid=container-mark]")
  end
end
