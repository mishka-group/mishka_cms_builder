# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BuilderLive.NewDocumentDialogTest do
  @moduledoc """
  "+ Add Page" opens the editor on a dialog, and the dialog says it is one.

  The editor is the whole page behind it, so without the dialog's role a screen reader was handed
  every palette card and canvas tool beside the three fields that are the only thing to do. The
  box is a modal dialog named by its heading and described by the line under it, and its first
  field takes the focus when it opens.

  Its close button and Escape go back to the list at once while nothing is typed, and ask "Discard
  your changes?" once something is.
  """
  use MishkaCmsBuilder.LiveCase

  @question "#admin-question-dialog"

  @kinds [
    {"page", "title", "/admin/dashboard/runtime/pages"},
    {"layout", "name", "/admin/dashboard/runtime/layouts"},
    {"component", "name", "/admin/dashboard/runtime/components"},
    {"error_page", "name", "/admin/dashboard/runtime/error-pages"}
  ]

  defp open_new(conn, kind) do
    {:ok, view, _html} = live(conn, "/admin/dashboard/runtime/builder/#{kind}")
    settled(view)
    view
  end

  defp type(view, field, value) do
    view
    |> form("#pb-new-document form", %{"form" => %{field => value}})
    |> render_change(%{"_target" => ["form", field]})

    assert has_element?(view, "#pb-new-document [data-dirty=true]")
    view
  end

  # The page decides one message later, after what the form has said of its changes.
  defp press(view, :close), do: view |> element("#pb-new-document-close") |> render_click()

  defp press(view, :escape),
    do: view |> element("#pb-new-document") |> render_keydown(%{"key" => "Escape"})

  test "the box is a modal dialog named by its heading", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/admin/dashboard/runtime/builder/page")

    dialog =
      "#pb-new-document section[role=dialog][aria-modal=true]" <>
        "[aria-labelledby=pb-new-document-title][aria-describedby=pb-new-document-note]"

    assert has_element?(view, dialog)
    assert has_text?(view, "#{dialog} h2#pb-new-document-title", "Name your page")
    assert has_element?(view, "#{dialog} #pb-new-document-note")
  end

  test "it opens with the focus on its form", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/admin/dashboard/runtime/builder/page")

    [mounted] =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#pb-new-document")
      |> LazyHTML.attribute("phx-mounted")

    assert mounted =~ ~s(["focus_first",{"to":"#pb-new-document form"}])
  end

  for {kind, field, list} <- @kinds, way <- [:close, :escape] do
    describe "#{way} of a new #{kind}" do
      @kind kind
      @field field
      @list list
      @way way

      test "goes back to the list at once while nothing is typed", %{conn: conn} do
        view = open_new(conn, @kind)
        press(view, @way)

        assert_redirect(view, @list)
      end

      test "asks before what was typed is lost", %{conn: conn} do
        view = conn |> open_new(@kind) |> type(@field, "half-typed")
        press(view, @way)

        assert has_text?(render_view(view), @question, "Discard your changes?")

        view |> element("#{@question} [phx-click=question_cancel]") |> render_click()
        refute has_element?(view, @question)

        assert view |> element("#pb-new-document [name='form[#{@field}]']") |> render() =~
                 "half-typed"

        press(view, @way)
        render(view)
        view |> element(@question) |> render_submit()
        assert_redirect(view, @list)
      end
    end
  end

  @back %{"to" => "/admin/dashboard/runtime/pages", "step" => true, "patch" => false}

  test "the browser's Back asks before what was typed is lost", %{conn: conn} do
    view = open_new(conn, "page")
    guard = "#admin-leave-guard[phx-hook=PbLeaveGuard][data-forms=true]"
    assert has_element?(view, guard <> "[data-armed=false]")

    type(view, "title", "half-typed")
    assert has_element?(view, guard <> "[data-armed=true]")

    render_hook(view, "leaving", @back)
    assert has_element?(view, @question)
    view |> element("#{@question} [phx-click=question_cancel]") |> render_click()
    assert view |> element("#pb-new-document [name='form[title]']") |> render() =~ "half-typed"

    render_hook(view, "leaving", @back)
    view |> element(@question) |> render_submit()
    assert_push_event(view, "pb:leave-step", %{})
  end

  test "Cancel goes back to the list at once while nothing is typed", %{conn: conn} do
    view = open_new(conn, "page")
    cancel(view)

    assert_redirect(view, "/admin/dashboard/runtime/pages")
  end

  # A core before `CancelAsks` cancels at once, whatever is typed.
  if Code.ensure_loaded?(MishkaCmsCoreWeb.Live.Admin.CancelAsks) do
    for {kind, field, list} <- @kinds do
      @kind kind
      @field field
      @list list

      test "Cancel of a new #{kind} asks before what was typed is lost", %{conn: conn} do
        view = conn |> open_new(@kind) |> type(@field, "half-typed")
        cancel(view)

        assert has_text?(render_view(view), @question, "Discard your changes?")
        view |> element(@question) |> render_submit()
        assert_redirect(view, @list)
      end
    end
  end

  defp cancel(view),
    do: view |> element(~s(#pb-new-document [phx-click*='"event":"cancel"'])) |> render_click()

  test "Escape sends what its field still waits to send, and is the question's while one is open",
       %{conn: conn} do
    view = conn |> open_new("page") |> type("title", "half-typed")

    assert [["dispatch", %{"event" => "blur"}], ["push", %{"event" => "leave_new_document"}]] =
             view |> escape() |> JSON.decode!()

    press(view, :escape)
    assert has_element?(render_view(view), @question)
    assert escape(view) == nil
  end

  test "the question stands over the dialog", %{conn: conn} do
    view = conn |> open_new("page") |> type("title", "half-typed")
    press(view, :close)

    assert has_element?(render_view(view), "#pb-new-document-question.z-\\[97\\] #{@question}")
  end

  defp escape(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#pb-new-document[data-pb-modal]")
    |> LazyHTML.attribute("phx-window-keydown")
    |> List.first()
  end

  defp render_view(view) do
    render(view)
    view
  end
end
