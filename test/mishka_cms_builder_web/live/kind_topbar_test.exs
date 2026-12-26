# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindTopbarTest do
  @moduledoc """
  An editor kind's top bar (`MishkaCmsBuilderWeb.Live.KindTopbar`): the title block's one crumb
  link, the title that runs the kind's `place: :title` action, the scope chips `load/1` answers,
  the `place: :status` actions as chips tinted by their `tone`, the `place: :bar` actions as bar
  buttons, the `place: :more` actions as entries of the ••• menu, `shown` hiding and refusing an
  action, the count of what to fix drawn once, the publish button's looks, and every control
  32px high.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Dev.GraphDemo
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Test.ChromeKind
  alias MishkaCmsBuilder.Test.StageKind
  alias MishkaCmsBuilder.Test.TopbarKind

  @path "/admin/dashboard/runtime/builder/test.topbar/demo"
  @chrome "/admin/dashboard/runtime/builder/test.chrome/demo"
  @stage "/admin/dashboard/runtime/builder/test.stage/demo"

  defp register!(plugin, event) do
    {:ok, _} =
      Event.write(%{name: plugin, event: event, extension: :mishka_installer, status: :started})

    :ok = EventHandler.do_compile(event, :start, false)
    on_exit(fn -> Event.unregister(:name, plugin, false) end)
  end

  setup do
    register!(TopbarKind.Plugin, "builder:kinds")
    register!(ChromeKind.Plugin, "builder:kinds")
    register!(StageKind.Plugin, "builder:kinds")
    register!(StageKind.Drafts, "builder:sheet:tabs")
    register!(GraphDemo.Kinds, "builder:kinds")

    on_exit(fn ->
      TopbarKind.Document.level(nil, :set)
      TopbarKind.Document.may(nil, :set)
      TopbarKind.Document.zone(nil)
      StageKind.Document.state(nil, :set)
      StageKind.Document.may(true, :set)
      StageKind.Document.say(nil, nil, nil)

      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    :ok
  end

  defp doc(view), do: view |> render() |> LazyHTML.from_fragment()

  defp query(view, selector), do: view |> doc() |> LazyHTML.query(selector)

  defp attribute(view, selector, name),
    do: view |> query(selector) |> LazyHTML.attribute(name) |> List.first()

  describe "the time of the last save" do
    test "is put in the reader's own clock when the kind names no zone, or one nobody knows", %{
      conn: conn
    } do
      for zone <- [nil, "Nowhere/Town"] do
        TopbarKind.Document.zone(zone)
        {:ok, view, _html} = live(conn, @path)

        assert unmarked(attribute(view, "#pb-kind-saved", "title")) == "Saved · 20:30"
        assert has_element?(view, "#pb-kind-saved[phx-hook=PbLocalTime][data-at][data-utc]")
        assert has_element?(view, "#pb-kind-saved-dot[phx-hook=PbLocalTime][data-at][data-utc]")
      end
    end

    test "is in the zone the kind names, on the bar and in History, with no hook to change it", %{
      conn: conn
    } do
      for {zone, time} <- [{"Asia/Tokyo", "05:30"}, {"Etc/UTC", "20:30"}] do
        TopbarKind.Document.zone(zone)
        {:ok, view, _html} = live(conn, @path)

        assert unmarked(attribute(view, "#pb-kind-saved", "title")) == "Saved · " <> time
        assert unmarked(attribute(view, "#pb-kind-saved-dot", "title")) == "Saved · " <> time
        refute has_element?(view, "#pb-kind-saved[phx-hook], #pb-kind-saved[data-at]")
        refute has_element?(view, "#pb-kind-saved-dot[phx-hook], #pb-kind-saved-dot[data-at]")
      end

      TopbarKind.Document.zone("Asia/Tokyo")
      {:ok, view, _html} = live(conn, @path)

      view
      |> element("#pb-graph")
      |> render_hook("graph_place", %{"id" => "done", "x" => 640, "y" => 520})

      render_click(view, "open_sheet", %{"tab" => "history"})

      assert "+09:00" ==
               view
               |> attribute("[data-testid=kind-history-row] time", "datetime")
               |> String.slice(-6..-1//1)

      refute has_element?(view, "[data-testid=kind-history-row] time[phx-hook]")
    end
  end

  describe "the title block" do
    test "leads with the last crumb alone, as a link, with no separator after it", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert [crumb] = view |> query("#pb-kind-title-block a") |> Enum.to_list()
      assert LazyHTML.attribute(crumb, "href") == ["/admin/workflows"]
      assert LazyHTML.text(crumb) =~ "Workflows"
      assert unmarked(attribute(view, "#pb-kind-crumb", "title")) == "Automation › Workflows"
      refute view |> query("#pb-kind-title-block") |> LazyHTML.text() =~ "/"
      assert unmarked(attribute(view, "#pb-back", "title")) == "Back to Workflows"
    end

    test "the title is the press of the kind's title action, which leaves the bar", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert has_element?(view, "button#pb-kind-title", "Walk C")
      assert attribute(view, "#pb-kind-title", "title") == "Rename"
      refute has_element?(view, "#pb-kind-top-rename")

      view |> element("#pb-kind-title") |> render_click()
      assert has_element?(view, "[data-window]")
    end

    test "draws the chips load/1 answers beside the title", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert has_element?(view, "#pb-kind-chip-0[title='The project']", "Blog")
      assert attribute(view, "#pb-kind-chip-0", "class") =~ "text-(--pb-focus)"
    end
  end

  describe "the kind's controls by place" do
    test "a status action is a chip on line 2, tinted by its tone, and opens its window", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, @path)

      assert has_element?(view, "button#pb-kind-top-level", "L1 · asks every time")
      assert attribute(view, "#pb-kind-top-level", "class") =~ "text-(--pb-warning)"

      view |> element("#pb-kind-top-level") |> render_click()
      assert has_element?(view, "[data-window]")
    end

    test "the tone follows what the kind answers", %{conn: conn} do
      :ok = TopbarKind.Document.level(2, :set)
      {:ok, view, _html} = live(conn, @path)

      assert has_element?(view, "#pb-kind-top-level", "L2")
      assert attribute(view, "#pb-kind-top-level", "class") =~ "text-(--pb-success)"
    end

    test "a bar action is a 32px bar button that runs the action", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert attribute(view, "#pb-kind-top-share", "class") =~ "h-8"
      assert attribute(view, "#pb-kind-top-share", "aria-label") == "Share"

      view |> element("#pb-kind-top-share") |> render_click()
      assert has_element?(view, "[data-window]")
    end
  end

  describe "the priority of a bar action" do
    test "reaches the button, 2 when the kind names none, and 3 leaves the bar first", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, @path)

      assert attribute(view, "#pb-kind-top-share", "data-priority") == "2"
      assert attribute(view, "#pb-kind-top-archive", "data-priority") == "3"
      assert attribute(view, "#pb-kind-history", "data-priority") == "3"
    end

    test "has an entry in the ••• menu for the button, for the hook to show when it leaves", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, @path)

      assert [_entry] =
               view
               |> query(~s(#pb-topbar [data-overflow-for="pb-kind-top-archive"]))
               |> Enum.to_list()
    end
  end

  describe "the kind's More entries and who sees them" do
    test "a more action is an entry of the ••• menu alone, above Undo, and runs the action", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, @path)

      assert has_element?(view, "#pb-kind-more-export", "Export")
      refute has_element?(view, "#pb-kind-top-export")

      ids =
        view
        |> query("#pb-kind-more-menu [id^=pb-kind-more-]")
        |> Enum.flat_map(&LazyHTML.attribute(&1, "id"))

      assert Enum.find_index(ids, &(&1 == "pb-kind-more-export")) <
               Enum.find_index(ids, &(&1 == "pb-kind-more-undo"))

      render_hook(view, "shortcut", %{"key" => "command"})
      assert has_element?(view, "#pb-cmd-action_export")

      view |> element("#pb-kind-more-export") |> render_click()
      assert has_element?(view, "[data-window]")
    end

    test "an action whose shown answers false is drawn nowhere and a forged press does nothing",
         %{conn: conn} do
      :ok = TopbarKind.Document.may(false, :set)
      {:ok, view, _html} = live(conn, @path)

      refute has_element?(view, "#pb-kind-more-export")
      refute has_element?(view, "#pb-kind-top-share")
      assert has_element?(view, "#pb-kind-top-level")

      for key <- ["export", "share", "no_such_action"] do
        render_hook(view, "kind_action", %{"key" => key})
        refute has_element?(view, "[data-window]")
      end

      render_hook(view, "shortcut", %{"key" => "command"})
      assert has_element?(view, "#pb-cmd-action_rename")
      refute has_element?(view, "#pb-cmd-action_export")
      refute has_element?(view, "#pb-cmd-action_share")
      render_hook(view, "command_run", %{"value" => "Export"})
      refute has_element?(view, "[data-window]")
    end
  end

  describe "the count of what to fix" do
    test "shows once in the bar, and the publish button carries a dot, not a number", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, @chrome)
      assert has_element?(view, "#pb-kind-problems", "Ready")

      view |> element("#pb-kind-tool-add_group") |> render_click()
      view |> element("#pb-kind-tool-add_group") |> render_click()

      assert has_element?(view, "#pb-kind-problems", "2 to fix")
      assert attribute(view, "#pb-kind-problems", "phx-click") =~ ~s("tab":"audit")

      counted =
        view
        |> query("header *")
        |> Enum.filter(&(LazyHTML.text(&1) |> String.trim() |> String.starts_with?("2")))
        |> Enum.map(&LazyHTML.attribute(&1, "id"))
        |> List.flatten()

      assert counted == ["pb-kind-problems"]
      assert has_element?(view, "#pb-kind-stage[data-state=blocked]")
      assert has_element?(view, "#pb-kind-stage-blocked")
      assert attribute(view, "#pb-kind-stage-main", "title") == "Fix 2 things first"
    end
  end

  describe "the publish button" do
    test "takes the look the kind's stage state answers", %{conn: conn} do
      {:ok, view, _html} = live(conn, @stage)
      assert has_element?(view, "#pb-kind-stage[data-state=changes]")
      assert has_element?(view, "#pb-kind-stage-pill", "v3 draft · v2 live")
      # On a narrow bar the pill gives way, and the count beside it stays whole.
      assert has_element?(view, "#pb-kind-stage-pill.shrink")
      assert has_element?(view, "#pb-kind-problems.flex-none")
      refute has_element?(view, "#pb-kind-stage-main #pb-kind-stage-pill")

      :ok = StageKind.Document.state(:live, :set)
      {:ok, live_view, _html} = live(conn, @stage)
      assert has_element?(live_view, "#pb-kind-stage[data-state=live]")
      assert attribute(live_view, "#pb-kind-stage-main", "title") == "Nothing new to publish"
    end

    test "for a person who may not publish is a dulled Publish with a lock; its menu works", %{
      conn: conn
    } do
      :ok = StageKind.Document.may(false, :set)
      {:ok, view, _html} = live(conn, @stage)

      assert has_element?(view, "#pb-kind-stage[data-state=locked]")
      assert has_element?(view, "#pb-kind-stage-main[disabled]", "Publish")
      assert attribute(view, "#pb-kind-stage-main", "title") =~ "not publish it"
      assert has_element?(view, "#pb-kind-stage-caret")
      refute has_element?(view, "#pb-kind-stage-publish")
      assert has_element?(view, "#pb-kind-stage-drafts")
    end

    test "for a person who may not publish says the kind's own stage locked sentence", %{
      conn: conn
    } do
      :ok = StageKind.Document.may(false, :set)
      :ok = StageKind.Document.say(nil, nil, "A project publisher publishes it.")
      {:ok, view, _html} = live(conn, @stage)

      assert has_element?(view, "#pb-kind-stage[data-state=locked]")

      assert attribute(view, "#pb-kind-stage-main", "title") ==
               "A project publisher publishes it."

      open_audit(view)
      assert has_element?(view, "#pb-kind-checks-note", "A project publisher publishes it.")
    end
  end

  test "every control of the bar is 32px high", %{conn: conn} do
    {:ok, view, _html} = live(conn, @stage)

    for selector <-
          ~w(#pb-back #pb-kind-more-btn #pb-kind-views #pb-kind-preview #pb-kind-history #pb-kind-stage-main #pb-kind-stage-caret) do
      assert attribute(view, selector, "class") =~ ~r/\b(h-8|size-8)\b/, selector
    end

    assert [_one, _two | _rest] = view |> query("header [data-role=pb-divider]") |> Enum.to_list()
  end
end
