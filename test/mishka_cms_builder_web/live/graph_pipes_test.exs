# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.GraphPipesTest do
  @moduledoc """
  How the graph canvas draws an edge from the kind's `graph edge` and `edge_colours`: the width,
  the ends (an arrowhead, or a ringed port at each end), the badge's tint, the chosen edge's ring,
  caret and ghost badge; the ports' press area; a fixed Layers row's sentence; and the canvas's
  own window before a many-delete. `MishkaCmsBuilder.Test.PipeKind` draws pipes as a workflow
  does; the graph demo keeps the builder's defaults.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Dev.GraphDemo
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Test.PipeKind

  @pipes "/admin/dashboard/runtime/builder/test.pipes/demo"
  @demo "/admin/dashboard/runtime/builder/builder.graph_demo/demo"

  setup do
    for plugin <- [PipeKind.Plugin, GraphDemo.Kinds] do
      {:ok, _} =
        Event.write(%{
          name: plugin,
          event: "builder:kinds",
          extension: :mishka_installer,
          status: :started
        })

      on_exit(fn -> Event.unregister(:name, plugin, false) end)
    end

    :ok = EventHandler.do_compile("builder:kinds", :start, false)

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    :ok
  end

  defp choose(view, id), do: view |> element("#pb-graph-edge-hit-#{id}") |> render_click()

  describe "a kind with ringed ends" do
    test "a line is as wide as the kind says, with no arrowhead and a ring in its colour at each end",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @pipes)

      assert has_element?(view, "#pb-graph-edge-p1[stroke-width='3'][stroke='#8a877f']")
      refute has_element?(view, "#pb-graph-edge-p1[marker-end]")
      refute has_element?(view, "marker")

      for side <- ~w(from to) do
        assert has_element?(view, "#pb-graph-edge-dot-p1-#{side}[stroke='#8a877f']")
        assert has_element?(view, "#pb-graph-edge-dot-p3-#{side}[stroke='#c8546d']")
      end
    end

    test "a badge takes its tone's fill, border and words colour; a line with no name has none",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @pipes)

      badge = view |> element("#pb-graph-edge-label-p2") |> render()
      assert badge =~ "background-color:#f3f8f4"
      assert badge =~ "border-color:#bfe0cd"
      assert badge =~ "color:#177a53"
      assert has_element?(view, "#pb-graph-edge-label-p2[phx-click=select]", "saved")
      refute has_element?(view, "#pb-graph-edge-label-p1")
    end

    test "the chosen line is a pixel wider, its badge ringed with a caret, and its ends are handles",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @pipes)
      choose(view, "p2")

      assert has_element?(view, "#pb-graph-edge-p2[stroke-width='4']")
      assert has_element?(view, "#pb-graph-edge-label-p2[data-chosen][aria-haspopup=menu]")
      assert has_element?(view, "#pb-graph-edge-label-p2 [data-badge-caret]")
      refute has_element?(view, "#pb-graph-edge-label-p2[phx-click]")
      assert has_element?(view, "#pb-graph-edge-end-p2-from")
      refute has_element?(view, "#pb-graph-edge-dot-p2-from")
    end

    test "a chosen line with no name shows a ghost badge in the kind's words, gone when let go",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @pipes)
      choose(view, "p1")

      assert has_element?(view, "#pb-graph-edge-label-p1[data-ghost][data-chosen]", "Always")

      view |> element("#pb-graph-stage") |> render_click()
      refute has_element?(view, "#pb-graph-edge-label-p1")
    end

    test "a joined port is not lit, even on the chosen card: the ring stands for it",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @pipes)
      view |> element("#pb-graph-container-head-start") |> render_click()

      class =
        view
        |> render()
        |> LazyHTML.from_document()
        |> LazyHTML.query("#pb-graph-port-start-right [data-port-dot]")
        |> LazyHTML.attribute("class")
        |> hd()

      refute class =~ "bg-(--pb-focus-glow) opacity-100"
      refute class =~ "group-data-[selected]/card:opacity-100"
    end

    test "a badge is worked out with its siblings as it is drawn, so a builder-only change never leaves it stale",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @pipes <> "?left=layers")
      token = live_assigns(view).session.token

      assert has_element?(view, "#pb-graph-edge-label-p2 [data-test-place='1/2']")
      assert has_element?(view, "#pb-graph-edge-label-p3 [data-test-place='2/2']")

      view
      |> element("#pb-graph")
      |> render_hook("graph_connect", %{"from" => "work", "to" => "start"})

      [drawn] =
        live_assigns(view).session.document.edges
        |> Enum.map(& &1.id)
        |> Kernel.--(~w(p1 p2 p3 p4))

      view |> element("#pb-graph-stage") |> render_click()
      otherwise = "#pb-graph-edge-label-#{drawn}:not([data-ghost]):not([data-chosen])"
      assert has_element?(view, otherwise, "Otherwise")
      assert has_element?(view, "#pb-graph-edge-label-#{drawn} [data-test-place='3/3']")
      assert has_element?(view, "[data-tree-row=#{drawn}] [data-tree-rule]", "otherwise")
      assert has_element?(view, "#pb-graph-edge-label-p3 [data-test-place='2/3']")

      {:ok, _session} = DocumentSession.apply_op(token, %{"kind" => "remove_edge", "id" => "p2"})
      assert has_element?(view, "#pb-graph-edge-label-p3 [data-test-place='1/2']")
      assert has_element?(view, "#pb-graph-edge-label-#{drawn} [data-test-place='2/2']")

      {:ok, _session} = DocumentSession.apply_op(token, %{"kind" => "remove_edge", "id" => "p3"})
      refute has_element?(view, "#pb-graph-edge-label-#{drawn}")
      choose(view, drawn)
      assert has_element?(view, "#pb-graph-edge-label-#{drawn}[data-ghost]", "Always")
      refute has_element?(view, "[data-tree-row=#{drawn}] [data-tree-rule]")
    end

    test "the outline hands a pipe's label its siblings too", %{conn: conn} do
      {:ok, view, _html} = live(conn, @pipes <> "?view=outline")

      assert has_element?(
               view,
               "#pb-graph-outline [data-test-badge][data-test-place='1/2']",
               "saved"
             )

      assert has_element?(
               view,
               "#pb-graph-outline [data-test-badge][data-test-place='2/2']",
               "failed"
             )
    end

    test "a pipe's Layers row shows the rule its words leave out, in the kind's words",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @pipes <> "?left=layers")

      assert has_element?(view, "[data-tree-row=p2] [data-tree-pipe]", "saved")
      assert has_element?(view, "[data-tree-row=p2] [data-tree-rule]", "when: saved")
      refute has_element?(view, "[data-tree-row=p1] [data-tree-rule]")
      refute has_element?(view, "[data-tree-row=p3] [data-tree-rule]")
    end
  end

  describe "an edge from a group to itself" do
    defp px(style, key) do
      [_, value] = Regex.run(~r/(?:^|[;\s])#{key}:\s*(-?\d+)px/, style)
      String.to_integer(value)
    end

    defp style_of(view, selector) do
      [style] =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query(selector)
        |> LazyHTML.attribute("style")

      style
    end

    test "is an arc round its box's corner, its label outside the box, and a press on either chooses it",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @pipes)
      token = live_assigns(view).session.token
      words = "Still pending, max 2"

      {:ok, _session} =
        DocumentSession.apply_op(token, %{
          "kind" => "place",
          "id" => "work",
          "x" => 374,
          "y" => 240
        })

      {:ok, _session} =
        DocumentSession.apply_op(token, %{
          "kind" => "add_edge",
          "item" => %{"id" => "again", "from" => "work", "to" => "work", "label" => words}
        })

      assert has_element?(
               view,
               "#pb-graph-edge-again[data-shape=self][data-from-side=right][data-to-side=top]"
             )

      card = style_of(view, "#pb-graph-container-work")
      {x, y, w, h} = {px(card, "left"), px(card, "top"), px(card, "width"), px(card, "height")}

      [points] =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#pb-graph-edge-again")
        |> LazyHTML.attribute("data-points")

      points =
        for pair <- String.split(points),
            [a, b] = String.split(pair, ","),
            do: {String.to_integer(a), String.to_integer(b)}

      inside? = fn {px, py} -> px > x and px < x + w and py > y and py < y + h end
      assert length(points) == 5
      refute points |> Enum.slice(1..3) |> Enum.any?(inside?), "the arc runs outside the box"

      label = style_of(view, "#pb-graph-edge-label-again")
      {lx, ly} = {px(label, "left"), px(label, "top")}
      half = div(String.length(words) * 7 + 38, 2)

      refute lx + half > x and lx - half < x + w and ly + 12 > y and ly - 12 < y + h,
             "the label's pill sits off the box, its header, badge, handles and \"+\""

      view |> element("#pb-graph-edge-hit-again") |> render_click()
      assert live_assigns(view).session.selection == {:edge, "again"}
      assert has_element?(view, "#pb-graph-edge-hit-again[aria-pressed=true]")
      assert has_element?(view, "#pb-graph-edge-end-again-from[cx='#{x + w}']")
      assert has_element?(view, "#pb-graph-edge-end-again-to[cy='#{y}']")
      refute has_element?(view, "[data-edge-bend]"), "an arc keeps its shape: it has no bend"

      view |> element("#pb-graph-node-fetch") |> render_click()
      refute has_element?(view, "#pb-graph-edge-hit-again[aria-pressed=true]")

      view |> element("#pb-graph-edge-label-again") |> render_click()
      assert live_assigns(view).session.selection == {:edge, "again"}
    end
  end

  describe "the builder's own look" do
    test "a line keeps its arrowhead and width, and a badge its white fill", %{conn: conn} do
      {:ok, view, _html} = live(conn, @demo)

      assert has_element?(
               view,
               "#pb-graph-edge-p2[stroke-width='1.75'][marker-end='url(#pb-graph-arrow-ok)']"
             )

      assert has_element?(view, "#pb-graph-arrow-ok path[fill='#1f9d6b']")
      refute has_element?(view, "[data-edge-dot]")
      assert view |> element("#pb-graph-edge-label-p2") |> render() =~ "background-color:#ffffff"

      choose(view, "p2")
      assert has_element?(view, "#pb-graph-edge-p2[stroke-width='3']")
    end

    test "a port is a 24 px press area round its dot, lit on the chosen card", %{conn: conn} do
      {:ok, view, _html} = live(conn, @demo)

      assert has_element?(view, "#pb-graph-port-done-right.size-6 [data-port-dot].size-3")
      html = view |> element("#pb-graph-port-done-right") |> render()
      assert html =~ "group-data-[selected]/card:opacity-100"
    end

    test "a dragged fixed Layers row is told why in the kind's words, and nothing moves",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @demo)
      before = session_graph()

      view |> element("#pb-graph") |> render_hook("tree_fixed", %{"id" => "trigger"})
      assert_reply(view, %{note: "The trigger stays at the start."})

      view |> element("#pb-graph") |> render_hook("tree_fixed", %{"id" => "log"})
      assert_reply(view, %{note: nil})
      assert session_graph() == before
    end

    test "a many-delete asks in the canvas's own window, with the kind's words", %{conn: conn} do
      {:ok, view, _html} = live(conn, @demo)

      assert has_element?(view, "#pb-graph-ask[role=alertdialog][hidden]")
      html = view |> element("#pb-graph") |> render()

      assert unmarked(html) =~
               ~s(data-ask-remove-many="Remove these {count} containers? Undo brings them back.")
    end
  end

  defp session_graph do
    [token] =
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, %DocumentSession{}}, DocumentSession.fetch(token)),
          do: token

    {:ok, session} = DocumentSession.fetch(token)
    session.document
  end
end
