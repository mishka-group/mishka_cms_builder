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

  defp edges(view) do
    {:ok, session} = DocumentSession.fetch(:sys.get_state(view.pid).socket.assigns.session.token)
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

    test "a line the kind refuses is said, and makes nothing", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      before = edges(view)

      line(view, "start", "start")

      assert_reply(view, %{ok: false})
      assert flashes(view) =~ "A line goes to another card."
      assert edges(view) == before
    end
  end
end
