# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindDraggingTest do
  @moduledoc """
  A container dragged on the graph canvas, on `MishkaCmsBuilder.Dev.GraphDemo`: on release
  `graph_place` answers whether the server took the move, so the hook can put the card back.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Dev.GraphDemo
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Graph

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

  test "a place the server takes is answered ok", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view
    |> element("#pb-graph")
    |> render_hook("graph_place", %{"id" => "done", "x" => 700, "y" => 600})

    assert_reply(view, %{ok: true})
    assert view |> has_element?("#pb-graph-container-done[data-x='700'][data-y='600']")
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

  test "a page that only watches is answered not ok, and says another tab is editing",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    :sys.replace_state(view.pid, fn state -> put_in(state.socket.assigns.hold.mine?, false) end)

    view
    |> element("#pb-graph")
    |> render_hook("graph_place", %{"id" => "done", "x" => 700, "y" => 600})

    assert_reply(view, %{ok: false})
    refute Graph.get(session().document, "done").x == 700
  end
end
