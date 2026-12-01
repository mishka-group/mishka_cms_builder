# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindOverlayTest do
  @moduledoc """
  What a kind draws over its document and hands its parts, on `MishkaCmsBuilder.Test.LiveKind`:
  the overlay its `overlay/3` makes of what it hears on its `topics/1`, a `:toggle_overlay` button
  that hides it, the acting user handed to a rail tab, and a library drawn in sections and tiles.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Test.LiveKind

  @path "/admin/dashboard/runtime/builder/test.live/demo"

  setup do
    plugin = LiveKind.Plugin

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

  test "a message on the kind's topic is drawn on its node, and the button hides it", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, @path)
    assert view |> has_element?("#live-fetch[data-marked=false]")

    Phoenix.PubSub.broadcast(MishkaCmsCore.PubSub, LiveKind.Document.topic(), {:mark, "fetch"})

    assert view |> has_element?("#live-fetch[data-marked=true]")
    assert view |> has_element?("#pb-kind-tool-run", "Hide the run")

    view |> element("#pb-kind-tool-run") |> render_click()

    assert view |> has_element?("#live-fetch[data-marked=false]")
    assert view |> has_element?("#pb-kind-tool-run", "Show the run")
  end

  test "a rail tab is handed the acting user", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    view |> element("#pb-rail-who") |> render_click()

    assert view
           |> render()
           |> LazyHTML.from_fragment()
           |> LazyHTML.query("#live-rail-user")
           |> LazyHTML.text() =~ ~r/^[0-9a-f-]{36}$/
  end

  test "entries that name a section are drawn under it, as tiles with their own icon", %{
    conn: conn
  } do
    {:ok, view, html} = live(conn, @path)

    assert view |> has_element?("[data-testid=kind-library-section] h3", "Actions")
    assert view |> has_element?("[data-testid=kind-library-section] h3", "Logic")
    assert html =~ ~s(d="M4 4h16")
  end
end
