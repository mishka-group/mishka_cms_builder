# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BuilderLive.WindowsTest do
  @moduledoc """
  What closes a window or a sheet of the page editor: its X, Escape and a press beside it. Each closes
  it while nothing is typed, and asks "Discard your changes?" once something in it would be lost.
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

  # Asked by each way out, kept each time; the last answer is Discard.
  defp asks_each_way_out(view, box, closes, escape) do
    press_outside(view, "#{box} > section")
    assert asks?(view), "a press beside #{box}"

    press_outside(view, "#{box} > section")
    keep(view)
    refute asks?(view), "a press on the question is not a second press beside #{box}"

    view |> element(closes) |> render_click()
    assert asks?(view), "the X of #{box}"
    keep(view)

    escape.(view)
    assert asks?(view), "Escape in #{box}"
    assert has_element?(view, box)
    discard(view)
    refute has_element?(view, box)
  end

  defp escape_sheet(view), do: render_hook(view, "shortcut", %{"key" => "escape"})
  defp escape_in(box), do: &(&1 |> element(box) |> render_keydown(%{"key" => "Escape"}))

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

  test "the Code window closes by a press beside it while nothing is typed", %{view: view} do
    render_click(view, "open_source", %{})
    press_outside(view, "#pb-source-modal > section")
    refute has_element?(view, "#pb-source-modal")
    refute asks?(view)
  end

  test "the Code window asks before markup typed in it is lost", %{view: view} do
    render_click(view, "open_source", %{})
    view |> element("#pb-source-form") |> render_change(%{"source" => "<p>Half a page"})

    render_click(view, "source_tab", %{"tab" => "styles"})
    assert asks?(view), "another tab takes the markup's form off the page"
    keep(view)
    assert has_element?(view, "#pb-source-form")

    asks_each_way_out(view, "#pb-source-modal", "#pb-source-close", escape_in("#pb-source-modal"))

    render_click(view, "open_source", %{})
    press_outside(view, "#pb-source-modal > section")
    refute has_element?(view, "#pb-source-modal"), "nothing is left over to ask about"
  end

  test "the Code window asks for a handler that was not saved, and not for one that was", %{
    view: view
  } do
    render_click(view, "open_source", %{"tab" => "events"})
    render_click(view, "add_code", %{"tab" => "events"})
    asks_each_way_out(view, "#pb-source-modal", "#pb-source-close", escape_in("#pb-source-modal"))
    assert fragments(view).events == []

    render_click(view, "open_source", %{"tab" => "events"})
    render_click(view, "add_code", %{"tab" => "events"})
    entry = %{"name" => "greet", "code" => "{:noreply, socket}"}
    typed = %{"tab" => "events", "entry" => %{"0" => entry}}
    view |> element("#pb-code-form") |> render_change(typed)
    view |> element("#pb-code-form") |> render_submit(typed)
    assert [%{"name" => "greet"}] = fragments(view).events

    press_outside(view, "#pb-source-modal > section")
    refute has_element?(view, "#pb-source-modal")
  end

  test "the Code window asks before an interface typed in it is lost", %{conn: conn, site: site} do
    size = %{"name" => "size", "type" => "string", "opts" => %{}}
    card = create_component!(site_id: site.id, name: "carded", template: "<p/>", attrs: [size])
    {:ok, view, _html} = live(conn, MishkaCmsBuilderWeb.Paths.builder_path("component", card.id))
    settled(view)
    render_click(view, "open_source", %{"tab" => "interface"})
    settled(view)

    view
    |> form("#pb-interface-form-form", %{
      "form" => %{"attrs" => %{"0" => %{"opts" => %{"doc" => "How big"}}}}
    })
    |> render_change()

    render_click(view, "source_tab", %{"tab" => "styles"})
    assert asks?(view)
    keep(view)

    asks_each_way_out(view, "#pb-source-modal", "#pb-source-close", escape_in("#pb-source-modal"))
  end

  test "a new folder closes by a press beside it while nothing is typed, and the sheet stays", %{
    view: view
  } do
    open_sheet(view, "assets")
    render_click(view, "new_folder", %{})

    press_outside(view, "#pb-folder-modal > section")
    refute has_element?(view, "#pb-folder-modal")

    assert has_element?(view, "#pb-sheet")

    press_outside(view, "#pb-sheet > section")
    refute has_element?(view, "#pb-sheet")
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

  test "a sheet closes by a press beside it while nothing is typed", %{view: view} do
    for sheet <- ~w(studio assets review history translations) do
      open_sheet(view, sheet)
      press_outside(view, "#pb-sheet > section")
      refute has_element?(view, "#pb-sheet"), sheet
      refute asks?(view), sheet
    end
  end

  test "Review asks before a note is lost, and not once it is posted", %{view: view} do
    open_sheet(view, "review")
    note = %{"form" => %{"body" => "Make this shorter"}}
    view |> element("#pb-comment-form") |> render_change(note)
    asks_each_way_out(view, "#pb-sheet", "#pb-sheet-close", &escape_sheet/1)

    open_sheet(view, "review")
    view |> element("#pb-comment-form") |> render_change(note)
    view |> element("#pb-comment-form") |> render_submit(note)
    settled(view)
    press_outside(view, "#pb-sheet > section")
    refute has_element?(view, "#pb-sheet")
  end

  test "Studio asks before a snippet's name is lost, by another tab too", %{view: view} do
    open_sheet(view, "studio")
    view |> element("#pb-studio-snippets") |> render_click()
    view |> element("#pb-snippet-form") |> render_change(%{"form" => %{"name" => "Hero"}})

    view |> element("#pb-studio-classes") |> render_click()
    assert asks?(view)
    keep(view)
    assert has_element?(view, "#pb-snippet-form")

    asks_each_way_out(view, "#pb-sheet", "#pb-sheet-close", &escape_sheet/1)
  end

  test "Media asks before the changes to a file are lost", %{view: view, site: site} do
    file = create_media!(site_id: site.id, name: "brochure")
    open_sheet(view, "assets")

    form = MishkaGervaz.Resource.Info.Form.component_id(MishkaCmsCore.Runtime.Media)

    Phoenix.LiveView.send_update(view.pid, MishkaGervaz.Form.Web.Live,
      id: form,
      record_id: file.id
    )

    settled(view)

    view
    |> form("##{form}-form", %{"form" => %{"name" => "leaflet"}})
    |> render_change()

    render_click(view, "toggle_dev_mode", %{})
    assert has_element?(view, "##{form}-form [name='form[name]'][value=leaflet]")

    asks_each_way_out(view, "#pb-sheet", "#pb-sheet-close", &escape_sheet/1)
  end

  test "a name typed for a draft is kept when Versions closes", %{view: view} do
    render_click(view, "draft_sheet", %{})
    view |> form("#pb-draft-form", %{"label" => "Spring"}) |> render_change()
    press_outside(view, "#pb-sheet > section")
    refute has_element?(view, "#pb-sheet")

    render_click(view, "draft_sheet", %{})
    assert has_element?(view, "#pb-draft-name[value=Spring]")
  end

  test "what waits in Page settings is not asked about by the Media sheet over it, and is kept",
       %{
         view: view
       } do
    open_settings(view)
    describe_page(view, "Half a sentence")
    view |> element("#pb-seo-image-pick") |> render_click()

    press_outside(view, "#pb-sheet > section")
    refute asks?(view)
    refute has_element?(view, "#pb-sheet")

    view |> element("#pb-settings-close") |> render_click()
    assert asks?(view)
  end

  test "the component wizard asks once an option is chosen",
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

    asks_each_way_out(
      view,
      "#pb-examples",
      "#pb-examples header button[phx-click=close_examples]",
      escape_in("#pb-examples")
    )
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
