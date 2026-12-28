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
  alias MishkaCmsBuilder.Test.{Assistants, HeldKind}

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

  describe "the Code view of a page opened on it" do
    test "is written in as when it is opened from the canvas, after a reload too", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?view=code")
      assert has_element?(view, "#pb-kind-code-apply")
      assert has_element?(view, "#pb-kind-code [phx-hook=PbCodeEditor][data-readonly=false]")

      # The reload finds the hold with the older page, which lets it go.
      assert_receive {:builder_hold, %{reason: :claimed}}
      {:ok, again, _html} = live(conn, @path <> "?view=code")
      assert_receive {:builder_hold, %{reason: :claimed}}
      render(view)
      assert has_element?(again, "#pb-kind-code-apply")
      assert has_element?(again, "#pb-kind-code [phx-hook=PbCodeEditor][data-readonly=false]")
    end

    test "is read only while another person holds the draft", %{conn: conn, site: site} do
      {:ok, holder, _html} = live(conn, @path)
      assert_receive {:builder_hold, %{reason: :claimed}}
      other = narrow_conn(site, ["admin:dashboard:runtime:page"])
      {:ok, watcher, _html} = live(other, @path <> "?view=code")

      refute has_element?(watcher, "#pb-kind-code-apply")
      assert has_element?(watcher, "#pb-kind-code [phx-hook=PbCodeEditor][data-readonly=true]")
      assert [box] = code_boxes(watcher)

      # Once the holder left it is written in: a new box, since a drawn one keeps how it was made.
      GenServer.stop(holder.pid)
      render_click(watcher, "claim_hold", %{})
      assert_receive {:builder_hold, %{reason: :claimed}}
      render(watcher)
      assert has_element?(watcher, "#pb-kind-code-apply")
      assert has_element?(watcher, "#pb-kind-code [phx-hook=PbCodeEditor][data-readonly=false]")
      refute code_boxes(watcher) == [box]
    end

    defp code_boxes(view) do
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#pb-kind-code [phx-hook=PbCodeEditor]")
      |> LazyHTML.attribute("id")
    end
  end

  describe "the Assistant tab of two pages of one admin" do
    setup %{conn: conn} do
      register_plugin(Assistants.Helper, "builder:rails")
      on_exit(&Assistants.forget/0)
      first = assistant(conn)
      second = assistant(conn)
      render(first)
      %{first: first, second: second}
    end

    test "hears at once which page may change the draft, and each time it moves", ctx do
      %{first: first, second: second} = ctx
      assert edits?(second)
      assert watches?(first)

      render_click(first, "claim_hold", %{})
      assert_receive {:builder_hold, %{reason: :claimed}}
      render(second)
      assert edits?(first)
      assert watches?(second)
    end

    defp assistant(conn) do
      {:ok, view, _html} = live(conn, @path)
      assert_receive {:builder_hold, %{reason: :claimed}}
      render_click(view, "set_rail_tab", %{"tab" => "assistant"})
      view
    end

    defp edits?(view) do
      not has_element?(view, "#fake-assistant-locked") and
        has_text?(view, "#fake-assistant-told", "free")
    end

    defp watches?(view) do
      has_text?(view, "#fake-assistant-locked", "in another tab. Press Edit here") and
        has_text?(view, "#fake-assistant-told", "Press Edit here")
    end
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
    assert has_text?(first, "#pb-kind-who-drawer", "Who has this draft open")
    assert has_text?(first, "#pb-kind-who-state", "You are editing")
    assert has_text?(first, "#pb-kind-who-me", "editing since")
    assert has_text?(first, "#pb-kind-who-here li", "viewing since")
    assert has_text?(first, "[id^=pb-kind-hand-]", "Hand the draft to")
    assert has_text?(first, "#pb-kind-who-drawer", "30 seconds to say no")

    assert has_text?(
             first,
             "#pb-kind-who-drawer",
             "or 1 minute without a change, frees the draft"
           )

    refute has_element?(first, "#pb-kind-ask")

    second |> element("#pb-kind-who") |> render_click()
    assert has_text?(second, "#pb-kind-who-state", "You are watching")
    assert has_text?(second, "#pb-kind-who-here li", "editing since")
    refute has_element?(second, "[id^=pb-kind-hand-]")
    assert has_text?(second, "#pb-kind-ask", "Ask to take over")

    second |> element("#pb-kind-who-close") |> render_click()
    refute has_element?(second, "#pb-kind-who-drawer")
  end

  test "a press outside closes a drawer, and a window with a field but no button that closes it",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    for {key, body} <- [{"about", "About it"}, {"rename", "Rename it"}] do
      render_click(view, "kind_action", %{"key" => key})
      assert has_text?(view, "#pb-kind-window", body)

      press_outside(view)
      refute has_element?(view, "#pb-kind-window")
    end
  end

  test "a page that watches opens no window that saves, by its button or a sent event, and says why",
       %{conn: conn, site: site} do
    {first, second, _holder} = two(conn, site)

    render_click(second, "kind_action", %{"key" => "rename"})
    refute has_text?(second, "#pb-kind-window", "Rename it")
    assert unmarked(flashes(second)) =~ "is editing this. You are watching"

    render_click(second, "kind_action", %{"key" => "about"})
    assert render(second) =~ "About it"

    render_click(first, "kind_action", %{"key" => "rename"})
    assert render(first) =~ "Rename it"
  end

  test "a window left open closes when another page takes the draft; one that only shows stays",
       %{conn: conn} do
    {:ok, first, _html} = live(conn, @path)
    assert_receive {:builder_hold, %{reason: :claimed}}
    render_click(first, "kind_action", %{"key" => "rename"})
    assert render(first) =~ "Rename it"

    {:ok, second, _html} = live(conn, @path)
    assert_receive {:builder_hold, %{reason: :claimed}}
    render(second)
    refute render(first) =~ "Rename it"

    render_click(first, "kind_action", %{"key" => "rename"})
    refute render(first) =~ "Rename it"
    assert unmarked(flashes(first)) =~ "You are editing this in another tab."

    render_click(second, "kind_action", %{"key" => "about"})
    render_click(first, "claim_hold", %{})
    assert_receive {:builder_hold, %{reason: :claimed}}
    render(first)
    assert render(second) =~ "About it"
  end

  test "a page that watches does not switch agents on for the record", %{conn: conn, site: site} do
    {_first, second, _holder} = two(conn, site)

    render_click(second, "toggle_agents", %{})
    assert unmarked(flashes(second)) =~ "is editing this. You are watching"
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
    assert unmarked(flashes(second)) =~ "The draft moves to you in 30 seconds unless"
    assert has_text?(second, "#pb-kind-ask[disabled]", "Asked")

    assert has_text?(first, "#pb-kind-hold-question", "asks to take over.")
    first |> element("#pb-kind-hold-keep") |> render_click()
    refute has_element?(first, "#pb-kind-hold-question")

    assert unmarked(flashes(second)) =~ "keeps editing the draft."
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
