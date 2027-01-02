# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BuilderLive.EditorFindsTest do
  @moduledoc """
  What an open page editor says and shows about things that change around it: a component made
  elsewhere, a page whose layout is switched off, and how large the canvas is drawn.
  """
  use MishkaCmsBuilder.LiveCase

  import ExUnit.CaptureLog

  alias MishkaCmsBuilder.Presence
  alias MishkaCmsCore.Runtime.Authoring.Drafts

  defp drafts(page, view), do: Drafts.list("page", page, actor(view))

  defp change_live!(page, opts \\ []) do
    page
    |> Ash.Changeset.for_update(:update, %{title: "Changed elsewhere"}, [
      {:tenant, page.site_id},
      {:authorize?, false} | opts
    ])
    |> Ash.update!(authorize?: false)
  end

  defp named!(user, name), do: Ash.Seed.update!(user, %{name: name})

  defp site_admin_conn(site),
    do: log_in(build_conn_for_host(), create_admin("site.admin@example.com", site.id))

  defp question(view), do: view |> element("[data-pb-modal]") |> render()

  defp live_title(page),
    do: Ash.get!(page.__struct__, page.id, tenant: page.site_id, authorize?: false).title

  describe "publishing a draft made before the live page changed" do
    test "asks once, says who changed it by name, and publishes on the answer", %{
      conn: conn,
      page: page
    } do
      {:ok, view, _html} = open_builder(conn, page)
      autosave!(view)
      change_live!(page, actor: named!(actor(view), "Ada Lovelace"))

      render_click(view, "publish", %{})

      assert question(view) =~ "changed after this draft was made"
      assert question(view) =~ "Ada Lovelace"
      assert question(view) =~ "changed it on"
      refute question(view) =~ "boss"
      assert has_element?(view, "button", "See the live page")
      assert has_element?(view, "button", "Publish mine")
      render_submit(view, "question_confirm", %{})

      refute has_element?(view, "button", "Publish mine")
      assert drafts(page, view) == []
    end

    test "a site's admin is not told a master's name or address", %{site: site, page: page} do
      master = "zed.master@example.com" |> create_admin() |> named!("Zed Master")
      {:ok, view, _html} = open_builder(site_admin_conn(site), page)
      autosave!(view)
      change_live!(page, actor: master)

      render_click(view, "publish", %{})

      assert question(view) =~ "It was changed on"
      refute question(view) =~ "zed"
      refute question(view) =~ "Zed"
    end

    test "a site's admin is told another admin of the site by name", %{site: site, page: page} do
      other = "kit.colleague@example.com" |> create_admin(site.id) |> named!("Grace Hopper")
      {:ok, view, _html} = open_builder(site_admin_conn(site), page)
      autosave!(view)
      change_live!(page, actor: other)

      render_click(view, "publish", %{})

      assert question(view) =~ "Grace Hopper"
      assert question(view) =~ "changed it on"
      refute question(view) =~ "kit.colleague"
    end

    test "See the live page publishes nothing and keeps the draft", %{conn: conn, page: page} do
      {:ok, view, _html} = open_builder(conn, page)
      draft_id = autosave!(view)
      change_live!(page)

      render_click(view, "publish", %{})
      view |> element("button", "See the live page") |> render_click()
      settled(view)

      assert live_title(page) == "Changed elsewhere"
      assert Enum.any?(drafts(page, view), &(&1.id == draft_id))
      assert editor(view).draft_id == nil
    end

    test "with no change in between one press publishes", %{conn: conn, page: page} do
      {:ok, view, _html} = open_builder(conn, page)
      autosave!(view)

      render_click(view, "publish", %{})

      refute has_element?(view, "button", "Publish mine")
      assert drafts(page, view) == []
    end
  end

  test "a person's byline is their name, else the start of their address" do
    assert Presence.display_name(%{name: " Ada ", email: "a.l@example.com"}) == "Ada"
    assert Presence.display_name(%{name: nil, email: "a.l@example.com"}) == "a.l"
  end

  describe "a component that cannot be drawn" do
    test "is in the Audit, does not hold publishing back, and is logged once", %{
      conn: conn,
      site: site
    } do
      create_component!(site_id: site.id, name: "zz-switched-off", active: false)

      page =
        create_page!(
          site_id: site.id,
          template:
            ~s(<div id="root"><.component component_name="zz-switched-off" site="localhost" /></div>)
        )

      {:ok, view, _html} = open_builder(conn, page)
      render_click(view, "set_right_tab", %{"tab" => "audit"})
      audit_read(view)

      assert has_element?(view, "#pb-audit", "cannot be drawn")
      assert has_element?(view, "#pb-audit", "zz-switched-off")

      log = capture_log(fn -> render_click(view, "publish", %{}) end)

      assert [_one] = Regex.scan(~r/cannot be drawn: zz-switched-off/, log)
      refute has_element?(view, "button", "Publish mine")
    end
  end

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
