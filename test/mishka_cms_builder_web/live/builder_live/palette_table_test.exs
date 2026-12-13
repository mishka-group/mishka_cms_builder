# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BuilderLive.PaletteTableTest do
  @moduledoc """
  The page editor's Components panel, the MishkaGervaz table over `MishkaCmsBuilder.PaletteCard`:
  its cards are drawn as soon as the editor's read lands, its category chips and its search are the
  table's filters and keep each other, a search nothing matches says so, each card carries what
  the drag reads and arms the component on a press, and none of it reads the database.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.PaletteCard

  require Ash.Query

  @query [:mishka_cms_builder, :repo, :query]

  setup %{site: site} do
    for {name, type} <- [{"kit-photo", "media"}, {"kit-field", "form"}, {"hero-card", "layout"}],
        do: create_component!(site_id: site.id, name: name, type: type)

    :ok
  end

  defp cards(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(~s(#pb-palette [data-role="pb-compcell"]))
    |> Enum.flat_map(&LazyHTML.attribute(&1, "data-name"))
  end

  defp search(view, words),
    do: view |> form("#pb-palette-search-form", %{"search" => words}) |> render_change()

  defp chip(view, cat),
    do: view |> element(~s(#pb-palette-cats button[phx-value-cat="#{cat}"])) |> render_click()

  defp chip_on?(view, cat),
    do: has_element?(view, ~s(#pb-palette-cats button.bg-\\[\\#f2f1fc\\][phx-value-cat="#{cat}"]))

  test "the cards are drawn with the editor's read, with no loading state of the table's own", %{
    conn: conn,
    page: page
  } do
    {:ok, view, html} = open_builder(conn, page)

    refute html =~ "data-gervaz-loading"
    assert ~w(hero-card kit-field kit-photo) -- cards(view) == []
    assert has_element?(view, ~s(#pb-palette [data-role="pb-group"][data-group="media"]))
    assert chip_on?(view, "all")
  end

  test "a chip keeps the words in the box, and the box keeps the chip", %{
    conn: conn,
    page: page
  } do
    {:ok, view, _html} = open_builder(conn, page)

    search(view, "kit")
    assert Enum.sort(cards(view)) == ~w(kit-field kit-photo)

    chip(view, "media")
    assert chip_on?(view, "media")
    assert cards(view) == ["kit-photo"]
    assert view |> element("#pb-palette-search") |> render() =~ ~s(value="kit")
    assert live_assigns(view).palette_cat == "media"

    search(view, "")
    assert cards(view) == ["kit-photo"]
    assert chip_on?(view, "media")

    chip(view, "all")
    assert chip_on?(view, "all")
    assert live_assigns(view).palette_cat == "all"
    assert ~w(hero-card kit-field kit-photo) -- cards(view) == []
  end

  test "a search no card matches says so, and the notes for Starred and Recent wait hidden", %{
    conn: conn,
    page: page
  } do
    {:ok, view, _html} = open_builder(conn, page)

    search(view, "zzzznothing")

    assert cards(view) == []
    assert has_element?(view, "#pb-palette p", "No components match.")
    assert has_element?(view, ~s(#pb-palette [data-role="pb-count"]), "0")
    assert has_element?(view, "#pb-palette-empty-fav[hidden]")
    assert has_element?(view, "#pb-palette-empty-recent[hidden]")

    view |> element(~s([data-for="pb-palette-search"])) |> render_click()
    assert view |> element("#pb-palette-search") |> render() =~ ~s(value="")
    refute has_element?(view, "#pb-palette p", "No components match.")
  end

  test "each card carries what the drag reads and arms the component on a press", %{
    conn: conn,
    page: page
  } do
    {:ok, view, _html} = open_builder(conn, page)

    assert has_element?(
             view,
             ~s(#pb-comp-hero-card[phx-hook="PbPaletteItem"][draggable="true"][data-template][phx-value-name="hero-card"])
           )

    assert has_element?(
             view,
             ~s([data-role="pb-compcell"][data-name="hero-card"] [data-role="pb-fav"])
           )

    view |> element("#pb-comp-hero-card") |> render_click()

    assert editor(view).picked == "hero-card"
    assert has_element?(view, "#pb-comp-hero-card.border-\\[\\#4f4bcc\\]")
    assert has_text?(view, "#pb-palette", "Placing hero-card")
  end

  test "the panel is the table, so the Starred and Recent hook sees each patch of the cards", %{
    conn: conn,
    page: page
  } do
    {:ok, view, _html} = open_builder(conn, page)

    assert has_element?(
             view,
             ~s(#pb-palette[data-phx-component][phx-hook="PbPalettePrefs"][data-scope])
           )

    render_click(view, "set_left_tab", %{"tab" => "blocks"})
    assert palette_hidden?(view)
    assert has_element?(view, "#pb-comp-hero-card")

    render_click(view, "set_left_tab", %{"tab" => "components"})
    refute palette_hidden?(view)
    assert has_element?(view, "#pb-palette.flex")
  end

  test "searching and choosing a chip read nothing from the database", %{conn: conn, page: page} do
    {:ok, view, _html} = open_builder(conn, page)
    render_async(view)
    ref = :telemetry_test.attach_event_handlers(self(), [@query])

    search(view, "kit")
    chip(view, "form")
    search(view, "")
    chip(view, "all")

    assert ~w(hero-card kit-field kit-photo) -- cards(view) == []
    refute_received {@query, ^ref, _measurements, _meta}
  end

  describe "the G and T chips" do
    setup do
      create_component!(site_id: nil, name: "kit-global", type: "layout")
      :ok
    end

    defp scope_chip(view, scope),
      do: view |> element(~s(#pb-palette-scope-#{scope})) |> render_click()

    defp scope_on?(view, scope),
      do: has_element?(view, ~s(#pb-palette-scope-#{scope}[aria-pressed="true"]))

    test "both are on at first, and show every component", %{conn: conn, page: page} do
      {:ok, view, _html} = open_builder(conn, page)

      assert scope_on?(view, "global")
      assert scope_on?(view, "tenant")
      assert ~w(hero-card kit-field kit-global kit-photo) -- cards(view) == []
      assert live_assigns(view).palette_scope == "all"
    end

    test "a press isolates a chip, and the other chip brings both back", %{
      conn: conn,
      page: page
    } do
      {:ok, view, _html} = open_builder(conn, page)

      scope_chip(view, "global")
      assert scope_on?(view, "global")
      refute scope_on?(view, "tenant")
      assert cards(view) == ["kit-global"]
      assert live_assigns(view).palette_scope == "global"

      scope_chip(view, "tenant")
      assert scope_on?(view, "global")
      assert scope_on?(view, "tenant")
      assert ~w(hero-card kit-field kit-global kit-photo) -- cards(view) == []
      assert live_assigns(view).palette_scope == "all"

      scope_chip(view, "tenant")
      assert scope_on?(view, "tenant")
      refute scope_on?(view, "global")
      assert Enum.sort(cards(view)) == ~w(hero-card kit-field kit-photo)
      assert live_assigns(view).palette_scope == "tenant"

      scope_chip(view, "global")
      assert scope_on?(view, "global")
      assert scope_on?(view, "tenant")
      assert live_assigns(view).palette_scope == "all"
    end

    test "the last chip that is on cannot be turned off", %{conn: conn, page: page} do
      {:ok, view, _html} = open_builder(conn, page)

      scope_chip(view, "global")
      assert has_element?(view, ~s(#pb-palette-scope-global[aria-disabled="true"]))
      refute has_element?(view, ~s(#pb-palette-scope-global[phx-click]))
      refute has_element?(view, ~s(#pb-palette-scope-tenant[aria-disabled]))

      assert cards(view) == ["kit-global"]
      assert scope_on?(view, "global")
      assert live_assigns(view).palette_scope == "global"
    end

    test "a chip keeps the search and the category, and an empty answer says so", %{
      conn: conn,
      page: page
    } do
      {:ok, view, _html} = open_builder(conn, page)

      search(view, "kit")
      assert Enum.sort(cards(view)) == ~w(kit-field kit-global kit-photo)

      scope_chip(view, "tenant")
      assert Enum.sort(cards(view)) == ~w(kit-field kit-photo)

      chip(view, "media")
      assert cards(view) == ["kit-photo"]
      assert view |> element("#pb-palette-search") |> render() =~ ~s(value="kit")

      search(view, "global")
      assert cards(view) == []
      assert has_element?(view, "#pb-palette p", "No components match.")

      chip(view, "all")
      scope_chip(view, "global")
      assert cards(view) == ["kit-global"]

      search(view, "")
      assert live_assigns(view).palette_scope == "all"
    end

    test "a chip reads nothing from the database", %{conn: conn, page: page} do
      {:ok, view, _html} = open_builder(conn, page)
      render_async(view)
      ref = :telemetry_test.attach_event_handlers(self(), [@query])

      scope_chip(view, "global")
      scope_chip(view, "tenant")

      assert ~w(hero-card kit-field kit-global kit-photo) -- cards(view) == []
      refute_received {@query, ^ref, _measurements, _meta}
    end

    test "the chip after a press is the one the scope rules say" do
      assert PaletteCard.toggle_scope("all", :global) == "global"
      assert PaletteCard.toggle_scope("all", :tenant) == "tenant"
      assert PaletteCard.toggle_scope("global", :tenant) == "all"
      assert PaletteCard.toggle_scope("tenant", :global) == "all"
      assert PaletteCard.toggle_scope("global", :global) == "global"
      assert PaletteCard.toggle_scope("tenant", :tenant) == "tenant"
    end
  end

  describe "the read" do
    test "hands the data layer one row for each component, the search and the group applied" do
      components = [
        %{name: "b-photo", label: "Photo", description: "An image", type: "media"},
        %{name: "a-field", label: "Field", description: nil, type: "form"}
      ]

      read = fn query -> query |> Ash.read!(page: false) |> Enum.map(& &1.id) end
      listed = Ash.Query.for_read(PaletteCard, :read, %{components: components})

      assert read.(listed) == ~w(a-field b-photo)
      assert read.(Ash.Query.filter(listed, group == "media")) == ["b-photo"]
      assert read.(Ash.Query.for_read(PaletteCard, :read, %{})) == []
      assert Enum.map(PaletteCard.rows(components), & &1.group) == ~w(form media)
    end

    test "orders the cards by label in the reader's alphabet, not by bytes" do
      components =
        for {label, index} <- Enum.with_index(["Zoe", "eve", "Émile"]),
            do: %{name: "card-#{index}", label: label, description: nil, type: "layout"}

      labels =
        Localize.with_locale(:en, fn -> Enum.map(PaletteCard.rows(components), & &1.label) end)

      refute labels == Enum.sort(labels)
      assert labels == ["Émile", "eve", "Zoe"]
    end
  end
end
