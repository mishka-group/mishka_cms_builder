# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindHostFlowsTest do
  @moduledoc """
  The builder page's own flows for an editor kind (the workflow editor's second pass), on a test
  kind that answers every callback (`MishkaCmsBuilder.Test.StageKind`): the History sheet and
  "Go back to here", named drafts, publish, looking at a snapshot, the editable Code view and the
  code drawer, Preview, and the keys that reach each. Every gate is a plugin the test registers.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Clipboard
  alias MishkaCmsBuilder.KindDraftName
  alias MishkaCmsBuilderWeb.Live.KindCode
  alias MishkaCmsBuilderWeb.Live.KindHost
  alias MishkaCmsBuilder.Test.StageKind

  @path "/admin/dashboard/runtime/builder/test.stage/demo"

  defp register!(plugin, event) do
    {:ok, _} =
      Event.write(%{name: plugin, event: event, extension: :mishka_installer, status: :started})

    :ok = EventHandler.do_compile(event, :start, false)
    on_exit(fn -> Event.unregister(:name, plugin, false) end)
  end

  setup do
    register!(StageKind.Plugin, "builder:kinds")
    register!(StageKind.Drafts, "builder:sheet:tabs")

    for event <- ~w(builder:draft:before_save builder:draft:after_save builder:code:before_apply
                    builder:save:before builder:save:after builder:publish:after
                    builder:preview:document),
        do: register!(StageKind.Gate, event)

    Process.register(self(), StageKind.Document.waiter())

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    :ok
  end

  # WHAT THE PAGE HOLDS, where the kind chrome does not draw it yet: the Code view's state, the
  # drawer's, the stage's words and the open rail tab.
  defp held(view, key),
    do:
      view.pid
      |> :sys.get_state()
      |> Map.fetch!(:socket)
      |> Map.fetch!(:assigns)
      |> Map.fetch!(key)

  defp session(view), do: held(view, :session)
  defp stored(view), do: elem(DocumentSession.fetch(session(view).token), 1)
  defp label(view, id), do: Graph.get(stored(view).document, id).label

  defp place(view),
    do:
      view
      |> element("#pb-graph")
      |> render_hook("graph_place", %{"id" => "done", "x" => 900, "y" => 700})

  defp done_at(view), do: Graph.get(stored(view).document, "done") |> Map.take([:x, :y])

  defp edit(view, id, label) do
    {:ok, _session} =
      DocumentSession.apply_op(session(view).token, %{
        "kind" => "rename",
        "id" => id,
        "label" => label
      })

    render(view)
  end

  describe "the History sheet" do
    test "lists the session's steps, and Go back to here moves the canvas", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      edit(view, "fetch", "One")
      edit(view, "save", "Two")
      edit(view, "mail", "Three")

      render_hook(view, "open_sheet", %{"tab" => "history"})
      assert has_element?(view, "#pb-kind-sheet-history-3[data-current=true]")
      assert has_element?(view, "#pb-kind-sheet-history-1[data-current=false]")
      assert has_element?(view, "#pb-kind-sheet-tab-drafts")

      view |> element("#pb-kind-sheet-go-1") |> render_click()

      assert label(view, "fetch") == "One"
      refute label(view, "save") == "Two"
      assert has_element?(view, "#pb-kind-sheet-history-3[data-undone=true]")

      render_hook(view, "redo", %{})
      assert label(view, "save") == "Two"
    end

    test "a note is a row with no number and no Go back to here", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      edit(view, "fetch", "One")
      {:ok, _session} = DocumentSession.note(session(view).token, "Renamed to Demo two")
      render(view)

      render_hook(view, "open_sheet", %{"tab" => "history"})

      assert has_element?(
               view,
               "[data-testid=kind-history-row][data-note]",
               "Renamed to Demo two"
             )

      assert has_element?(view, "#pb-kind-sheet-history-1")
      refute has_element?(view, "[data-note] button")
    end

    test "a plugin's tab is drawn with what it is handed", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      html = render_hook(view, "open_sheet", %{"tab" => "drafts"})

      assert has_element?(view, "#stage-drafts-tab[data-editable=true]", "demo")
      assert html =~ "History and versions"
      render_hook(view, "close_sheet", %{})
      refute has_element?(view, "#pb-kind-sheet")
    end

    test "a press beside the sheet closes it, on any tab",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_hook(view, "open_sheet", %{"tab" => "drafts"})
      assert has_element?(view, "#stage-drafts-name")
      press_outside(view, "#pb-kind-sheet > section")
      refute has_element?(view, "#pb-kind-sheet")

      render_hook(view, "open_sheet", %{"tab" => "versions"})
      press_outside(view, "#pb-kind-sheet > section")
      refute has_element?(view, "#pb-kind-sheet")
    end

    test "a LiveComponent tab gets an id of its own, not its button's", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_hook(view, "open_sheet", %{"tab" => "versions"})

      assert has_element?(view, "#pb-kind-sheet-body-versions[data-role=stage-versions-tab]")
      assert has_element?(view, "button#pb-kind-sheet-tab-versions")

      assert view
             |> render()
             |> LazyHTML.from_fragment()
             |> LazyHTML.query("#pb-kind-sheet-tab-versions")
             |> Enum.count() == 1
    end
  end

  describe "what is typed in a window" do
    @question "#pb-kind-question [data-role=gervaz-question]"
    @window "#pb-kind-window"

    defp typed_draft(conn) do
      {:ok, view, _html} = live(conn, @path)
      render_hook(view, "shortcut", %{"key" => "save"})

      view
      |> form("#pb-kind-window form", %{"form" => %{"name" => "Before the loop"}})
      |> render_change()

      view
    end

    defp answer(view, "confirm"),
      do: view |> element("#{@question} [role=alertdialog]") |> render_submit()

    defp answer(view, "cancel"),
      do: view |> element("#{@question} [data-role=gervaz-question-cancel]") |> render_click()

    test "is asked about before the X, Cancel or Escape takes it", %{conn: conn} do
      view = typed_draft(conn)

      for close <- [
            fn -> view |> element("#{@window} button[aria-label=Close]") |> render_click() end,
            fn -> view |> element(@window) |> render_keydown(%{"key" => "Escape"}) end
          ] do
        close.()
        assert has_element?(view, @question, "Discard your changes?")
        assert has_element?(view, @window)

        answer(view, "cancel")
        refute has_element?(view, @question)
        assert has_element?(view, "#{@window} input[value='Before the loop']")
      end

      render_hook(view, "close_window", %{})
      assert has_element?(view, @question)
      answer(view, "confirm")
      refute has_element?(view, @window)
      refute has_element?(view, @question)
    end

    test "keeps its window under one Escape: the question alone hears it", %{conn: conn} do
      view = typed_draft(conn)
      render_hook(view, "close_window", %{})

      view |> element(@window) |> render_keydown(%{"key" => "Escape"})
      view |> element(@question) |> render_keydown(%{"key" => "Escape"})

      refute has_element?(view, @question)
      assert has_element?(view, @window)
    end

    test "counts for that window alone: the next one closes at once", %{conn: conn} do
      view = typed_draft(conn)
      send(view.pid, :kind_close_window)
      refute has_element?(view, @window)

      render_hook(view, "shortcut", %{"key" => "save"})
      render_hook(view, "close_window", %{})
      refute has_element?(view, @question)
      refute has_element?(view, @window)
    end

    test "a refused publish keeps the note, and closing its window asks", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      render_hook(view, "stage_publish", %{})
      send(view.pid, {:kind_publish, %{"note" => "no"}})
      assert render(view) =~ "Say what changed."

      render_hook(view, "close_window", %{})
      assert has_element?(view, @question)
      answer(view, "confirm")
      refute has_element?(view, @window)
    end

    test "a refused publish with no note closes at once", %{conn: conn} do
      StageKind.Document.may(false, :set)
      on_exit(fn -> StageKind.Document.may(true, :set) end)
      {:ok, view, _html} = live(conn, @path)
      render_hook(view, "shortcut", %{"key" => "save"})
      send(view.pid, {:kind_publish, %{"note" => " "}})

      render_hook(view, "close_window", %{})
      refute has_element?(view, @question)
      refute has_element?(view, @window)
    end

    @guard "#pb-kind-leave[phx-hook=PbLeaveGuard][data-forms=true]"
    @back %{"to" => "/admin/dashboard", "step" => true, "patch" => false}

    test "is asked about before the browser's Back takes it", %{conn: conn} do
      view = typed_draft(conn)
      assert has_element?(view, @guard <> "[data-armed=true][data-asking=false]")

      render_hook(view, "leaving", @back)
      assert has_element?(view, @question, "Discard your changes?")
      assert has_element?(view, @guard <> "[data-armed=false][data-asking=true]")

      answer(view, "cancel")
      assert has_element?(view, "#{@window} input[value='Before the loop']")

      render_hook(view, "leaving", @back)
      assert has_element?(view, @question)
      answer(view, "confirm")
      assert_push_event(view, "pb:leave-step", %{})
      refute has_element?(view, @window)
    end

    test "holds no Back while nothing is typed", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      render_hook(view, "shortcut", %{"key" => "save"})
      assert has_element?(view, @guard <> "[data-armed=false]")

      render_hook(view, "leaving", @back)
      assert_push_event(view, "pb:leave-step", %{})
      refute has_element?(view, @question)
    end

    test "in the History sheet is asked about too", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      render_hook(view, "open_sheet", %{"tab" => "history"})
      send(view.pid, {:form_dirty, "roll-back", true})

      view |> element("#pb-kind-sheet") |> render_keydown(%{"key" => "Escape"})
      assert has_element?(view, @question)
      assert has_element?(view, "#pb-kind-sheet")

      answer(view, "cancel")
      render_hook(view, "open_sheet", %{"tab" => "drafts"})
      assert has_element?(view, @question)

      answer(view, "confirm")
      assert has_element?(view, "#pb-kind-sheet-tab-drafts[aria-selected=true]")

      render_hook(view, "close_sheet", %{})
      refute has_element?(view, @question)
      refute has_element?(view, "#pb-kind-sheet")
    end
  end

  test "open_window/2 opens a rail tab's own window in the kind's, for a page that may change it",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    assert KindHost.open_window(StageKind.PublishWindow, %{typed: %{"note" => "From the rail"}}) ==
             :ok

    assert_received {:kind_open_window, _module, _params} = asked
    send(view.pid, asked)

    assert has_element?(view, "#pb-kind-window-body [data-typed]", "From the rail")
  end

  describe "named drafts" do
    test "the name form saves one through the drafts tab, between the gates", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_hook(view, "shortcut", %{"key" => "save"})
      assert has_element?(view, "[data-testid=kind-draft-window]")

      send(view.pid, {:form_saved, :create, %KindDraftName{name: "Before the loop"}})
      html = render(view)

      assert_receive {:draft_saved, "Before the loop", nil, %{nodes: [_ | _]}}
      assert_receive {:after, %{record_id: "d-Before the loop", name: "Before the loop"}}
      assert html =~ "as a named draft."
      refute has_element?(view, "[data-testid=kind-draft-window]")
    end

    test "the name stops at 60 letters and the window counts them", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      render_hook(view, "shortcut", %{"key" => "save"})

      doc = view |> render() |> LazyHTML.from_fragment()

      [input] =
        doc
        |> LazyHTML.query("[data-testid=kind-draft-window] input[maxlength]")
        |> Enum.to_list()

      assert LazyHTML.attribute(input, "maxlength") == ["60"]
      assert [name] = LazyHTML.attribute(input, "name")
      assert String.ends_with?(name, "[name]")

      [count] =
        doc
        |> LazyHTML.query("[data-testid=kind-draft-window] [phx-hook=PbCount]")
        |> Enum.to_list()

      assert LazyHTML.attribute(count, "data-max") == ["60"]
      assert LazyHTML.attribute(count, "data-field") == ["name"]
      assert LazyHTML.text(count) =~ "0 / 60"
      [holder] = LazyHTML.attribute(count, "data-for")
      assert doc |> LazyHTML.query("##{holder} input[maxlength='60']") |> Enum.count() == 1
    end

    test "a name already taken asks: Update it, or Save as a copy", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_hook(view, "draft_save_as", %{"name" => "Taken"})
      assert has_element?(view, "#pb-kind-draft-clash")

      view |> element("#pb-kind-draft-update") |> render_click()
      assert_receive {:draft_saved, "Taken", "d9", _document}

      render_hook(view, "draft_save_as", %{"name" => "Taken"})
      view |> element("#pb-kind-draft-copy") |> render_click()
      assert_receive {:draft_saved, "Taken copy", nil, _document}
    end

    test "a refusing gate and a refusing kind are said, and nothing is saved", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert render_hook(view, "draft_save_as", %{"name" => "Vetoed"}) =~ "Not that name."
      assert render_hook(view, "draft_save_as", %{"name" => "Refused"}) =~ "No drafts today."
      refute_received {:draft_saved, _name, _replace, _document}
    end

    test "opening one puts it in place as one undo step", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      edit(view, "fetch", "Mine")

      html = render_hook(view, "snapshot_use", %{"ref" => "draft:d1"})

      assert unmarked(label(view, "fetch")) == "From the draft"
      assert unmarked(html) =~ "Undo brings yours back."
      assert [%{label: ~s(Opened "Before the loop")} | _rest] = stored(view).past

      render_hook(view, "undo", %{})
      assert unmarked(label(view, "fetch")) == "Mine"
    end

    test "starting again from the live version", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      edit(view, "fetch", "Mine")

      render_hook(view, "snapshot_use", %{"ref" => "live"})

      refute label(view, "fetch") == "Mine"
      assert [%{label: "Started again from the live version"} | _rest] = stored(view).past
    end
  end

  defp drain_reads do
    receive do
      {:stage_read, _reader} -> drain_reads()
    after
      0 -> :ok
    end
  end

  describe "publish" do
    test "an error stops it with the count and opens Audit", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      edit(view, "work", "Broken")

      html = render_hook(view, "stage_publish", %{})

      assert unmarked(html) =~ "Fix 1 thing first: Broken is broken."
      assert held(view, :rail).tab == "audit"
      refute has_element?(view, "#pb-kind-window")
    end

    test "a finding pinned on a container chooses that container when pressed", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      edit(view, "work", "Broken")
      render_hook(view, "stage_publish", %{})
      audit_read(view)

      view
      |> element(~s([data-testid=audit-go][phx-value-type="container"][phx-value-id="work"]))
      |> render_click()

      assert session(view).selection == {:container, "work"}
    end

    test "the kind's form opens, and its answer publishes once", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      ref =
        :telemetry_test.attach_event_handlers(self(), [[:mishka_cms, :builder, :publish, :stop]])

      render_hook(view, "stage_publish", %{})
      assert has_element?(view, "#pb-kind-window-body", "What changed?")

      send(view.pid, {:kind_publish, %{"note" => "First"}})
      html = render(view)

      assert_receive {:published, %{nodes: [_ | _]}, %{"note" => "First"}}
      assert_receive {:after, %{section: "test.stage", stage: :live}}

      assert_receive {[:mishka_cms, :builder, :publish, :stop], ^ref, _measure,
                      %{outcome: :published}}

      assert html =~ "v1 is live."
      refute has_element?(view, "#pb-kind-window")
      refute_received {:published, _document, _params}
    end

    test "a press beside the window and its Cancel ask before the note typed in it is lost",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      render_hook(view, "stage_publish", %{})
      view |> form("#pb-kind-window-body", %{"note" => "First version"}) |> render_change()

      press_outside(view)
      press_outside(view)
      view |> element("#admin-question-dialog [phx-click=question_cancel]") |> render_click()
      refute has_element?(view, "#admin-question-dialog"), "a press on the question is its own"
      assert has_element?(view, "#pb-kind-window-body textarea", "First version")
      refute_received {:published, _document, _params}

      view |> element("#pb-kind-window-body button", "Cancel") |> render_click()
      view |> element("#admin-question-dialog") |> render_submit()
      refute has_element?(view, "#pb-kind-window")
    end

    test "a change the save refused stops it, the button and the window's answer alike",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      render_hook(view, "stage_publish", %{})
      assert has_element?(view, "#pb-kind-window-body", "What changed?")

      edit(view, "work", "Unsaved")
      settled(view)
      assert render(view) =~ "The gate keeps this unsaved."

      send(view.pid, {:kind_publish, %{"note" => "Late"}})
      html = render(view)

      assert html =~ "The last change is not saved yet, so nothing was published."
      assert has_element?(view, "#pb-kind-window-body [data-typed]", "Late")

      send(view.pid, :kind_close_window)
      html = render_hook(view, "stage_publish", %{})

      assert html =~ "The last change is not saved yet, so nothing was published."
      refute has_element?(view, "#pb-kind-window")
      refute_received {:published, _document, _params}
    end

    test "a refusing plugin and a refusing kind are said", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      send(view.pid, {:kind_publish, %{"note" => "no"}})
      assert render(view) =~ "Say what changed."

      register!(StageKind.PublishGate, "builder:publish:before")

      ref =
        :telemetry_test.attach_event_handlers(self(), [[:mishka_cms, :builder, :publish, :stop]])

      send(view.pid, {:kind_publish, %{"note" => "Fine"}})
      assert render(view) =~ "The gate refuses to publish."

      assert_receive {[:mishka_cms, :builder, :publish, :stop], ^ref, _measure,
                      %{outcome: :refused, reason: "The gate refuses to publish."}}

      refute_received {:published, _document, _params}
    end

    test "a refused publish keeps the window open with what was typed", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_hook(view, "stage_publish", %{})
      send(view.pid, {:kind_publish, %{"note" => "no"}})

      assert render(view) =~ "Say what changed."
      assert has_element?(view, "#pb-kind-window-body [data-typed]", "no")
      assert held(view, :window).params.refused == "Say what changed."
      refute_received {:published, _document, _params}
    end

    test "someone the kind's stage may refuses sees no publish, and a publish is refused",
         %{conn: conn} do
      StageKind.Document.may(false, :set)
      on_exit(fn -> StageKind.Document.may(true, :set) end)
      {:ok, view, _html} = live(conn, @path)

      assert has_element?(view, "#pb-kind-stage-main[disabled]")
      assert has_element?(view, "#pb-kind-stage[data-state=locked]")
      refute has_element?(view, "#pb-kind-stage-publish")
      assert has_element?(view, "#pb-kind-stage-caret")

      refute Enum.any?(
               KindHost.commands(held(view, :kind_host).commands, held(view, :may_publish?)),
               &(&1.config[:event] == "stage_publish")
             )

      html = render_hook(view, "stage_publish", %{})
      assert html =~ "You may change this draft, but not publish it."
      refute has_element?(view, "#pb-kind-window")

      send(view.pid, {:kind_publish, %{"note" => "Sneaky"}})
      assert render(view) =~ "not publish it"
      refute_received {:published, _document, _params}
    end

    test "the Audit says who publishes as the page knows it now, read again with the stage",
         %{conn: conn} do
      StageKind.Document.may(false, :set)
      on_exit(fn -> StageKind.Document.may(true, :set) end)
      {:ok, view, _html} = live(conn, @path)
      render_hook(view, "set_rail_tab", %{"tab" => "audit"})

      assert has_element?(
               view,
               "#pb-kind-checks-note",
               "You may change this draft, but not publish it."
             )

      StageKind.Document.may(true, :set)
      KindHost.refresh_stage(view.pid)
      settled(view)

      refute has_element?(view, "#pb-kind-checks-note")
    end

    test "a person made a publisher while the page is open finds Publish in ⌘K", %{conn: conn} do
      StageKind.Document.may(false, :set)
      on_exit(fn -> StageKind.Document.may(true, :set) end)
      {:ok, view, _html} = live(conn, @path)
      render_hook(view, "shortcut", %{"key" => "command"})
      refute has_element?(view, "#pb-command [id^=pb-cmd-][phx-click*=stage_publish]")

      StageKind.Document.may(true, :set)
      KindHost.refresh_stage(view.pid)
      settled(view)

      assert has_element?(view, "#pb-command [id^=pb-cmd-][phx-click*=stage_publish]")
    end

    test "everyone may publish while the stage may says yes", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert has_element?(view, "#pb-kind-stage-main")
      assert has_element?(view, "#pb-kind-stage-publish")

      assert Enum.any?(
               KindHost.commands(held(view, :kind_host).commands, held(view, :may_publish?)),
               &(&1.config[:event] == "stage_publish")
             )
    end

    test "a window that renamed the record puts the new title in place", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      KindHost.retitle("A new name", view.pid)

      assert has_element?(view, "#pb-kind-title", "A new name")
      assert page_title(view) =~ "A new name"
    end

    test "the stage's words are the kind's", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      assert %{label: "Publish v3", pill: "v3 draft · v2 live"} =
               held(view, :stage)
    end

    test "the stage's words are read again after a save, a snapshot used and a tab's ask",
         %{conn: conn} do
      on_exit(fn -> StageKind.Document.say(nil, nil) end)
      {:ok, view, _html} = live(conn, @path)

      StageKind.Document.say("Publish v4", "v4 draft · v3 live")
      edit(view, "work", "Saved")
      settled(view)
      assert %{label: "Publish v4", pill: "v4 draft · v3 live"} = held(view, :stage)

      StageKind.Document.say("Publish v5", nil)
      render_hook(view, "snapshot_use", %{"ref" => "live"})
      settled(view)
      assert %{label: "Publish v5"} = held(view, :stage)

      StageKind.Document.say("Published", "v5 live")
      KindHost.refresh_stage(view.pid)
      settled(view)
      assert %{label: "Published", pill: "v5 live"} = held(view, :stage)
    end

    test "the stage is read once for its words, pill, look and may, off the page", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      page = view.pid
      assert_received {:stage_read, ^page}
      drain_reads()

      edit(view, "work", "Saved")
      settled(view)

      assert_received {:stage_read, reader}
      refute reader == view.pid
      refute_received {:stage_read, _again}
    end
  end

  describe "saving" do
    test "runs builder:save:before and after around the kind's save", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      edit(view, "work", "Saved")
      settled(view)
      assert_receive {:saved, _document}
      assert_receive {:after, %{section: "test.stage", stage: :draft}}

      edit(view, "work", "Unsaved")
      settled(view)
      assert render(view) =~ "The gate keeps this unsaved."
    end
  end

  describe "looking at a snapshot" do
    test "draws it read-only, refuses changes and goes back to the draft", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_hook(view, "snapshot_look", %{"ref" => "version:v2"})
      assert has_text?(view, "[data-testid=kind-looking-bar]", "v2")
      # The sentence wraps on a narrow canvas and is never cut.
      refute has_element?(view, "[data-testid=kind-looking-bar] .truncate", "You are looking")
      assert Graph.get(session(view).document, "fetch").label == "From v2"

      before = done_at(view)
      html = place(view)
      assert unmarked(html) =~ "You are looking at v2. Go back to the draft to change it."
      assert done_at(view) == before
      refute unmarked(label(view, "fetch")) == "From v2"

      render_hook(view, "undo", %{})
      render_hook(view, "snapshot_leave", %{})

      refute has_element?(view, "[data-testid=kind-looking-bar]")
      assert Graph.get(session(view).document, "fetch").label == label(view, "fetch")
      refute unmarked(label(view, "fetch")) == "From v2"
    end

    test "a snapshot the kind cannot open is said", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      assert render_hook(view, "snapshot_look", %{"ref" => "draft:gone"}) =~ "That draft is gone."
    end
  end

  describe "the Code view" do
    defp code_text(labels), do: Jason.encode!(%{"labels" => labels})
    defp code_view(view), do: held(view, :code_view)

    test "the editor draws the text, the findings with their lines, and Apply only when writable" do
      html =
        render_component(&KindCode.editor/1, %{
          text: ~s({"a": 1}),
          language: "json",
          writable?: true,
          findings: [%{message: "Line two is wrong.", line: 2, target: nil}]
        })

      assert html =~ "pb-kind-code-apply"
      assert html =~ ~s(data-line="2")
      assert html =~ "Line two is wrong."
      assert html =~ ~s(data-marks="[{&quot;line&quot;:2)
      assert html =~ ~s(download="document.json")

      watcher = render_component(&KindCode.editor/1, %{text: "{}", language: "json"})
      refute watcher =~ "pb-kind-code-apply"
      assert watcher =~ ~s(data-readonly="true")
    end

    test "valid code replaces the document as one undo step", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?view=code")

      assert %{writable?: true, language: "json"} =
               held(view, :code_view)

      render_hook(view, "code_apply", %{"text" => code_text(%{"fetch" => "Typed"})})

      assert label(view, "fetch") == "Typed"
      assert %{said: "Applied." <> _rest, findings: []} = code_view(view)
      assert [%{label: "Edited the code"}] = stored(view).past

      render_hook(view, "undo", %{})
      refute label(view, "fetch") == "Typed"
    end

    test "code that cannot be read is listed with its line, and nothing changes", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?view=code")
      before = stored(view).document

      render_hook(view, "code_apply", %{"text" => ~s({"labels": {"ghost": "x"}})})

      assert [%{message: ~s(Step "ghost" is not on the canvas.), line: 1}] =
               code_view(view).findings

      render_hook(view, "code_apply", %{"text" => "{"})
      assert [%{line: 2}] = code_view(view).findings

      assert stored(view).document == before
      assert stored(view).past == []
    end

    test "a refusing plugin keeps the document", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?view=code")

      render_hook(view, "code_apply", %{"text" => code_text(%{"fetch" => "veto"})})

      assert [%{message: "The gate refuses this code."}] = code_view(view).findings
      refute label(view, "fetch") == "veto"
    end

    test "leaving unapplied code asks first; throwing it away switches the view", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?view=code")

      render_hook(view, "code_leave", %{"to" => "canvas"})
      assert has_element?(view, "#pb-kind-code-ask")

      render_hook(view, "code_stay", %{})
      refute has_element?(view, "#pb-kind-code-ask")

      render_hook(view, "code_leave", %{"to" => "canvas"})
      view |> element("#pb-kind-code-ask-discard") |> render_click()

      refute has_element?(view, "#pb-kind-code-ask")
      assert session(view).view == :canvas
    end

    test "Apply from the question applies, then opens the view", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?view=code")

      render_hook(view, "code_apply", %{
        "text" => code_text(%{"fetch" => "Then"}),
        "then" => "outline"
      })

      assert label(view, "fetch") == "Then"
      assert session(view).view == :outline
    end

    defp box(view) do
      view
      |> element("#pb-kind-code-form [phx-hook=PbCodeEditor]")
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.attribute("id")
    end

    test "a change made elsewhere leaves the box with what is typed in it", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?view=code")
      drawn = box(view)
      render_hook(view, "code_typed", %{"typed" => true})
      refute has_element?(view, "#pb-kind-code-behind")

      assert {:ok, _session} = rename(view, "fetch", "From another tab")
      assert has_element?(view, "#pb-kind-code-behind", "Your text is kept")
      assert box(view) == drawn

      render_hook(view, "code_apply", %{"text" => "{"})
      assert has_element?(view, "#pb-kind-code-findings")
      assert box(view) == drawn

      view |> element("#pb-kind-code-discard") |> render_click()
      refute has_element?(view, "#pb-kind-code-behind")
      refute box(view) == drawn
      assert has_element?(view, "#pb-kind-code-form textarea", "From another tab")
    end

    test "Apply puts what was typed over a change made elsewhere", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?view=code")
      render_hook(view, "code_typed", %{"typed" => true})
      assert {:ok, _session} = rename(view, "fetch", "From another tab")

      render_hook(view, "code_apply", %{"text" => code_text(%{"fetch" => "Typed"})})

      assert label(view, "fetch") == "Typed"
      refute has_element?(view, "#pb-kind-code-behind")
      assert has_element?(view, "#pb-kind-code-form textarea", "Typed")
    end

    test "a change made elsewhere is drawn while nothing is typed", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?view=code")
      render_hook(view, "code_typed", %{"typed" => true})
      render_hook(view, "code_typed", %{"typed" => false})
      drawn = box(view)

      assert {:ok, _session} = rename(view, "fetch", "From another tab")
      refute has_element?(view, "#pb-kind-code-behind")
      refute box(view) == drawn
      assert has_element?(view, "#pb-kind-code-form textarea", "From another tab")
    end

    test "the browser asks about text that is not applied only on a page that may hold some", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, @path <> "?view=code")
      assert has_element?(view, "#pb-kind-leave[data-unapplied]")

      render_hook(view, "set_view", %{"view" => "canvas"})
      refute has_element?(view, "#pb-kind-leave[data-unapplied]")
    end

    test "while a snapshot is looked at the code is read only", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path <> "?view=code")
      render_hook(view, "snapshot_look", %{"ref" => "version:v2"})

      assert %{writable?: false} = held(view, :code_view)
      render_hook(view, "code_apply", %{"text" => code_text(%{"fetch" => "No"})})
      refute label(view, "fetch") == "No"
    end
  end

  describe "a form beside the canvas" do
    defp rename(view, id, label),
      do:
        DocumentSession.apply_op(
          session(view).token,
          %{"kind" => "rename", "id" => id, "label" => label},
          page: view.pid
        )

    test "changes nothing while a snapshot is looked at, and changes again after", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      render_hook(view, "snapshot_look", %{"ref" => "version:v2"})
      before = label(view, "fetch")

      assert {:error, told} = rename(view, "fetch", "From a form")
      assert unmarked(told) == "You are looking at v2. Go back to the draft to change it."

      assert label(view, "fetch") == before

      render_hook(view, "snapshot_leave", %{})
      assert {:ok, _session} = rename(view, "fetch", "From a form")
      assert unmarked(label(view, "fetch")) == "From a form"
    end

    test "changes nothing while a preview runs", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      render_hook(view, "preview_toggle", %{})
      assert_receive {:preview, :start, _params}
      before = label(view, "fetch")

      assert {:error, "Nothing can change while this runs. " <> _way_back} =
               rename(view, "fetch", "From a form")

      assert label(view, "fetch") == before

      render_hook(view, "preview_toggle", %{})
      assert {:ok, _session} = rename(view, "fetch", "From a form")
    end
  end

  describe "the code drawer" do
    test "says how to choose, then applies only the chosen part", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_hook(view, "shortcut", %{"key" => "code"})
      assert %{open?: true, target: nil} = held(view, :part_code)

      render_hook(view, "select", %{"type" => "node", "id" => "fetch"})
      assert %{text: text} = held(view, :part_code)
      assert text =~ "label"

      before = stored(view).document

      render_hook(view, "part_code_apply", %{
        "part_type" => "node",
        "part_id" => "fetch",
        "text" => ~s({"label": "Only me"})
      })

      after_apply = stored(view).document
      assert Graph.get(after_apply, "fetch").label == "Only me"
      assert %{after_apply | nodes: []} == %{before | nodes: []}
      assert length(stored(view).past) == 1
      assert has_element?(view, "#pb-kind-code-drawer-said", "Applied.")

      render_hook(view, "select", %{"type" => "node", "id" => "save"})
      refute has_element?(view, "#pb-kind-code-drawer-said")
      render_hook(view, "select", %{"type" => "node", "id" => "fetch"})

      render_hook(view, "part_code_apply", %{
        "part_type" => "node",
        "part_id" => "fetch",
        "text" => "nope"
      })

      assert %{findings: [%{line: 1}]} = held(view, :part_code)
      refute has_element?(view, "#pb-kind-code-drawer-said")
    end
  end

  describe "Preview" do
    test "starts through the gate, follows its topic, refuses changes and stops", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_hook(view, "shortcut", %{"key" => "preview"})
      assert_receive {:preview, :start, %{"source" => "gate"}}
      assert has_element?(view, "[data-testid=kind-preview-bar]", "Sandbox run started.")

      Phoenix.PubSub.broadcast(MishkaCmsCore.PubSub, StageKind.Document.topic(), {:line, "Fetch"})
      assert has_element?(view, "#pb-kind-preview-bar-line", "Fetch")

      before = done_at(view)
      assert place(view) =~ "Nothing can change while this runs."
      assert done_at(view) == before

      render_hook(view, "preview_toggle", %{})
      assert_receive {:preview, :stop, %{"source" => "gate"}}
      refute has_element?(view, "[data-testid=kind-preview-bar]")
      refute has_element?(view, "#flash-error", "Nothing can change while this runs.")

      Phoenix.PubSub.broadcast(MishkaCmsCore.PubSub, StageKind.Document.topic(), {:line, "Later"})
      render(view)
      assert held(view, :overlay)[:line] == "Fetch"

      place(view)
      refute done_at(view) == before
    end

    test "a kind that asks first opens its form again on the next press; Back to editing leaves",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, "/admin/dashboard/runtime/builder/test.asking/demo")
      press = fn -> view |> element("#pb-kind-preview") |> render_click() end
      form = "#pb-kind-window [data-role=preview-form]"

      press.()
      assert has_element?(view, form)
      send(view.pid, {:kind_preview, %{"topic" => "One"}})
      assert has_element?(view, "[data-testid=kind-preview-bar]")
      refute has_element?(view, form)

      press.()
      assert_receive {:preview, :stop, _params}
      refute has_element?(view, "[data-testid=kind-preview-bar]")
      assert has_element?(view, form)

      send(view.pid, {:kind_preview, %{"topic" => "Two"}})
      assert_receive {:preview, :start, %{"topic" => "Two"}}
      view |> element("#pb-kind-preview-bar-back") |> render_click()
      assert_receive {:preview, :stop, _params}
      refute has_element?(view, "[data-testid=kind-preview-bar]")
      refute has_element?(view, form)
    end

    test "an error stops it before it starts", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      edit(view, "work", "Broken")

      assert unmarked(render_hook(view, "preview_toggle", %{})) =~
               "Fix 1 thing first: Broken is broken."

      refute_received {:preview, :start, _params}
    end

    test "a warning that holds the publish is counted as one to fix, and the preview starts", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, @path)
      edit(view, "work", "Untried")

      assert has_element?(view, "#pb-kind-problems", "1 to fix")
      assert has_element?(view, "#pb-kind-stage[data-state=blocked]")

      render_hook(view, "preview_toggle", %{})
      assert_receive {:preview, :start, _params}
    end
  end

  describe "a refused open" do
    test "lands where the kind's load says, with its sentence", %{conn: conn} do
      assert {:error, {:redirect, %{to: "/admin/dashboard/list", flash: flash}}} =
               live(conn, "/admin/dashboard/runtime/builder/test.stage/elsewhere")

      assert flash["error"] == "Not one you may open."
    end

    test "a back that leaves the site lands on the dashboard", %{conn: conn} do
      assert {:error, {:redirect, %{to: "/admin/dashboard"}}} =
               live(conn, "/admin/dashboard/runtime/builder/test.stage/away")
    end
  end

  describe "the mount-time events" do
    test "the kept copy and the kept panes touch only their own state, the overlay stays",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      send(view.pid, {:line, "Fetch"})
      render(view)

      token =
        Clipboard.sign(
          MishkaCmsBuilder.TestEndpoint,
          {"clip_kept", %{containers: [], nodes: [], edges: []}},
          %{
            user_id: held(view, :current_user).id,
            kind: "test.stage",
            site_id: session(view).site_id
          }
        )

      render_hook(view, "clip_restore", %{"token" => token})
      render_hook(view, "panes", %{"rail_width" => 400, "left_hidden" => true})

      assert held(view, :overlay)[:line] == "Fetch"
      assert {"clip_kept", _clip} = held(view, :clip)
      assert held(view, :rail).width == 400
    end
  end

  describe "the clipboard kept in the browser" do
    @demo "/admin/dashboard/runtime/builder/builder.graph_demo/demo"
    @other "/admin/dashboard/runtime/builder/builder.graph_demo/other"

    setup do
      register!(MishkaCmsBuilder.Dev.GraphDemo.Kinds, "builder:kinds")
    end

    defp copied_token(view) do
      render_click(view, "select", %{"type" => "container", "id" => "check"})
      render_hook(view, "shortcut", %{"key" => "copy"})
      assert_push_event(view, "pb:clip", %{token: token})
      token
    end

    # One character of the middle is another one. The last characters would not do: the end of the
    # token may already be what is put there, or hold bits that base64 leaves out, and the token is
    # then the one that was signed.
    defp tampered(token) do
      {start, <<char, rest::binary>>} = String.split_at(token, div(byte_size(token), 2))
      other = if char == ?A, do: ?B, else: ?A
      <<start::binary, other, rest::binary>>
    end

    defp checks(view), do: Enum.count(stored(view).document.containers, &(&1.label =~ "Check"))

    test "a copy pastes after a fresh mount, into another document of the same kind",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @demo)
      token = copied_token(view)

      {:ok, other, _html} = live(conn, @other)
      before = checks(other)
      render_hook(other, "clip_restore", %{"token" => token})
      render_hook(other, "shortcut", %{"key" => "paste"})

      assert checks(other) == before + 1
    end

    test "the token handed with ⌘V pastes on its own", %{conn: conn} do
      {:ok, view, _html} = live(conn, @demo)
      token = copied_token(view)

      {:ok, other, _html} = live(conn, @other)
      before = checks(other)
      render_hook(other, "shortcut", %{"key" => "paste", "clip_token" => token})

      assert checks(other) == before + 1
    end

    test "a tampered token, or one signed for someone else or another kind, pastes nothing",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @demo)
      token = copied_token(view)
      kept = held(view, :clip)

      {:ok, other, _html} = live(conn, @other)
      before = checks(other)

      tampered = tampered(token)
      render_hook(other, "clip_restore", %{"token" => tampered})
      assert held(other, :clip) == nil

      someone =
        Clipboard.sign(MishkaCmsBuilder.TestEndpoint, kept, %{
          user_id: Ecto.UUID.generate(),
          kind: "builder.graph_demo"
        })

      render_hook(other, "clip_restore", %{"token" => someone})
      assert held(other, :clip) == nil

      other_kind =
        Clipboard.sign(MishkaCmsBuilder.TestEndpoint, kept, %{
          user_id: held(other, :current_user).id,
          kind: "test.stage"
        })

      html = render_hook(other, "shortcut", %{"key" => "paste", "clip_token" => other_kind})
      assert html =~ "There is nothing to paste."
      assert checks(other) == before
    end

    test "a copy is sealed: the browser cannot read it, and one made in another site pastes nothing",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @demo)
      token = copied_token(view)
      kept = held(view, :clip)

      readable? =
        token
        |> String.split(".")
        |> Enum.any?(fn part ->
          case Base.url_decode64(part, padding: false) do
            {:ok, bytes} -> bytes =~ "Check"
            :error -> false
          end
        end)

      refute readable?

      {:ok, other, _html} = live(conn, @other)
      before = checks(other)

      elsewhere =
        Clipboard.sign(MishkaCmsBuilder.TestEndpoint, kept, %{
          user_id: held(other, :current_user).id,
          kind: "builder.graph_demo",
          site_id: Ecto.UUID.generate()
        })

      html = render_hook(other, "shortcut", %{"key" => "paste", "clip_token" => elsewhere})
      assert html =~ "There is nothing to paste."
      assert checks(other) == before
    end

    test "a copy too large to keep stays in the page and is never taken back" do
      owner = %{user_id: "u1", kind: "builder.graph_demo", site_id: nil}

      big = %{
        containers: [],
        nodes: [%{id: "n", label: String.duplicate("x", 70_000)}],
        edges: []
      }

      token = Clipboard.sign(MishkaCmsBuilder.TestEndpoint, {"big", big}, owner)

      refute Clipboard.keepable?(token)
      assert Clipboard.verify(MishkaCmsBuilder.TestEndpoint, token, owner) == :error

      small = Clipboard.sign(MishkaCmsBuilder.TestEndpoint, {"small", %{big | nodes: []}}, owner)

      assert {:ok, {"small", _clip}} =
               Clipboard.verify(MishkaCmsBuilder.TestEndpoint, small, owner)
    end
  end

  describe "telemetry" do
    test "a code apply is a span with its outcome", %{conn: conn} do
      events = [[:mishka_cms, :builder, :code, :apply, :stop]]
      ref = :telemetry_test.attach_event_handlers(self(), events)
      {:ok, view, _html} = live(conn, @path)
      id = session(view).resource_id

      render_hook(view, "set_view", %{"view" => "code"})
      render_hook(view, "code_apply", %{"text" => "not json"})

      assert_received {[:mishka_cms, :builder, :code, :apply, :stop], ^ref, %{duration: _},
                       %{kind: "test.stage", resource_id: ^id, outcome: :refused}}

      text = Jason.encode!(%{"labels" => %{"fetch" => "Fetched"}})
      render_hook(view, "code_apply", %{"text" => text})

      assert_received {[:mishka_cms, :builder, :code, :apply, :stop], ^ref, _measure,
                       %{kind: "test.stage", resource_id: ^id, outcome: :applied}}
    end

    test "a preview tells when it started and how long it ran", %{conn: conn} do
      events = [
        [:mishka_cms, :builder, :preview, :started],
        [:mishka_cms, :builder, :preview, :stopped]
      ]

      ref = :telemetry_test.attach_event_handlers(self(), events)
      {:ok, view, _html} = live(conn, @path)
      id = session(view).resource_id

      render_hook(view, "preview_toggle", %{})

      assert_received {[:mishka_cms, :builder, :preview, :started], ^ref, %{system_time: _},
                       %{kind: "test.stage", resource_id: ^id, outcome: :started}}

      render_hook(view, "preview_toggle", %{})

      assert_received {[:mishka_cms, :builder, :preview, :stopped], ^ref, %{duration: duration},
                       %{kind: "test.stage", resource_id: ^id, outcome: :stopped}}

      assert duration >= 0
    end

    test "a named draft's save is told with its outcome", %{conn: conn} do
      ref =
        :telemetry_test.attach_event_handlers(self(), [[:mishka_cms, :builder, :draft, :saved]])

      {:ok, view, _html} = live(conn, @path)
      id = session(view).resource_id

      send(view.pid, {:form_saved, :create, %KindDraftName{name: "Told"}})
      render(view)

      assert_received {[:mishka_cms, :builder, :draft, :saved], ^ref, %{count: 1},
                       %{kind: "test.stage", resource_id: ^id, outcome: :saved}}

      send(view.pid, {:form_saved, :create, %KindDraftName{name: "Taken"}})
      render(view)

      assert_received {[:mishka_cms, :builder, :draft, :saved], ^ref, _measure,
                       %{kind: "test.stage", resource_id: ^id, outcome: :clash}}
    end

    test "a paste is told with what it added", %{conn: conn} do
      register!(MishkaCmsBuilder.Dev.GraphDemo.Kinds, "builder:kinds")

      ref =
        :telemetry_test.attach_event_handlers(self(), [[:mishka_cms, :builder, :graph, :pasted]])

      {:ok, view, _html} = live(conn, "/admin/dashboard/runtime/builder/builder.graph_demo/told")
      id = session(view).resource_id

      html = render_hook(view, "shortcut", %{"key" => "paste"})
      assert html =~ "There is nothing to paste."

      assert_received {[:mishka_cms, :builder, :graph, :pasted], ^ref, %{nodes: 0},
                       %{kind: "builder.graph_demo", resource_id: ^id, outcome: :refused}}

      render_click(view, "select", %{"type" => "container", "id" => "check"})
      render_hook(view, "shortcut", %{"key" => "copy"})
      render_hook(view, "shortcut", %{"key" => "paste"})

      assert_received {[:mishka_cms, :builder, :graph, :pasted], ^ref,
                       %{containers: 1, nodes: nodes},
                       %{kind: "builder.graph_demo", resource_id: ^id, outcome: :pasted}}

      assert nodes > 0
    end
  end

  describe "the keys" do
    test "? opens the shortcuts, ⌘F opens Layers, and the canvas's keys reach it", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_hook(view, "shortcut", %{"key" => "help"})
      assert has_element?(view, "#pb-kind-shortcuts [data-testid=kind-shortcut]", "⌘P")

      for key <- ["⌘G", "⇧⌘G", "⇧↵", "F2", "⇧ ← ↑ → ↓"],
          do: assert(has_element?(view, "#pb-kind-shortcuts [data-testid=kind-shortcut]", key))

      render_hook(view, "close_shortcuts", %{})
      refute has_element?(view, "#pb-kind-shortcuts")

      render_hook(view, "shortcut", %{"key" => "find"})
      assert has_element?(view, "#pb-rail-layers[aria-selected=true]")
      assert_push_event(view, "pb:focus", %{to: "[data-kind-find]"})

      for key <- ~w(copy cut paste duplicate select_all),
          do: assert(render_hook(view, "shortcut", %{"key" => key}) =~ "pb-root")
    end

    test "a view button's own empty value does not hide the view it names", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)

      render_hook(view, "set_view", %{"value" => "", "view" => "code"})
      assert session(view).view == :code

      render_hook(view, "set_view", %{"value" => "outline"})
      assert session(view).view == :outline
    end

    test "set_left_tab opens only a tab the left panel has", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      first = held(view, :left_tab)

      render_hook(view, "set_left_tab", %{"tab" => "layers"})
      assert held(view, :left_tab) == first
    end
  end

  describe "what the canvas says when nothing may change" do
    defp said(view) do
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#pb-graph")
      |> LazyHTML.attribute("data-note-watching")
      |> hd()
      |> unmarked()
    end

    test "names the running try, with the way back to editing", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      refute has_element?(view, "#pb-graph-note-way")

      render_hook(view, "preview_toggle", %{})
      assert has_element?(view, "#pb-graph[data-editable=false]")

      assert said(view) ==
               "Nothing can change while this runs. Press \"Back to editing\" to change it."

      assert has_element?(view, "#pb-graph-note-way[data-graph-note-way]", "Back to editing")
      view |> element("#pb-graph-note-way") |> render_click()

      assert has_element?(view, "#pb-graph[data-editable=true]")
      refute has_element?(view, "[data-testid=kind-preview-bar]")
      refute has_element?(view, "#pb-graph-note-way")
    end

    test "names the old version looked at, with the way back to the draft", %{conn: conn} do
      {:ok, view, _html} = live(conn, @path)
      render_hook(view, "snapshot_look", %{"ref" => "version:v2"})

      assert said(view) == "You are looking at v2. Go back to the draft to change it."
      view |> element("#pb-graph-note-way", "Back to the draft") |> render_click()

      assert has_element?(view, "#pb-graph[data-editable=true]")
      refute has_element?(view, "#pb-graph-note-way")
    end
  end

  describe "a watcher" do
    setup do
      register!(MishkaCmsBuilder.Test.HeldKind.Plugin, "builder:kinds")
      on_exit(fn -> MishkaCmsBuilder.Test.HeldKind.Document.forget("demo") end)

      Phoenix.PubSub.subscribe(
        MishkaCmsCore.PubSub,
        MishkaCmsBuilder.Hold.topic("test.held", "demo")
      )

      :ok
    end

    test "cannot go back in the history, publish or preview", %{conn: conn, site: site} do
      path = "/admin/dashboard/runtime/builder/test.held/demo"
      {:ok, first, _html} = live(conn, path)
      assert_receive {:builder_hold, %{reason: :claimed}}
      edit(first, "fetch", "Held")

      other = narrow_conn(site, ["admin:dashboard:runtime:page"])
      {:ok, second, _html} = live(other, path)
      assert has_element?(second, "#pb-kind-watching")

      render_hook(second, "history_go", %{"index" => "0"})
      assert flashes(second) =~ "You are watching: ask them to finish"
      assert label(first, "fetch") == "Held"

      render_hook(second, "open_sheet", %{"tab" => "history"})
      refute has_element?(second, "#pb-kind-sheet-go-0")
    end

    test "a library press or drop is refused with who is editing, and the editor's drop still lands",
         %{conn: conn, site: site} do
      path = "/admin/dashboard/runtime/builder/test.held/demo"
      {:ok, first, _html} = live(conn, path)
      assert_receive {:builder_hold, %{reason: :claimed}}
      nodes = length(stored(first).document.nodes)

      other = narrow_conn(site, ["admin:dashboard:runtime:page"])
      {:ok, second, _html} = live(other, path)
      settled(second)
      assert has_element?(second, "#pb-kind-watching")

      second |> element("#pb-kind-entry-steps-log") |> render_click()
      assert flashes(second) =~ "is editing this. You are watching: ask them to finish"
      assert held(second, :picked) == nil

      second
      |> element("#pb-graph")
      |> render_hook("graph_drop", %{"entry" => "steps:log", "container" => "start"})

      assert flashes(second) =~ "is editing this. You are watching: ask them to finish"
      assert length(stored(first).document.nodes) == nodes
      assert length(stored(second).document.nodes) == nodes

      first
      |> element("#pb-graph")
      |> render_hook("graph_drop", %{"entry" => "steps:log", "container" => "start"})

      assert length(stored(first).document.nodes) == nodes + 1
      refute flashes(first) =~ "You are watching"
    end

    test "the watching page tells the canvas what to say, and mutes the library",
         %{conn: conn, site: site} do
      path = "/admin/dashboard/runtime/builder/test.held/demo"
      {:ok, first, _html} = live(conn, path)
      assert_receive {:builder_hold, %{reason: :claimed}}

      other = narrow_conn(site, ["admin:dashboard:runtime:page"])
      {:ok, second, _html} = live(other, path)
      settled(second)

      assert has_element?(
               second,
               "#pb-graph[data-editable=false][data-note-watching*='ask them']"
             )

      refute has_element?(second, "#pb-graph-note-way")
      assert has_element?(second, ".opacity-60 #pb-kind-entry-steps-log")
      refute has_element?(first, "#pb-graph[data-note-watching*='ask them']")
      refute has_element?(first, ".opacity-60 #pb-kind-entry-steps-log")
    end

    test "a form's change on the watching page is refused and changes neither session",
         %{conn: conn, site: site} do
      path = "/admin/dashboard/runtime/builder/test.held/demo"
      {:ok, first, _html} = live(conn, path)
      assert_receive {:builder_hold, %{reason: :claimed}}
      edit(first, "fetch", "Held")

      other = narrow_conn(site, ["admin:dashboard:runtime:page"])
      {:ok, second, _html} = live(other, path)
      watching = session(second)

      assert {:error, refusal} =
               DocumentSession.apply_op(
                 watching.token,
                 %{"kind" => "rename", "id" => "fetch", "label" => "From the watcher"},
                 page: second.pid
               )

      assert refusal =~ "is editing this. You are watching: ask them to finish"
      assert label(first, "fetch") == "Held"
      assert label(second, "fetch") == "Held"
    end
  end
end
