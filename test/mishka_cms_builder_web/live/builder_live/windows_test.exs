# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BuilderLive.WindowsTest do
  @moduledoc """
  A press beside a window or a sheet of the page editor: one with a field stays with what is typed
  in it until its own X, Cancel or Escape, and one with nothing to lose closes.
  """
  use MishkaCmsBuilder.LiveCase

  setup %{conn: conn, page: page} do
    {:ok, view, _html} = open_builder(conn, page)
    {:ok, view: view}
  end

  defp open_settings(view) do
    view |> element("#pb-settings-open") |> render_click()
    _settled = render_async(view)
    view |> element("#pb-settings-tab-seo") |> render_click()
    _settled = render_async(view)
  end

  defp open_sheet(view, sheet) do
    render_click(view, "open_sheet", %{"sheet" => sheet})
    _settled = render_async(view)
  end

  test "Page settings keeps the description typed in it", %{view: view} do
    open_settings(view)

    view
    |> form("#pb-seo-form", %{"seo" => %{"description" => "Half a sentence"}})
    |> render_change(%{"_target" => ["seo", "description"]})

    press_outside(view, "#pb-settings-modal > section")
    assert has_element?(view, "#pb-seo-description", "Half a sentence")

    view |> element("#pb-settings-close") |> render_click()
    refute has_element?(view, "#pb-settings-modal")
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

  test "a new folder and the Media sheet under it stay", %{view: view} do
    open_sheet(view, "assets")
    render_click(view, "new_folder", %{})

    press_outside(view, "#pb-folder-modal > section")
    press_outside(view, "#pb-sheet > section")
    assert has_element?(view, "#pb-sheet #pb-folder-modal")

    view |> element("#pb-folder-close") |> render_click()
    refute has_element?(view, "#pb-folder-modal")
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
