# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindRoutingTest do
  @moduledoc """
  A kind that names its own router and layout (`MishkaCmsBuilder.Test.RoutedKind`): its lines
  are the ones the graph canvas draws and a drag is answered with, its Tidy up is the one the
  toolbar runs, and a new group lands where it says.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Test.RoutedKind

  @path "/admin/dashboard/runtime/builder/test.routed/demo"

  setup do
    plugin = RoutedKind.Plugin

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

  defp path(view, edge) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#pb-graph-edge-#{edge}")
  end

  test "the canvas draws every line with the kind's router", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    for edge <- ~w(p1 p2 p3 p4) do
      drawn = path(view, edge)
      assert LazyHTML.attribute(drawn, "data-shape") == ["straight"]
      assert [d] = LazyHTML.attribute(drawn, "d")
      assert d =~ ~r/^M\d+ \d+ [HVL]/
    end
  end

  test "a drag is answered with the kind's router's lines", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view
    |> element("#pb-graph")
    |> render_hook("graph_drag", %{"ids" => ["done"], "dx" => 100, "dy" => 200, "seq" => 1})

    assert_reply(view, %{seq: 1, routes: %{"p3" => %{points: [_from, [x, y]]}}})
    [points] = view |> path("p3") |> LazyHTML.attribute("data-points")
    [_start, at] = String.split(points, " ")
    [px, py] = at |> String.split(",") |> Enum.map(&String.to_integer/1)

    assert {x, y} == {px + 100, py + 200}
  end

  test "Tidy up and + Group use the kind's layout", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view |> element("#pb-kind-tool-tidy") |> render_click()

    for {id, i} <- Enum.with_index(~w(start work check done)) do
      at = 8 + i * 300
      assert has_element?(view, "#pb-graph-container-#{id}[data-x='#{at}'][data-y='#{at}']")
    end

    view |> element("#pb-kind-tool-add_group") |> render_click()
    assert has_element?(view, "[data-testid=graph-container][data-x='500'][data-y='500']")
  end
end
