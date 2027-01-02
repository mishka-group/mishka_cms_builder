# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BuilderLive.EditorFindsTest do
  @moduledoc """
  What an open page editor says and shows about things that change around it: a component made
  elsewhere, a page whose layout is switched off, and how large the canvas is drawn.
  """
  use MishkaCmsBuilder.LiveCase

  describe "a component made elsewhere" do
    test "appears in the open editor's Components list, another site's does not", %{
      conn: conn,
      page: page,
      site: site
    } do
      {:ok, view, _html} = open_builder(conn, page)
      settled(view)
      names = fn -> view |> editor() |> Map.fetch!(:components) |> inspect(limit: :infinity) end

      create_component!(site_id: create_site!().id, name: "made-for-another")
      create_component!(site_id: site.id, name: "made-meanwhile")
      settled(view)

      assert names.() =~ "made-meanwhile"
      refute names.() =~ "made-for-another"
    end
  end

  describe "the Audit of a page with a layout" do
    test "warns while the layout is switched off, and opens it", %{conn: conn, site: site} do
      off = create_layout!(site_id: site.id, path: "/layouts/off", active: false)

      page =
        create_page!(site_id: site.id, template: ~s(<div id="root"></div>), layout_id: off.id)

      {:ok, view, _html} = open_builder(conn, page)
      render_click(view, "set_right_tab", %{"tab" => "audit"})
      audit_read(view)

      assert has_element?(view, "#pb-audit", "layout is switched off")

      render_click(view, "audit_fix", %{"rule" => "layout-off", "fix" => "layout"})
      {path, _flash} = assert_redirect(view)
      assert path =~ off.id
    end

    test "says nothing of a layout that is on", %{conn: conn, site: site} do
      on = create_layout!(site_id: site.id, path: "/layouts/on")
      page = create_page!(site_id: site.id, template: ~s(<div id="root"></div>), layout_id: on.id)

      {:ok, view, _html} = open_builder(conn, page)
      render_click(view, "set_right_tab", %{"tab" => "audit"})

      refute audit_read(view) =~ "layout is switched off"
    end
  end

  test "the view note hands the frame's width to the hook that says the drawn scale", %{
    conn: conn,
    page: page
  } do
    {:ok, view, _html} = open_builder(conn, page)

    assert has_element?(view, "#pb-viewscale[phx-hook=PbScale][data-width='1180']", "100%")
  end
end
