# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindPartsTest do
  @moduledoc """
  The builder's registries reach an editor kind: a third extension adds a rail tab and a ⌘K
  command to the graph demo kind's editor with the hooks it would use for the page editor, naming
  the kind in `editors`, and neither shows in the page editor; a page plugin's rail stays out of
  the kind's editor.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Dev.GraphDemo
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Test.Plugins.BuilderKindCommandProbe
  alias MishkaCmsBuilder.Test.Plugins.BuilderKindRailProbe
  alias MishkaCmsBuilderWeb.Live.KindParts
  alias MishkaCmsBuilder.Test.Plugins.BuilderGatedRailProbe, as: BuilderRailProbe

  @builder "/admin/dashboard/runtime/builder/builder.graph_demo/demo"

  defp register!(plugin, event) do
    {:ok, _} =
      Event.write(%{name: plugin, event: event, extension: :mishka_installer, status: :started})

    :ok = EventHandler.do_compile(event, :start, false)
    on_exit(fn -> Event.unregister(:name, plugin, false) end)
  end

  setup do
    register!(GraphDemo.Kinds, "builder:kinds")
    register!(BuilderKindRailProbe, "builder:rails")
    register!(BuilderKindCommandProbe, "builder:commands")

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    :ok
  end

  test "a third extension's rail tab opens in the kind's editor and draws its body", %{conn: conn} do
    {:ok, view, _html} = live(conn, @builder)

    assert view |> has_element?("#pb-rail-probe-kind")
    assert view |> has_element?("#pb-rail-audit")

    view |> element("#pb-rail-probe-kind") |> render_click()

    assert view
           |> has_element?("#pb-probe-kind-body", "the probe rail drew on builder.graph_demo")
  end

  test "a kind with no tabs of its own has Layers, Assistant and Audit on the right, nothing on the left" do
    %{left: left, right: right} = KindParts.rails(GraphDemo, nil)

    assert left == []
    assert Enum.map(right, & &1.key) == ["layers", "assistant", "audit", "probe-kind"]
    assert Enum.all?(Enum.take(right, 3), &is_nil(&1.render))
  end

  test "its ⌘K command is offered in the kind's editor and called with the session", %{conn: conn} do
    Process.register(self(), BuilderKindRailProbe.waiter())
    {:ok, view, _html} = live(conn, @builder)

    render_hook(view, "shortcut", %{"key" => "command"})
    assert view |> has_element?("#pb-cmd-undo")
    assert view |> has_element?("#pb-cmd-view_outline")

    view |> element("#pb-cmd-probe_kind_command") |> render_click()
    assert_receive {BuilderKindRailProbe, token, "builder.graph_demo"}
    assert {:ok, %DocumentSession{}} = DocumentSession.fetch(token)
    refute view |> has_element?("#pb-command")
  end

  test "neither reaches the page editor", %{conn: conn, page: page} do
    {:ok, view, _html} = live(conn, "/admin/dashboard/runtime/builder/page/#{page.id}")

    assert view |> has_element?("#pb-rail-layers")
    refute view |> has_element?("#pb-rail-probe-kind")

    render_hook(view, "shortcut", %{"key" => "command"})
    assert view |> has_element?("#pb-cmd-undo")
    refute view |> has_element?("#pb-cmd-probe_kind_command")
  end

  test "a page plugin's rail stays out of the kind's editor", %{conn: conn} do
    register!(BuilderRailProbe, "builder:rails")
    {:ok, view, _html} = live(conn, @builder)

    refute view |> has_element?("#pb-rail-#{BuilderRailProbe.key()}")
    assert view |> has_element?("#pb-rail-probe-kind")
  end

  test "the Audit tab lists the document's problems", %{conn: conn} do
    {:ok, view, _html} = live(conn, @builder)

    open_audit(view)
    assert view |> has_element?("#pb-kind-checks", "Nothing to fix.")
  end

  test "a line of a colour of its own is drawn in it, with the words that read best on it" do
    tones = %{plain: %{line: "#8a877f", fill: "#f4f3ef", border: "#dcd9d1", ink: "#5f5c55"}}

    assert KindParts.edge_colours(tones, :plain) == tones.plain
    assert KindParts.edge_colours(tones, "on_timeout") == tones.plain

    assert KindParts.edge_colours(tones, "#f5d90a") ==
             %{line: "#f5d90a", fill: "#f5d90a", border: "#f5d90a", ink: "#000000"}

    for {colour, ink} <- [
          {"#ffffff", "#000000"},
          {"#000000", "#ffffff"},
          {"#1d3a8a", "#ffffff"},
          {"#30a46c", "#000000"},
          {"#e5484d", "#000000"},
          {"#8e4ec6", "#ffffff"}
        ],
        do: assert(KindParts.ink_on(colour) == ink, colour)
  end
end
