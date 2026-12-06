# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindHostTest do
  @moduledoc """
  The builder page opened on an editor kind, `MishkaCmsBuilder.Dev.GraphDemo`: at the builder's
  own address and at an address another extension routes to the builder with the kind as its
  action. It draws the kind's document with its canvas type, selects what is pressed, keeps the
  view and the selection in the address, and refuses what it cannot open.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Dev.GraphDemo
  alias MishkaCmsBuilder.DocumentSession

  @builder "/admin/dashboard/runtime/builder/builder.graph_demo/demo"
  @routed "/admin/dashboard/kind-route/demo/edit"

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

  defp count(view, selector),
    do: view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query(selector) |> Enum.count()

  for path <- [@builder, @routed] do
    test "#{path} draws the kind's graph in the builder's chrome", %{conn: conn} do
      {:ok, view, _html} = live(conn, unquote(path))

      assert view |> has_element?("#pb-root[data-kind='builder.graph_demo']")
      assert view |> has_element?("#pb-kind-title", "Graph demo demo")
      assert view |> has_element?("#pb-kind-narrow", "needs a larger screen")
      assert view |> has_element?("#pb-back")
      assert count(view, "[data-testid=graph-container]") == 4
      assert count(view, "[data-testid=graph-node]") == 6
      assert count(view, "#pb-graph-edges path[data-from]") == 4
    end

    test "#{path} selects what is pressed and keeps it in the address", %{conn: conn} do
      path = unquote(path)
      {:ok, view, _html} = live(conn, path)

      view |> element("#pb-graph-node-fetch") |> render_click()
      assert_patch(view, path <> "?node=fetch&view=canvas")
      assert view |> has_element?("#pb-graph-node-fetch.ring-2")

      view |> element("#pb-graph-container-head-check") |> render_click()
      assert_patch(view, path <> "?container=check&view=canvas")
      assert view |> has_element?("#pb-graph-container-check.ring-2")
      refute view |> has_element?("#pb-graph-node-fetch.ring-2")

      view |> element("#pb-graph-stage") |> render_click()
      assert_patch(view, path <> "?view=canvas")
      refute view |> has_element?(".ring-2")
    end

    test "#{path} clears the choice on a press in the air around the stage", %{conn: conn} do
      path = unquote(path)
      {:ok, view, _html} = live(conn, path <> "?node=fetch")
      assert view |> has_element?("#pb-graph-node-fetch.ring-2")

      view |> element("#pb-graph-air") |> render_click()
      assert_patch(view, path <> "?view=canvas")
      refute view |> has_element?(".ring-2")
    end
  end

  test "the view is switched and kept in the address", %{conn: conn} do
    {:ok, view, _html} = live(conn, @builder)

    view |> element("#pb-kind-view-outline") |> render_click()
    assert_patch(view, @builder <> "?view=outline")
    assert view |> has_element?("#pb-graph-outline #pb-outline-node-fetch")
    refute view |> has_element?("#pb-graph-stage")
  end

  test "an address with a view and a selection opens on them", %{conn: conn} do
    {:ok, view, _html} = live(conn, @routed <> "?view=outline&node=save")

    assert view |> has_element?("#pb-graph-outline")
    assert view |> has_element?("#pb-outline-node-save [aria-current=true]")
  end

  test "a reload goes on with the session it left, at the address it left", %{conn: conn} do
    {:ok, view, _html} = live(conn, @builder)
    view |> element("#pb-graph-node-mail") |> render_click()
    left = assert_patch(view)

    {:ok, again, _html} = live(conn, left)
    assert again |> has_element?("#pb-graph-node-mail.ring-2")
  end

  test "an address no kind and no page section names is not opened", %{conn: conn} do
    Application.put_env(:mishka_cms_builder, :graph_demo, false)
    on_exit(fn -> Application.put_env(:mishka_cms_builder, :graph_demo, true) end)

    assert {:error, {:redirect, %{to: "/admin/dashboard"}}} = live(conn, @builder)
    assert {:error, {:redirect, %{to: "/admin/dashboard"}}} = live(conn, @routed)
  end

  describe "who may open it" do
    test "an admin holding only the kind's permission reaches the builder page through it",
         %{site: site} do
      conn = narrow_conn(site, ["admin:dashboard:runtime:page"])

      assert {:ok, view, _html} = live(conn, @builder)
      assert view |> has_element?("#pb-kind-title")
    end

    test "an admin who may open the builder for layouts, but not this kind, is sent back",
         %{site: site} do
      conn = narrow_conn(site, ["admin:dashboard:runtime:layout"])

      assert {:error, {:redirect, %{to: "/admin/dashboard"}}} = live(conn, @routed)
    end

    test "an admin who may open no editor at all is refused the page", %{site: site} do
      conn = narrow_conn(site, ["admin:dashboard:runtime:site"])

      assert {:error, {:redirect, %{to: landing}}} = live(conn, @builder)
      refute landing =~ "builder"
    end
  end

  describe "on a tablet the library and the panel are drawers" do
    defp attribute(view, selector, name) do
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query(selector)
      |> LazyHTML.attribute(name)
      |> List.first()
    end

    test "opening one closes the other, and Escape closes both", %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)

      library = ops(view, "#pb-kind-left-strip", "phx-click")
      assert {"toggle_attr", ["data-open-library", "true"]} in library
      assert {"remove_attr", "data-open-rail"} in library

      panel = ops(view, "#pb-kind-rail-strip", "phx-click")
      assert {"toggle_attr", ["data-open-rail", "true"]} in panel
      assert {"remove_attr", "data-open-library"} in panel

      assert attribute(view, "#pb-kind-body", "phx-key") == "Escape"
      escape = ops(view, "#pb-kind-body", "phx-window-keydown")
      assert {"remove_attr", "data-open-library"} in escape
      assert {"remove_attr", "data-open-rail"} in escape
    end

    defp ops(view, selector, name) do
      view
      |> attribute(selector, name)
      |> Jason.decode!()
      |> Enum.map(fn [op, args] -> {op, args["attr"]} end)
    end
  end
end
