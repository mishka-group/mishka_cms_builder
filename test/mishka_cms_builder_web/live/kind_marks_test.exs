# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindMarksTest do
  @moduledoc """
  A kind's marks (`marks/2`), on `MishkaCmsBuilder.Test.MarkKind`: drawn on the node and the
  container they name, following every change of the document (a delete, undo, redo, another
  page's change), asked again only when the document changed, and never drawn for a kind without
  them.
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
    has_element?(view, "#pb-graph-node-fetch [data-testid=node-mark]", "Lines meet") and
      has_element?(view, "#pb-graph-container-work [data-testid=container-mark]", "Lines meet")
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
    refute has_element?(view, "#pb-graph-node-save [data-testid=node-mark]")
    refute has_element?(view, "#pb-graph-container-check [data-testid=container-mark]")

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

    assert has_element?(view, "#pb-graph-container-done [data-testid=container-mark]")
    assert has_element?(view, "#pb-graph-node-end [data-testid=node-mark]")
    refute has_element?(view, "#pb-graph-container-work [data-testid=container-mark]")
  end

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

    assert has_element?(view, "#pb-outline-node-fetch [data-testid=node-mark]", "Lines meet")
    assert has_element?(view, "#pb-outline-container-work [data-testid=container-mark]")
    refute has_element?(view, "#pb-outline-node-save [data-testid=node-mark]")
  end

  test "a kind without marks/2 draws none", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/admin/dashboard/runtime/builder/builder.graph_demo/demo")

    assert has_element?(view, "#pb-graph-node-fetch")
    refute has_element?(view, "[data-testid=node-mark]")
    refute has_element?(view, "[data-testid=container-mark]")
  end
end
