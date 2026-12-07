# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindIslandTest do
  @moduledoc """
  The filter island (`MishkaCmsBuilderWeb.Live.Shell.island/2`) around what a kind draws with
  colours of its own: a kind whose `chrome` says `dark :tokens` has none around its footer, its
  own rail tabs, its windows and its graph stage, because they read the builder's colour tokens;
  the builder's own Audit, the Code pane and the Layers list keep theirs, and a kind that says
  nothing keeps all of them.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Dev.GraphDemo
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Test.ChromeKind
  alias MishkaCmsBuilder.Test.TokensKind

  @tokens "/admin/dashboard/runtime/builder/test.tokens/demo"
  @filter "/admin/dashboard/runtime/builder/test.chrome/demo"

  defp register!(plugin, event) do
    {:ok, _} =
      Event.write(%{name: plugin, event: event, extension: :mishka_installer, status: :started})

    :ok = EventHandler.do_compile(event, :start, false)
    on_exit(fn -> Event.unregister(:name, plugin, false) end)
  end

  setup do
    register!(TokensKind.Plugin, "builder:kinds")
    register!(ChromeKind.Plugin, "builder:kinds")
    register!(GraphDemo.Kinds, "builder:kinds")

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    :ok
  end

  defp query(view, selector),
    do: view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query(selector)

  defp island?(view, selector),
    do: query(view, "#{selector}[data-pb-island], [data-pb-island] #{selector}") |> Enum.any?()

  defp filtered?(view, selector),
    do:
      view
      |> query("#{selector}, #{selector} *")
      |> LazyHTML.attribute("class")
      |> Enum.any?(&String.contains?(&1, "filter:invert"))

  describe "a kind that reads the tokens only" do
    test "has no island around its footer, its stage or its own rail tab", %{conn: conn} do
      {:ok, view, _html} = live(conn, @tokens)

      assert has_element?(view, "#pb-kind-footer")
      refute island?(view, "#pb-kind-footer")
      refute filtered?(view, "#pb-kind-footer")

      assert has_element?(view, "#pb-graph-stage")
      refute island?(view, "#pb-graph-stage")
      refute filtered?(view, "#pb-graph-stage")

      render_click(view, "set_rail_tab", %{"tab" => "record"})
      assert has_element?(view, "#pb-kind-rail-record")
      refute island?(view, "#pb-kind-rail-record")

      render_click(view, "set_rail_tab", %{"tab" => "note"})
      assert has_element?(view, "#chrome-kind-body")
      refute island?(view, "#chrome-kind-body")
    end

    test "has no island around its window", %{conn: conn} do
      {:ok, view, _html} = live(conn, @tokens)

      view |> element("#pb-kind-tool-open_window") |> render_click()

      assert has_element?(view, "#pb-kind-window-box [data-window]")
      refute island?(view, "#pb-kind-window-box")
      refute filtered?(view, "#pb-kind-window-box")
    end

    test "keeps the island of what the builder draws with colours of its own", %{conn: conn} do
      {:ok, view, _html} = live(conn, @tokens)

      render_click(view, "set_rail_tab", %{"tab" => "audit"})

      assert view |> query("#pb-kind-rail [data-pb-island]") |> Enum.any?()
      assert filtered?(view, "#pb-kind-rail [data-pb-island]")
    end
  end

  describe "a kind that says nothing" do
    test "keeps the island around its footer, its stage and its window", %{conn: conn} do
      {:ok, view, _html} = live(conn, @filter)

      assert island?(view, "#pb-kind-footer")
      assert filtered?(view, "#pb-kind-footer")
      assert island?(view, "#pb-graph-stage")
      assert filtered?(view, "#pb-graph-stage")
    end
  end
end
