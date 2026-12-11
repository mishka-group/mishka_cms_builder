# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindHoldTest do
  @moduledoc """
  Who has a `:single` kind's draft open (`MishkaCmsBuilderWeb.Live.KindHold`): the avatar and its
  drawer, the person editing handing the draft to another, and a person watching asking to take
  it over, kept or moved after the time to say no.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.EditorSession
  alias MishkaCmsBuilder.Hold
  alias MishkaCmsBuilder.Test.HeldKind

  @path "/admin/dashboard/runtime/builder/test.held/demo"

  setup do
    plugin = HeldKind.Plugin

    {:ok, _} =
      Event.write(%{
        name: plugin,
        event: "builder:kinds",
        extension: :mishka_installer,
        status: :started
      })

    :ok = EventHandler.do_compile("builder:kinds", :start, false)
    on_exit(fn -> Event.unregister(:name, plugin, false) end)
    on_exit(fn -> HeldKind.Document.forget("demo") end)

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    Process.register(self(), HeldKind.Document.waiter())
    Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, Hold.topic("test.held", "demo"))
    :ok
  end

  # The first admin holds the draft and the second watches; both pages know the other is here.
  defp two(conn, site) do
    Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, EditorSession.topic("test.held:demo"))

    {:ok, first, _html} = live(conn, @path)
    assert_receive {:builder_hold, %{reason: :claimed, holder_id: holder}}
    assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff"}

    other = narrow_conn(site, ["admin:dashboard:runtime:page"])
    {:ok, second, _html} = live(other, @path)
    assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff"}

    # Each page has heard the diff once the test has: a render is answered after it.
    render(first)
    render(second)
    {first, second, holder}
  end

  test "the avatar opens who has the draft open: who edits, who watches, and how it moves",
       %{conn: conn, site: site} do
    {first, second, _holder} = two(conn, site)

    assert has_element?(first, "#pb-kind-who[title$='is viewing this draft']")
    assert has_element?(second, "#pb-kind-who[title$='is editing this draft']")

    first |> element("#pb-kind-who") |> render_click()
    assert has_element?(first, "#pb-kind-who-drawer", "Who has this draft open")
    assert has_element?(first, "#pb-kind-who-state", "You are editing")
    assert has_element?(first, "#pb-kind-who-me", "editing since")
    assert has_element?(first, "#pb-kind-who-here li", "viewing since")
    assert has_element?(first, "[id^=pb-kind-hand-]", "Hand the draft to")
    assert has_element?(first, "#pb-kind-who-drawer", "30 seconds to say no")

    assert has_element?(
             first,
             "#pb-kind-who-drawer",
             "or 1 minute without a change, frees the draft"
           )

    refute has_element?(first, "#pb-kind-ask")

    second |> element("#pb-kind-who") |> render_click()
    assert has_element?(second, "#pb-kind-who-state", "You are watching")
    assert has_element?(second, "#pb-kind-who-here li", "editing since")
    refute has_element?(second, "[id^=pb-kind-hand-]")
    assert has_element?(second, "#pb-kind-ask", "Ask to take over")

    second |> element("#pb-kind-who-close") |> render_click()
    refute has_element?(second, "#pb-kind-who-drawer")
  end

  test "the person editing hands the draft over: taken, it moves; refused, they keep it",
       %{conn: conn, site: site} do
    {first, second, holder} = two(conn, site)

    first |> element("#pb-kind-who") |> render_click()
    first |> element("[id^=pb-kind-hand-]") |> render_click()
    assert flashes(first) =~ "was asked. The draft moves when they accept."
    assert_receive {:builder_hold_offer, _offer}

    assert has_element?(second, "#pb-kind-hold-question", "hands you the draft.")
    second |> element("#pb-kind-hold-refuse") |> render_click()
    refute has_element?(second, "#pb-kind-hold-question")
    assert flashes(first) =~ "said no. You keep the draft."
    assert has_element?(first, "#pb-graph[data-editable=true]")

    first |> element("#pb-kind-who") |> render_click()
    first |> element("[id^=pb-kind-hand-]") |> render_click()
    assert_receive {:builder_hold_offer, _offer}
    second |> element("#pb-kind-hold-take") |> render_click()

    assert_receive {:builder_hold, %{reason: :claimed, holder_id: taker}}
    refute taker == holder
    assert has_element?(second, "#pb-graph[data-editable=true]")
    assert has_element?(first, "#pb-graph[data-editable=false]")
    assert flashes(first) =~ "The draft moved to"
  end

  test "a person watching asks to take over; the person editing keeps it with Keep editing",
       %{conn: conn, site: site} do
    {first, second, holder} = two(conn, site)

    second |> element("#pb-kind-who") |> render_click()
    second |> element("#pb-kind-ask") |> render_click()
    assert flashes(second) =~ "The draft moves to you in 30 seconds unless"
    assert has_element?(second, "#pb-kind-ask[disabled]", "Asked")

    assert has_element?(first, "#pb-kind-hold-question", "asks to take over.")
    first |> element("#pb-kind-hold-keep") |> render_click()
    refute has_element?(first, "#pb-kind-hold-question")

    assert flashes(second) =~ "keeps editing the draft."
    refute has_element?(second, "#pb-kind-ask[disabled]")
    assert {_pid, %{actor_id: ^holder}} = Hold.holder("test.held", "demo")
  end

  test "a person watching who asks takes the draft once the time to say no has passed",
       %{conn: conn, site: site} do
    Application.put_env(:mishka_cms_builder, :hold_answer_ms, 0)
    on_exit(fn -> Application.delete_env(:mishka_cms_builder, :hold_answer_ms) end)

    {first, second, holder} = two(conn, site)

    first
    |> element("#pb-graph")
    |> render_hook("graph_place", %{"id" => "done", "x" => 700, "y" => 640})

    second |> element("#pb-kind-who") |> render_click()
    second |> element("#pb-kind-ask") |> render_click()

    assert_receive {:builder_hold, %{reason: :claimed, holder_id: taker}}
    refute taker == holder
    assert has_element?(second, "#pb-graph[data-editable=true]")
    assert has_element?(second, "#pb-graph-container-done[data-x='700']")
    assert has_element?(first, "#pb-graph[data-editable=false]")
    assert flashes(first) =~ "The draft moved to"
  end
end
