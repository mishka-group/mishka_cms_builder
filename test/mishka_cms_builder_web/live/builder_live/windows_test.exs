# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BuilderLive.WindowsTest do
  @moduledoc """
  A press beside a window or a sheet of the page editor. Page settings and a new folder do what
  their X does: they close while nothing is typed, and ask "Discard your changes?" once something
  is. A window that cannot tell whether something was typed stays while it holds a field, until its
  own X, Cancel or Escape.
  """
  use MishkaCmsBuilder.LiveCase

  setup %{conn: conn, page: page} do
    {:ok, view, _html} = open_builder(conn, page)
    {:ok, view: view}
  end

  defp open_settings(view) do
    view |> element("#pb-settings-open") |> render_click()
    settled(view)
    view |> element("#pb-settings-tab-seo") |> render_click()
    view |> settled() |> render()
  end

  defp open_sheet(view, sheet) do
    render_click(view, "open_sheet", %{"sheet" => sheet})
    view |> settled() |> render()
  end

  defp describe_page(view, text) do
    view
    |> form("#pb-seo-form", %{"seo" => %{"description" => text}})
    |> render_change(%{"_target" => ["seo", "description"]})
  end

  defp asks?(view), do: has_element?(view, "#admin-question-dialog", "Discard your changes?")

  defp keep(view),
    do: view |> element("#admin-question-dialog [phx-click=question_cancel]") |> render_click()

  defp discard(view), do: view |> element("#admin-question-dialog") |> render_submit()

  test "Page settings closes by a press beside it while nothing is typed", %{view: view} do
    open_settings(view)

    press_outside(view, "#pb-settings-modal > section")

    refute has_element?(view, "#pb-settings-modal")
    refute asks?(view)
  end

  test "Page settings asks before a press beside it, its X or Escape drops what is typed", %{
    view: view
  } do
    open_settings(view)
    describe_page(view, "Half a sentence")

    press_outside(view, "#pb-settings-modal > section")
    assert asks?(view)
    keep(view)
    refute asks?(view)
    assert has_element?(view, "#pb-seo-description", "Half a sentence")

    view |> element("#pb-settings-close") |> render_click()
    assert asks?(view)

    press_outside(view, "#pb-settings-modal > section")
    assert asks?(view), "a press on the question is not a second press beside the window"
    keep(view)

    view |> element("#pb-settings-modal") |> render_keydown(%{"key" => "Escape"})
    discard(view)
    refute has_element?(view, "#pb-settings-modal")

    open_settings(view)
    press_outside(view, "#pb-settings-modal > section")
    refute has_element?(view, "#pb-settings-modal"), "nothing is left over to ask about"
  end

  test "Escape closes Page settings", %{view: view} do
    open_settings(view)

    view |> element("#pb-settings-modal") |> render_keydown(%{"key" => "Escape"})
    refute has_element?(view, "#pb-settings-modal")
  end

  test "the Code window stays, with a handler added and not saved", %{view: view} do
    render_click(view, "open_source", %{"tab" => "events"})
    render_click(view, "add_code", %{"tab" => "events"})

    press_outside(view, "#pb-source-modal > section")
    assert length(fragments(view).events) == 1

    view |> element("#pb-source-close") |> render_click()
    refute has_element?(view, "#pb-source-modal")
  end

  test "a new folder closes by a press beside it while nothing is typed, and the sheet stays", %{
    view: view
  } do
    open_sheet(view, "assets")
    render_click(view, "new_folder", %{})

    press_outside(view, "#pb-folder-modal > section")
    refute has_element?(view, "#pb-folder-modal")

    press_outside(view, "#pb-sheet > section")
    assert has_element?(view, "#pb-sheet"), "the Media sheet holds a field of its own"
  end

  test "a new folder asks before a press beside it or its X drops the typed name", %{view: view} do
    open_sheet(view, "assets")
    render_click(view, "new_folder", %{})

    view
    |> element("#media_category_form-form")
    |> render_change(%{"_target" => ["form", "name"], "form" => %{"name" => "Spring"}})

    press_outside(view, "#pb-folder-modal > section")
    assert asks?(view)
    keep(view)

    view |> element("#pb-folder-close") |> render_click()
    discard(view)
    refute has_element?(view, "#pb-folder-modal")
    assert has_element?(view, "#pb-sheet")
  end

  test "Review stays, and the history, with nothing but a table's filter, closes", %{view: view} do
    open_sheet(view, "review")
    press_outside(view, "#pb-sheet > section")
    assert has_element?(view, "#pb-comment-form")

    view |> element("#pb-sheet button[phx-click=close_sheet]") |> render_click()
    refute has_element?(view, "#pb-sheet")

    open_sheet(view, "history")
    assert has_element?(view, "#pb-sheet [phx-change=filter]")
    press_outside(view, "#pb-sheet > section")
    refute has_element?(view, "#pb-sheet")
  end

  test "the component wizard stays once an option is chosen",
       %{conn: conn, page: page, site: site} do
    create_component!(
      site_id: site.id,
      name: "pickable",
      template: "<div class={@variant}>{render_slot(@inner_block)}</div>",
      attrs: [
        %{
          "name" => "variant",
          "type" => "string",
          "opts" => %{"default" => "default", "values" => ["default", "outline"]}
        }
      ],
      slots: [%{"name" => "inner_block", "opts" => %{}, "attrs" => []}]
    )

    {:ok, view, _html} = open_builder(conn, page)

    show_examples!(view, "pickable")
    press_outside(view, "#pb-examples > section")
    refute has_element?(view, "#pb-examples")

    show_examples!(view, "pickable")
    view |> element("#pb-wizard-variant-outline") |> render_click()
    press_outside(view, "#pb-examples > section")
    assert has_element?(view, "#pb-wizard-variant-outline")
  end

  test "Find closes and keeps its words", %{view: view} do
    render_click(view, "open_find", %{})
    view |> form("#pb-find-form", %{"find" => "Contact"}) |> render_change()

    press_outside(view, "#pb-find > section")
    refute has_element?(view, "#pb-find")

    render_click(view, "open_find", %{})
    assert has_element?(view, "#pb-find-input[value=Contact]")
  end
end
