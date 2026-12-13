# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.CanvasLanguageTest do
  @moduledoc """
  The canvas frame speaks the language of the document it draws: a page's own, and the site's first
  for a layout, a component and a page with none. Its `t/1` words are that language's words of the
  document's site, and the frame's root starts in its direction (`dir`) and names it (`lang`).

  The frame is its own LiveView process, so the editor's chrome around it keeps the admin's
  language. A master editing another site's page sees that site's words; a site's admin sees their
  own site's.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsCore.Runtime.States.{SettingsState, TranslationsState}
  alias MishkaCmsCore.Settings

  @key "Canvas greeting"

  # `t/1` runs where the frame renders a component live: a document's own expressions are drawn as
  # chips. So the word is in a component the document places.
  defp greeting_component!(site) do
    name = "canvas-greeting-#{System.unique_integer([:positive])}"

    create_component!(
      name: name,
      site_id: site && site.id,
      template: ~s|<p id="greeting">{t("Canvas greeting")}</p>|
    )

    name
  end

  defp placing(site, name) do
    scope = if site, do: ~s( site="#{site.name}"), else: ""
    ~s|<section id="hero"><.component component_name="#{name}"#{scope} /></section>|
  end

  # A word in the translation cache, gone again with the test: the cache is ETS and outlives the
  # sandbox. Put after the component that asks for it is saved: saving registers the key with no
  # value, which takes a cached word out.
  defp word!(site_id, language, value) do
    :ok = TranslationsState.put(site_id, language, @key, value)
    on_exit(fn -> TranslationsState.put(site_id, language, @key, nil) end)
  end

  defp frame(conn, view) do
    {:ok, _canvas, html} = live(conn, "/admin/dashboard/runtime/builder-canvas/#{token(view)}")
    html
  end

  defp frame_root(html), do: html |> LazyHTML.from_fragment() |> LazyHTML.query("#pb-canvas-root")

  defp root_attr(html, name), do: html |> frame_root() |> LazyHTML.attribute(name) |> List.first()

  defp greeting(html),
    do: html |> LazyHTML.from_fragment() |> LazyHTML.query("#greeting") |> LazyHTML.text()

  defp open(conn, path) do
    {:ok, view, _html} = live(conn, path)
    _settled = render_async(view)
    view
  end

  describe "a page" do
    setup %{site: site} do
      {:ok, _setting} = Settings.put("site.languages", ["en", "ar"], site_id: site.id)
      on_exit(fn -> SettingsState.delete(site.id, "site.languages") end)

      name = greeting_component!(site)
      word!(site.id, "en", "Welcome")
      word!(site.id, "ar", "أهلا")
      %{greeting: name}
    end

    test "in Arabic is drawn with its Arabic words, right to left", %{
      conn: conn,
      site: site,
      greeting: greeting
    } do
      page =
        create_page!(
          site_id: site.id,
          language: "ar",
          template: placing(site, greeting)
        )

      {:ok, view, _html} = open_builder(conn, page)
      html = frame(conn, view)

      assert greeting(html) == "أهلا"
      assert root_attr(html, "dir") == "rtl"
      assert root_attr(html, "lang") == "ar"
    end

    test "in English is drawn with its English words, left to right", %{
      conn: conn,
      site: site,
      greeting: greeting
    } do
      page =
        create_page!(
          site_id: site.id,
          language: "en",
          template: placing(site, greeting)
        )

      {:ok, view, _html} = open_builder(conn, page)
      html = frame(conn, view)

      assert greeting(html) == "Welcome"
      assert root_attr(html, "dir") == "ltr"
      assert root_attr(html, "lang") == "en"
    end

    test "the editor around the frame keeps the admin's language", %{
      conn: conn,
      site: site,
      greeting: greeting
    } do
      page =
        create_page!(
          site_id: site.id,
          language: "ar",
          template: placing(site, greeting)
        )

      {:ok, view, _html} = open_builder(conn, page)

      assert greeting(frame(conn, view)) == "أهلا"
      refute render(view) =~ "[ar] "
    end
  end

  describe "a document with no language of its own" do
    setup %{site: site} do
      {:ok, _setting} = Settings.put("site.languages", ["ar", "en"], site_id: site.id)
      on_exit(fn -> SettingsState.delete(site.id, "site.languages") end)

      name = greeting_component!(site)
      word!(site.id, "ar", "أهلا")
      word!(site.id, "en", "Welcome")
      %{greeting: name}
    end

    test "a layout speaks the site's first language", %{
      conn: conn,
      site: site,
      greeting: greeting
    } do
      layout =
        create_layout!(site_id: site.id, template: placing(site, greeting))

      view = open(conn, "/admin/dashboard/runtime/builder/layout/#{layout.id}")
      html = frame(conn, view)

      assert greeting(html) == "أهلا"
      assert root_attr(html, "dir") == "rtl"
    end

    test "a component speaks the site's first language", %{
      conn: conn,
      site: site,
      greeting: greeting
    } do
      component =
        create_component!(site_id: site.id, template: placing(site, greeting))

      view = open(conn, "/admin/dashboard/runtime/builder/component/#{component.id}")
      html = frame(conn, view)

      assert greeting(html) == "أهلا"
      assert root_attr(html, "lang") == "ar"
    end

    test "a site-less component speaks the first of the global languages", %{conn: conn} do
      name = greeting_component!(nil)
      word!(nil, "en", "Hello from nowhere")
      component = create_component!(site_id: nil, template: placing(nil, name))
      view = open(conn, "/admin/dashboard/runtime/builder/component/#{component.id}")
      html = frame(conn, view)

      assert greeting(html) == "Hello from nowhere"
      assert root_attr(html, "lang") == "en"
    end
  end

  describe "whose words" do
    setup %{site: site} do
      other = create_site_in!(["ar"])
      {:ok, _setting} = Settings.put("site.languages", ["ar"], site_id: site.id)
      on_exit(fn -> SettingsState.delete(site.id, "site.languages") end)

      here = greeting_component!(site)
      there = greeting_component!(other)
      word!(site.id, "ar", "أهلا من هنا")
      word!(other.id, "ar", "أهلا من هناك")
      %{other: other, here: here, there: there}
    end

    test "a master editing another site's page sees that site's words", %{
      conn: conn,
      other: other,
      there: there
    } do
      page =
        create_page!(
          site_id: other.id,
          language: "ar",
          template: placing(other, there)
        )

      {:ok, view, _html} = open_builder(conn, page)

      assert greeting(frame(conn, view)) == "أهلا من هناك"
    end

    test "a site's admin sees their own site's words", %{site: site, here: here} do
      conn = narrow_conn(site, ["admin:dashboard:runtime:page"])

      page =
        create_page!(
          site_id: site.id,
          language: "ar",
          template: placing(site, here)
        )

      {:ok, view, _html} = open_builder(conn, page)

      assert greeting(frame(conn, view)) == "أهلا من هنا"
    end
  end
end
