# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Templates.Palette do
  @moduledoc """
  A MishkaGervaz custom table template: the page editor's Components panel, over
  `MishkaCmsBuilder.PaletteCard`.

  Its root is the panel's `#pb-palette`: it holds the `PbPalettePrefs` hook (Starred, Recent and
  the stars, kept in the browser for the site in `data-scope`), and whether the tab is shown
  (`hidden` in the context), so the hook's `updated` runs after every patch of the cards. In its
  flex column sit three parts: the head (the title and the count of cards shown, the search box, the chips, the scope
  legend and the note of what is being placed), the hover preview `PbPaletteHover` fills, and the
  list: the cards in their groups, the editor's read of the components as a skeleton or a failure
  with Try again, "No components match.", the notes `PbPalettePrefs` reveals for Starred and
  Recent, and what the Blocks tab holds for the same words.

  ## What it reads

  The rows are the read's: `state.loaded_records` (`keep_loaded_records true`), the cards the
  category and the search left, in the order of their labels. Everything else comes from the
  table's `path_params` (`t:MishkaCmsBuilder.PaletteCard.context/0`): every component (for the
  chips, the kit prefixes and the drag templates), the site's name and presets, what is picked,
  the state of the editor's read, and the Blocks libraries. The chip that is on and the words in
  the box are the table's own filter values.

  ## Which presses go where

  A chip pushes the table's own `set_filter` event (`group`, cleared by All), the G and T chips of
  the legend the same event for `scope`, the search box and its clear button the table's `filter`
  and `set_filter` events, all with `phx-target={@myself}`.
  A card's press (`pick`), its examples button (`show_examples`), a block hit (`pick_block`),
  "Show in Blocks" and Try again (`retry_palette`) carry no target and land in the editor's page.
  Starred and Recent and the stars on the cards are the browser's (`PbPalettePrefs`).

  ## How it looks

  Each piece is drawn by the table's UI adapter's `palette_*` function,
  `MishkaCmsBuilderWeb.UIAdapters.Palette`.
  """

  use MishkaGervaz.Table.Behaviours.Template
  use Gettext, backend: MishkaCmsCore.Gettext

  import MishkaGervaz.Helpers, only: [dynamic_component: 1]

  alias MishkaCmsBuilder.Blocks
  alias MishkaCmsBuilder.PaletteCard
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsCore.Localized

  @impl true
  def name, do: :builder_palette

  @impl true
  def label, do: gettext("Components")

  @impl true
  def icon, do: "hero-squares-2x2"

  @impl true
  def description, do: gettext("The components the page can place")

  @impl true
  def features, do: [:filter]

  @impl true
  def default_options, do: []

  @impl true
  def render_loading(assigns), do: panel(assign(assigns, :rows, []))

  @impl true
  def render(assigns), do: panel(assign(assigns, :rows, assigns.state.loaded_records || []))

  @impl true
  def render_item(%{record: record, static: static, state: state} = assigns) do
    context = state.path_params

    assigns =
      assign(assigns,
        entry: record.entry,
        ui: static.ui_adapter,
        context: context,
        prefixes: assigns[:prefixes] || Panels.kit_prefixes(context[:components] || [])
      )

    ~H"""
    <.dynamic_component
      module={@ui}
      function={:palette_card}
      entry={@entry}
      label={Panels.short_label(@entry, @prefixes)}
      template={
        MishkaCmsBuilder.Presets.template(
          @entry,
          @context[:site_name],
          @context[:component_presets] || %{},
          @context[:components] || []
        )
      }
      picked={@context[:picked]}
    />
    """
  end

  defp panel(%{state: state, static: static} = assigns) do
    context = (state && state.path_params) || %{}
    filters = (state && state.filter_values) || %{}
    components = context[:components] || []
    query = filters[:search] || ""

    assigns =
      assign(assigns,
        id: static.id,
        ui: static.ui_adapter,
        context: context,
        query: query,
        cat: filters[:group] || "all",
        scope: filters[:scope] || "all",
        categories: categories(components),
        named: extension_groups(components),
        prefixes: Panels.kit_prefixes(components),
        groups: groups(assigns.rows),
        hits: block_hits(context, query)
      )

    ~H"""
    <div
      id={@id}
      phx-hook="PbPalettePrefs"
      data-scope={@context[:site_name] || "global"}
      data-showing={to_string(!@context[:hidden])}
      class={["min-h-0 flex-1 flex-col", (@context[:hidden] && "hidden") || "flex"]}
    >
      <div class="flex-none px-3.5 pb-2.5 pt-3.5">
        <.dynamic_component module={@ui} function={:palette_head} count={length(@rows)} />
        <.dynamic_component module={@ui} function={:palette_search} query={@query} target={@myself} />
        <div
          id="pb-palette-cats"
          data-role="pb-cats"
          phx-hook="PbDragScroll"
          class="mt-2.5 flex cursor-grab gap-[5px] overflow-x-auto [scrollbar-width:none] select-none [&::-webkit-scrollbar]:hidden"
        >
          <.dynamic_component
            module={@ui}
            function={:palette_chip}
            cat="all"
            on={@cat == "all"}
            target={@myself}
          />
          <.dynamic_component module={@ui} function={:palette_pref_chips} />
          <.dynamic_component
            :for={cat <- @categories}
            module={@ui}
            function={:palette_chip}
            cat={cat}
            on={@cat == cat}
            named={cat in @named}
            target={@myself}
          />
        </div>
        <.dynamic_component
          module={@ui}
          function={:palette_legend}
          scope={@scope}
          picked={@context[:picked]}
          target={@myself}
        />
      </div>

      <.dynamic_component module={@ui} function={:palette_preview} />

      <div
        data-role="pb-comps"
        class="min-h-0 flex-1 overflow-y-auto px-3.5 pb-[18px] pt-1 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
      >
        <section
          :for={{group, rows} <- @groups}
          data-role="pb-group"
          data-group={group}
          class="mb-4"
        >
          <.dynamic_component
            module={@ui}
            function={:palette_group_head}
            group={group}
            count={length(rows)}
          />
          <div class="grid grid-cols-2 content-start gap-2">
            <.render_item
              :for={row <- rows}
              record={row}
              static={@static}
              state={@state}
              prefixes={@prefixes}
            />
          </div>
        </section>
        <.dynamic_component
          :if={@context[:palette_state]}
          module={@ui}
          function={:palette_read}
          state={@context[:palette_state]}
          empty?={@rows == []}
          hits?={@hits != []}
        />
        <.dynamic_component
          :if={@hits != []}
          module={@ui}
          function={:palette_blocks}
          hits={@hits}
          query={@query}
          empty?={@rows == []}
          picked={@context[:picked]}
        />
      </div>
    </div>
    """
  end

  defp groups(rows) do
    rows
    |> Enum.group_by(& &1.group)
    |> Map.to_list()
    |> Localized.sort_by(&elem(&1, 0))
    |> Enum.sort_by(fn {_group, [row | _rest]} -> not PaletteCard.extension?(row.entry) end)
    |> Enum.map(fn {group, group_rows} -> {group, Localized.sort_by(group_rows, & &1.label)} end)
  end

  defp categories(components) do
    components
    |> Enum.uniq_by(&PaletteCard.group/1)
    |> Localized.sort_by(&PaletteCard.group/1)
    |> Enum.sort_by(&(not PaletteCard.extension?(&1)))
    |> Enum.map(&PaletteCard.group/1)
  end

  defp extension_groups(components),
    do:
      for(
        entry <- components,
        PaletteCard.extension?(entry),
        uniq: true,
        do: PaletteCard.group(entry)
      )

  defp block_hits(context, query) do
    case String.trim(query) do
      "" ->
        []

      _words ->
        Enum.map(
          Blocks.filter(context[:block_library] || [], "all", query),
          &Map.put(&1, :kind, :section)
        ) ++
          Enum.map(
            Blocks.filter(context[:element_library] || [], "all", query),
            &Map.put(&1, :kind, :element)
          )
    end
  end
end
