# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindConnectingTest do
  @moduledoc """
  A line dragged from a port on a kind that answers `new_edge/4` itself
  (`MishkaCmsBuilder.Test.LineKind`): an `{:ok, edge}` answer is the edge, a `{:window, module}`
  answer opens the kind's window on the line's two ends and makes nothing, and an error is said.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Test.LineKind

  setup do
    plugin = LineKind.Plugin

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

  defp edges(_view) do
    [token] =
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, %DocumentSession{}}, DocumentSession.fetch(token)),
          do: token

    {:ok, session} = DocumentSession.fetch(token)
    Enum.map(session.document.edges, &{&1.from, &1.to, &1.tone})
  end

  defp line(view, from, to) do
    view
    |> element("#pb-graph")
    |> render_hook("graph_connect", %{"from" => from, "to" => to})
  end

  describe "edges between containers" do
    @path "/admin/dashboard/runtime/builder/test.lines/demo"

    test "a line the kind answers with a window opens it on the line's two ends, making nothing",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = edges(view)

      line(view, "start", "done")

      assert has_element?(view, "#pb-kind-window [data-from=start][data-to=done]")
      assert edges(view) == before
    end

    test "a line the kind answers with an edge makes that edge", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      line(view, "start", "check")

      assert_reply(view, %{ok: true})
      assert {"start", "check", :ok} in edges(view)
      refute has_element?(view, "#pb-kind-window")
    end

    test "a line drawn by hand is chosen and its menu opened at once", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      line(view, "start", "check")

      assert_push_event(view, "pb:graph-line-menu", %{id: id})
      assert has_element?(view, "#pb-graph-edge-hit-#{id}[aria-pressed=true][aria-haspopup=menu]")
    end

    test "a line the kind refuses is said, and makes nothing", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = edges(view)

      line(view, "start", "start")

      assert_reply(view, %{ok: false})
      assert flashes(view) =~ "A line goes to another card."
      assert edges(view) == before
    end
  end

  test "a kind's hint, answered with its document, is drawn on the toolbar's line", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/admin/dashboard/runtime/builder/test.lines/demo")
    assert has_element?(view, "#pb-kind-toolbar-hint", "Drag a card by its title.")

    {:ok, demo, _html} = live(conn, "/admin/dashboard/runtime/builder/test.node_lines/demo")
    assert has_element?(demo, "#pb-kind-toolbar-hint")
  end

  describe "nesting by a held drag" do
    test "the canvas is told which containers a dragged one may go into", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/admin/dashboard/runtime/builder/test.lines/demo")

      view |> element("#pb-graph") |> render_hook("graph_nest_targets", %{"id" => "start"})

      assert_reply(view, %{targets: targets})
      assert Enum.sort(targets) == ["check", "work"]
    end
  end

  describe "edges between nodes (edges_join :nodes)" do
    @nodes "/admin/dashboard/runtime/builder/test.node_lines/demo"

    test "the ports sit on the nodes, not on the containers", %{conn: conn} do
      {:ok, view, _html} = live(conn, @nodes)

      assert has_element?(view, "[data-port][data-port-of=fetch]")
      assert has_element?(view, "[data-port][data-port-of=save]")
      refute has_element?(view, "[data-port][data-port-of=work]")
      assert has_element?(view, "#pb-graph-node-fetch[data-end=fetch]")
      refute has_element?(view, "#pb-graph-container-work[data-end]")
    end

    test "a line from a node is offered every other node, and joins two nodes", %{conn: conn} do
      {:ok, view, _html} = live(conn, @nodes)

      view |> element("#pb-graph") |> render_hook("graph_connect_start", %{"from" => "fetch"})
      assert_reply(view, %{targets: targets, refused: refused})
      assert "mail" in targets and "save" in targets
      refute "fetch" in targets
      refute "work" in targets
      assert refused == %{"fetch" => "A line goes to another card."}

      line(view, "fetch", "mail")

      assert_reply(view, %{ok: true})
      assert {"fetch", "mail", :ok} in edges(view)
    end

    test "a step with one line in and one out, deleted, leaves the two joined; undo puts it back",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @nodes)
      line(view, "fetch", "save")
      line(view, "save", "mail")
      before = edges(view)

      view |> element("#pb-graph-node-save") |> render_click()
      render_hook(view, "shortcut", %{"key" => "delete"})

      refute has_element?(view, "#pb-graph-node-save")
      assert {"fetch", "mail", :ok} in edges(view)
      refute Enum.any?(edges(view), fn {from, to, _tone} -> "save" in [from, to] end)

      render_hook(view, "shortcut", %{"key" => "undo"})
      assert has_element?(view, "#pb-graph-node-save")
      assert edges(view) == before
    end

    test "a step with two lines going out, deleted, takes its lines with it", %{conn: conn} do
      {:ok, view, _html} = live(conn, @nodes)
      line(view, "fetch", "save")
      line(view, "save", "mail")
      line(view, "save", "log")

      view |> element("#pb-graph-node-save") |> render_click()
      render_hook(view, "shortcut", %{"key" => "delete"})

      refute has_element?(view, "#pb-graph-node-save")

      refute Enum.any?(edges(view), fn {from, to, _tone} ->
               "fetch" == from or "save" in [from, to]
             end)
    end
  end
end
