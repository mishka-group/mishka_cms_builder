# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BuilderLive.MediaVariantsTest do
  @moduledoc """
  Library pictures in the editor come from core's named variants
  (`MishkaCmsCore.Runtime.Media.Derivatives`): the small previews draw `thumb`, the preview modal
  `large`, and picking a picture for an `<img>` writes `src`, `width`, `height`, `srcset` and
  `sizes` from the row in one undo step. An animation is previewed from its original, which keeps
  it playing, as `large` is never made for one. A `poster`, a background and an address that is not
  a media picture of the site keep the address alone.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsCore.Runtime.Media.Derivatives

  @picture_attrs ~w(src width height srcset sizes)

  defp picture!(site, file, given \\ []) do
    {description, dimensions} =
      case given do
        [description: description] -> {description, %{width: 1600, height: 1067}}
        [] -> {nil, %{width: 1600, height: 1067}}
        dimensions -> {nil, dimensions}
      end

    create_media!(
      description: description,
      site_id: site.id,
      name: Path.rootname(file),
      type: :images,
      format: file |> Path.extname() |> String.trim_leading("."),
      relative_path: "/uploads/#{site.id}/media/news/#{file}",
      dimensions: dimensions
    )
  end

  defp attrs_of(view, node_id, names) do
    node = view |> editor() |> Map.fetch!(:tree) |> Tree.get(node_id)
    Map.new(names, &{&1, Node.attr_text(node, &1)})
  end

  defp use_media(view, node_id, name, media) do
    render_click(view, "pick_media", %{"node_id" => node_id, "name" => name})
    settled(view)
    send(view.pid, {:row_action, "use_media", %{"id" => media.id}})
    render(view)
  end

  describe "picking a picture" do
    test "an <img> gets src, width, height, srcset and sizes in one undo step", %{
      conn: conn,
      site: site
    } do
      page = create_page!(site_id: site.id, template: ~s(<div id="root"><img alt="" /></div>))
      media = picture!(site, "harbour.jpg")
      expected = Derivatives.attributes(media)

      {:ok, view, _html} = open_builder(conn, page)
      img = node_with_tag(view, "img")
      use_media(view, img.id, "src", media)

      written = attrs_of(view, img.id, @picture_attrs)

      assert written == Map.new(expected, fn {name, value} -> {name, to_string(value)} end)
      assert written["src"] == Derivatives.url(media.relative_path, :medium)
      assert written["srcset"] =~ "1600w"

      undo!(view)

      assert attrs_of(view, img.id, @picture_attrs) |> Map.values() |> Enum.all?(&is_nil/1)
    end

    test "a later pick replaces them together, and a picture with no size leaves only src", %{
      conn: conn,
      site: site
    } do
      page = create_page!(site_id: site.id, template: ~s(<div id="root"><img alt="" /></div>))
      measured = picture!(site, "first.jpg")
      unmeasured = picture!(site, "second.jpg", nil)

      {:ok, view, _html} = open_builder(conn, page)
      img = node_with_tag(view, "img")

      use_media(view, img.id, "src", measured)
      use_media(view, img.id, "src", unmeasured)

      assert attrs_of(view, img.id, @picture_attrs) == %{
               "src" => Derivatives.url(unmeasured.relative_path, :medium),
               "width" => nil,
               "height" => nil,
               "srcset" => nil,
               "sizes" => nil
             }
    end

    test "a component gets only the attributes it declares", %{conn: conn, site: site} do
      create_component!(
        site_id: site.id,
        name: "framed-picture",
        template: ~S(<img src={@src} width={@width} />),
        attrs: [
          %{"name" => "src", "type" => "string", "opts" => %{}},
          %{"name" => "width", "type" => "string", "opts" => %{}}
        ]
      )

      page =
        create_page!(
          site_id: site.id,
          template:
            ~s(<div id="root"><.component component_name="framed-picture" site="localhost" /></div>)
        )

      media = picture!(site, "framed.jpg")

      {:ok, view, _html} = open_builder(conn, page)

      placed =
        view
        |> editor()
        |> Map.fetch!(:tree)
        |> Tree.walk()
        |> Enum.find(&(&1.kind == :component))

      use_media(view, placed.id, "src", media)

      assert attrs_of(view, placed.id, @picture_attrs) == %{
               "src" => Derivatives.url(media.relative_path, :medium),
               "width" => "1600",
               "height" => nil,
               "srcset" => nil,
               "sizes" => nil
             }
    end

    test "a site admin places a picture of the site, never one of another site", %{site: site} do
      page = create_page!(site_id: site.id, template: ~s(<div id="root"><img alt="" /></div>))
      ours = picture!(site, "ours.jpg")
      theirs = picture!(create_site!(), "theirs.jpg")

      conn = log_in(build_conn_for_host(), create_admin("pictures@example.com", site.id))
      {:ok, view, _html} = open_builder(conn, page)
      img = node_with_tag(view, "img")

      use_media(view, img.id, "src", theirs)
      assert attrs_of(view, img.id, ["src"]) == %{"src" => nil}

      use_media(view, img.id, "src", ours)

      assert attrs_of(view, img.id, ["src"]) == %{
               "src" => Derivatives.url(ours.relative_path, :medium)
             }
    end

    test "an empty alt gets the file's description, and one undo takes both back", %{
      conn: conn,
      site: site
    } do
      page = create_page!(site_id: site.id, template: ~s(<div id="root"><img alt="" /></div>))
      media = picture!(site, "lighthouse.jpg", description: ~s(The "old" lighthouse at dawn))

      {:ok, view, _html} = open_builder(conn, page)
      img = node_with_tag(view, "img")
      use_media(view, img.id, "src", media)

      assert attrs_of(view, img.id, ["alt"]) == %{"alt" => ~s(The "old" lighthouse at dawn)}

      undo!(view)

      assert attrs_of(view, img.id, ["src", "alt"]) == %{"src" => nil, "alt" => ""}
    end

    test "an <img> with no alt gets one, typed words stay, and no description adds none", %{
      conn: conn,
      site: site
    } do
      page =
        create_page!(
          site_id: site.id,
          template: ~s(<div id="root"><img /><img alt="Our own words" /><img /></div>)
        )

      described = picture!(site, "quay.jpg", description: "The quay")
      bare = picture!(site, "crane.jpg")

      {:ok, view, _html} = open_builder(conn, page)

      [none, typed, undescribed] =
        view |> editor() |> Map.fetch!(:tree) |> Tree.walk() |> Enum.filter(&(&1.tag == "img"))

      use_media(view, none.id, "src", described)
      use_media(view, typed.id, "src", described)
      use_media(view, undescribed.id, "src", bare)

      assert attrs_of(view, none.id, ["alt"]) == %{"alt" => "The quay"}
      assert attrs_of(view, typed.id, ["alt"]) == %{"alt" => "Our own words"}
      assert attrs_of(view, undescribed.id, ["alt"]) == %{"alt" => nil}
    end

    test "a video's poster gets the address alone", %{conn: conn, site: site} do
      page =
        create_page!(
          site_id: site.id,
          template: ~s(<div id="root"><video src="/a.mp4"></video></div>)
        )

      media = picture!(site, "still.jpg")

      {:ok, view, _html} = open_builder(conn, page)
      video = node_with_tag(view, "video")
      use_media(view, video.id, "poster", media)

      assert attrs_of(view, video.id, ~w(poster width srcset)) == %{
               "poster" => media.relative_path,
               "width" => nil,
               "srcset" => nil
             }
    end
  end

  describe "previews" do
    test "a picture attribute's preview draws the thumb variant, an outside address as it is", %{
      conn: conn,
      site: site
    } do
      create_component!(
        site_id: site.id,
        name: "banner-shot",
        attrs: [%{"name" => "image_url", "type" => "string", "opts" => %{}}]
      )

      path = "/uploads/#{site.id}/media/news/banner.jpg"

      page =
        create_page!(
          site_id: site.id,
          template:
            ~s(<div id="root"><.component component_name="banner-shot" site="localhost" image_url="#{path}" /></div>)
        )

      {:ok, view, _html} = open_builder(conn, page)

      placed =
        view
        |> editor()
        |> Map.fetch!(:tree)
        |> Tree.walk()
        |> Enum.find(&(&1.kind == :component))

      render_click(view, "select", %{"id" => placed.id})
      view |> element("#pb-lefttab-inspector") |> render_click()

      thumb = "#pb-attr-thumb-#{placed.id}-image_url img"
      assert has_element?(view, "#{thumb}[src='#{Derivatives.url(path, :thumb)}']")

      render_click(view, "op", %{
        "kind" => "set_attr",
        "node_id" => placed.id,
        "name" => "image_url",
        "value" => "https://example.com/a.jpg"
      })

      assert has_element?(view, "#{thumb}[src='https://example.com/a.jpg']")
    end

    test "the Edit button focuses the sheet's own form, so a scrolled sheet comes to it", %{
      conn: conn,
      page: page,
      site: site
    } do
      picture!(site, "pier.jpg")

      {:ok, view, _html} = open_builder(conn, page)
      render_click(view, "open_sheet", %{"sheet" => "assets"})
      html = view |> settled() |> render() |> LazyHTML.from_fragment()

      assert [click | _more] =
               html
               |> LazyHTML.query(~s(#pb-assets-gallery [title="Edit"]))
               |> LazyHTML.attribute("phx-click")

      assert click =~ ~s("focus",{"to":"#media-upload-card"})
      assert has_element?(view, "#pb-media-upload #media-upload-card[tabindex='-1']")
    end

    test "the preview modal draws the large variant", %{conn: conn, page: page, site: site} do
      media = picture!(site, "wide.jpg")

      {:ok, view, _html} = open_builder(conn, page)
      render_click(view, "open_sheet", %{"sheet" => "assets"})
      settled(view)
      send(view.pid, {:row_action, "preview", %{"id" => media.id}})

      large = Derivatives.url(media.relative_path, :large)
      assert has_element?(view, "#pb-media-preview img[src='#{large}']")
    end

    test "the preview modal draws an animated GIF or WebP from its original, so it plays", %{
      conn: conn,
      page: page,
      site: site
    } do
      {:ok, view, _html} = open_builder(conn, page)
      render_click(view, "open_sheet", %{"sheet" => "assets"})
      settled(view)

      for file <- ~w(spinner.gif loop.webp) do
        media = picture!(site, file, %{width: 480, height: 270, frames: 12})
        send(view.pid, {:row_action, "preview", %{"id" => media.id}})

        assert has_element?(view, "#pb-media-preview img[src='#{media.relative_path}']")
        refute render(view) =~ "/variants/news/#{file}/large.webp"
      end
    end

    test "the share image's thumbnail draws the thumb variant", %{
      conn: conn,
      page: page,
      site: site
    } do
      path = "/uploads/#{site.id}/media/news/cover.jpg"

      {:ok, view, _html} = open_builder(conn, page)
      view |> element("#pb-settings-open") |> render_click()
      settled(view)
      view |> element("#pb-settings-tab-seo") |> render_click()
      settled(view)

      view
      |> element("#pb-seo-form")
      |> render_change(%{"seo" => %{"image" => path}, "_target" => ["seo", "image"]})

      assert has_element?(view, "#pb-seo-image-thumb[src='#{Derivatives.url(path, :thumb)}']")
    end
  end
end
