# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindSavingTest do
  @moduledoc """
  Saving an editor kind's document from the builder page: every change is written through
  `MishkaCmsBuilder.EditorSession.Keeper` with the kind's `save/2`, the top bar says what the last
  save did, a refused save says why, problems show on their nodes and in Checks, and a `:single`
  kind is held by one admin while the others watch and take over when the holder goes.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Hold
  alias MishkaCmsBuilder.States.EditorSessionState
  alias MishkaCmsBuilder.Test.HeldKind
  alias MishkaCmsCore.Localized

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

  defp place(view, id, x, y),
    do:
      view
      |> element("#pb-graph")
      |> render_hook("graph_place", %{"id" => id, "x" => x, "y" => y})

  test "a change is saved with the kind's save/2 and the top bar says so", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    assert_receive {:builder_hold, %{reason: :claimed, holder_id: holder}} when is_binary(holder)

    place(view, "done", 640, 520)
    render_async(view)

    assert_receive {:saved, %{containers: containers}}
    assert Enum.any?(containers, &(&1.id == "done" and &1.x == 640))

    [saved_at] =
      for token <- EditorSessionState.tokens(),
          {:ok, %{section: "test.held", saved_at: %DateTime{} = at}} <- [
            DocumentSession.fetch(token)
          ],
          do: at

    assert has_text?(view, "#pb-kind-saved", "Saved · " <> Localized.time(saved_at, :Hm))
  end

  test "a change made as a save ends, before the page hears of it, is saved too", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    assert_receive {:builder_hold, %{reason: :claimed}}

    [token] =
      for token <- EditorSessionState.tokens(),
          match?({:ok, %{section: "test.held"}}, DocumentSession.fetch(token)),
          do: token

    DocumentSession.subscribe(token)
    HeldKind.Document.held(true)
    on_exit(fn -> HeldKind.Document.held(false) end)

    place(view, "done", 640, 520)
    assert_receive {:save_waits, writer, asker}
    HeldKind.Document.held(false)

    # The save is written, and the word of it is still on its way to the page.
    :erlang.suspend_process(asker)
    send(writer, :save)
    assert_receive {:builder_session, ^token, {:saved, :each_change}}

    place(view, "done", 700, 560)
    render(view)
    :erlang.resume_process(asker)
    render_async(view)
    render_async(view)

    assert {:ok, %{dirty?: false}} = DocumentSession.fetch(token)
    assert_received {:saved, %{containers: first}}
    assert_received {:saved, %{containers: last}}
    assert Enum.find(first, &(&1.id == "done")).x == 640
    assert Enum.find(last, &(&1.id == "done")).x == 700
    assert view |> has_element?("#pb-kind-saved", "Saved ·")
  end

  test "every kind callback is handed the document as plain data, as save/2 is", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    assert_receive {:builder_hold, %{reason: :claimed}}

    place(view, "done", 640, 520)
    render_async(view)

    for callback <- [:check, :problems] do
      assert_receive {:handed, ^callback, %{nodes: [_ | _] = nodes} = document}
      assert document |> Map.keys() |> Enum.sort() == [:containers, :edges, :meta, :nodes]
      refute Enum.any?(nodes, &Map.has_key?(&1, :__struct__))
    end
  end

  test "a save the kind refuses says why, and the next one that goes through clears it", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, @path)

    place(view, "done", 995, 520)
    render_async(view)

    assert_receive {:saved, _document}
    assert has_text?(view, "#pb-kind-saved", "Not saved: The disk is full.")

    place(view, "done", 640, 520)
    render_async(view)

    assert_receive {:saved, _document}
    assert view |> has_element?("#pb-kind-saved", "Saved ·")

    # The time is the admin's own: the browser puts it in their zone from the moment in `data-at`.
    assert view |> has_element?("#pb-kind-saved[phx-hook=PbLocalTime][data-at][data-utc]")

    # The dot's title says the same time, so it is put in their zone too.
    assert view
           |> has_element?("#pb-kind-saved-dot[phx-hook=PbLocalTime][data-attr=title][data-at]")
  end

  test "problems show on their node and in Audit", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    view
    |> element("#pb-graph")
    |> render_hook("graph_move", %{"id" => "end", "container" => "work"})

    open_audit(view)
    assert has_text?(view, "#pb-kind-checks", "Done has no step.")
  end

  test "a second admin watches while the first holds, and takes over when the first leaves",
       %{conn: conn, site: site} do
    {:ok, first, _html} = live(conn, @path)
    assert_receive {:builder_hold, %{reason: :claimed}}

    other = narrow_conn(site, ["admin:dashboard:runtime:page"])
    {:ok, second, _html} = live(other, @path)

    assert second |> has_element?("#pb-kind-watching", "You are watching.")
    assert second |> has_element?("#pb-graph[data-editable=false]")

    place(second, "done", 900, 900)
    assert flashes(second) =~ "You are watching: ask them to finish"
    refute_receive {:saved, _document}

    place(first, "done", 700, 640)
    render_async(first)
    assert_receive {:saved, _document}
    assert second |> has_element?("#pb-graph-container-done[data-x='700']")

    ref = Process.monitor(first.pid)
    GenServer.stop(first.pid)
    assert_receive {:DOWN, ^ref, :process, _pid, _reason}

    assert_receive {:builder_hold, %{reason: :claimed}}
    refute second |> has_element?("#pb-kind-watching")
    assert second |> has_element?("#pb-graph[data-editable=true]")
    assert second |> has_element?("#pb-graph-container-done[data-x='700']")
  end

  test "the admin who takes over saves on from the holder's last save", %{conn: conn, site: site} do
    {:ok, first, _html} = live(conn, @path)
    assert_receive {:builder_hold, %{reason: :claimed}}

    other = narrow_conn(site, ["admin:dashboard:runtime:page"])
    {:ok, second, _html} = live(other, @path)

    place(first, "done", 700, 640)
    render_async(first)
    assert_receive {:saved, _document}
    place(first, "done", 720, 640)

    ref = Process.monitor(first.pid)
    GenServer.stop(first.pid)
    assert_receive {:DOWN, ^ref, :process, _pid, _reason}
    assert_receive {:saved, _document}
    assert_receive {:builder_hold, %{reason: :claimed}}

    place(second, "done", 640, 520)
    render_async(second)

    assert_receive {:saved, %{containers: containers}}
    assert Enum.any?(containers, &(&1.id == "done" and &1.x == 640))
    assert second |> has_element?("#pb-kind-saved", "Saved ·")
  end

  test "a reload takes the admin's own hold back without a word, and the old tab watches", %{
    conn: conn
  } do
    {:ok, first, _html} = live(conn, @path)
    assert_receive {:builder_hold, %{reason: :claimed, holder_id: me}}

    place(first, "done", 700, 640)

    {:ok, second, _html} = live(conn, @path)
    render(second)
    assert_receive {:builder_hold, %{reason: :claimed, holder_id: ^me}}

    refute second |> has_element?("#pb-kind-watching")
    assert second |> has_element?("#pb-graph[data-editable=true]")
    assert second |> has_element?("#pb-graph-container-done[data-x='700']")
    refute flashes(second) =~ "watching"

    assert first
           |> has_element?("#pb-kind-watching", "You are editing it in another page of yours.")

    assert first |> has_element?("#pb-graph[data-editable=false]")

    place(first, "done", 900, 900)
    assert flashes(first) =~ "another tab"

    first |> element("#pb-kind-take-over") |> render_click()
    render(second)
    assert first |> has_element?("#pb-graph[data-editable=true]")

    assert second
           |> has_element?("#pb-kind-watching", "You are editing it in another page of yours.")
  end

  test "Edit here keeps what the page's address names, which another page of the admin's never moves",
       %{conn: conn} do
    {:ok, first, _html} = live(conn, @path <> "?container=done")
    assert_receive {:builder_hold, %{reason: :claimed, holder_id: me}}

    {:ok, second, _html} = live(conn, @path)
    render(second)
    assert_receive {:builder_hold, %{reason: :claimed, holder_id: ^me}}
    render_click(second, "select", %{"type" => "node", "id" => "fetch"})
    assert selection(second) == {:node, "fetch"}
    assert selection(first) == {:container, "done"}

    first |> element("#pb-kind-take-over") |> render_click()

    assert selection(first) == {:container, "done"}
    assert first |> has_element?("#pb-graph[data-editable=true]")
  end

  test "the Audit is worked out again only when the document or its save changed", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    assert_receive {:builder_hold, %{reason: :claimed}}
    drain_problems()

    render_click(view, "select", %{"type" => "node", "id" => "fetch"})
    view |> element("#pb-graph") |> render_hook("graph_zoom", %{"zoom" => 120})
    refute_received {:handed, :problems, _document}

    place(view, "done", 700, 640)
    assert_received {:handed, :problems, _document}
  end

  defp drain_problems do
    receive do
      {:handed, :problems, _document} -> drain_problems()
    after
      0 -> :ok
    end
  end

  test "two pages of one admin each keep their own choice, view and zoom", %{conn: conn} do
    {:ok, first, _html} = live(conn, @path <> "?node=fetch")
    assert_receive {:builder_hold, %{reason: :claimed}}
    {:ok, second, _html} = live(conn, @path)

    render_click(second, "select", %{"type" => "container", "id" => "work"})
    render_click(second, "set_view", %{"view" => "outline"})
    second |> element("#pb-graph") |> render_hook("graph_zoom", %{"zoom" => 120})

    assert selection(first) == {:node, "fetch"}
    assert has_element?(first, "#pb-graph-stage[data-zoom='100']")

    assert selection(second) == {:container, "work"}
    assert has_element?(second, "#pb-graph-stage[data-zoom='120']")
  end

  defp selection(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#pb-root")
    |> LazyHTML.attribute("data-selection")
    |> case do
      [key] when is_binary(key) ->
        [type, id] = String.split(key, ":", parts: 2)
        {String.to_existing_atom(type), id}

      _none ->
        nil
    end
  end
end
