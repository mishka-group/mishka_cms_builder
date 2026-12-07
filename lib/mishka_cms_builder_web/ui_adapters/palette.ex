# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.UIAdapters.Palette do
  @moduledoc """
  The UI adapter of the page editor's Components panel (`MishkaCmsBuilder.PaletteCard`): how each
  piece `MishkaCmsBuilderWeb.Templates.Palette` lays out looks, in the editor's own look.

    * `palette_head/1`: the panel's title and the count of the cards shown;
    * `palette_search/1`: the search box, the table's filter form, with its clear button;
    * `palette_chip/1`: one category chip, or All;
    * `palette_pref_chips/1`: Starred and Recent, right after All, which `PbPalettePrefs` answers
      in the browser;
    * `palette_legend/1`: what the G and T badges mean, and the note of what is being placed;
    * `palette_preview/1`: the hover preview `PbPaletteHover` fills;
    * `palette_group_head/1`: a group's dot, name and count;
    * `palette_card/1`: one card, which a press arms and a drag places;
    * `palette_read/1`: the editor's read of the components: its skeleton, its failure with Try
      again, "No components match." and the notes `PbPalettePrefs` reveals;
    * `palette_blocks/1`: what the Blocks tab holds for the same words.

  Every other component is `MishkaCmsCoreWeb.UIAdapters.Admin`'s.
  """

  use MishkaGervaz.Behaviours.UIAdapter,
    fallback: MishkaCmsCoreWeb.UIAdapters.Admin,
    pieces: [
      :palette_head,
      :palette_search,
      :palette_chip,
      :palette_pref_chips,
      :palette_legend,
      :palette_preview,
      :palette_group_head,
      :palette_card,
      :palette_read,
      :palette_blocks
    ]

  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.PaletteCard
  alias MishkaCmsBuilder.PaletteEntry
  alias MishkaCmsBuilderWeb.Live.Panels
  alias Phoenix.LiveView.JS

  attr(:count, :integer, required: true, doc: "the cards shown")

  @doc "The panel's title and the count of the cards shown."
  def palette_head(assigns) do
    ~H"""
    <div class="mb-2.5 flex items-center justify-between">
      <span class="text-[10.5px] font-bold uppercase tracking-[0.12em] text-[#6d6a63]">
        {gettext("Components")}
      </span>
      <span
        data-role="pb-count"
        class="rounded-full bg-[#f4f3ef] px-2 py-0.5 font-['Space_Grotesk'] text-[10px] font-bold text-[#6d6a63]"
      >
        {@count}
      </span>
    </div>
    """
  end

  attr(:query, :string, default: "", doc: "the words the table searches by now")
  attr(:target, :any, required: true, doc: "the table, whose `filter` event the form pushes")

  @doc """
  The search box: a form, so the table hears every change however the text arrived (typed,
  pasted, dropped, filled in), and its clear button sets the table's search to nothing.
  """
  def palette_search(assigns) do
    ~H"""
    <form
      id="pb-palette-search-form"
      phx-change="filter"
      phx-submit="filter"
      phx-target={@target}
      class="relative"
    >
      <Panels.icon
        name={:search}
        size={14}
        class="pointer-events-none absolute left-[11px] top-1/2 -translate-y-1/2 text-[#a8a5a0]"
      />
      <input
        id="pb-palette-search"
        type="text"
        value={@query}
        phx-debounce="120"
        name="search"
        autocomplete="off"
        placeholder={gettext("Search components…")}
        class="peer h-[38px] w-full rounded-[10px] border border-[#ecebe6] bg-[#faf9f6] pl-[34px] pr-[30px] text-[12px] font-medium text-[#1b1a18] outline-none focus:border-[#c3c1f0] focus:bg-white focus:shadow-[0_0_0_3px_rgba(91,87,214,.1)]"
      />
      <Panels.clear_field
        field="pb-palette-search"
        event="set_filter"
        params={%{name: "search", value: ""}}
        target={@target}
      />
    </form>
    """
  end

  attr(:cat, :string, required: true, doc: "the group the chip shows, or `all`")
  attr(:on, :boolean, default: false)

  attr(:named, :boolean,
    default: false,
    doc: "an installed extension's name, written as the extension writes it, not capitalized"
  )

  attr(:target, :any, required: true, doc: "the table, whose `set_filter` event the press pushes")

  @doc """
  One category chip: a press shows that group's cards (All clears the filter). It keeps
  `phx-value-cat`, by which `PbPalettePrefs` drops Starred or Recent when a category is chosen.
  """
  def palette_chip(assigns) do
    ~H"""
    <button
      type="button"
      phx-click={
        JS.push("set_filter",
          value: %{name: "group", value: (@cat == "all" && "") || @cat},
          target: @target
        )
      }
      phx-value-cat={@cat}
      class={[
        "h-7 flex-none rounded-[8px] border px-[11px] text-[11px] font-semibold",
        !@named && "capitalize",
        (@on && "border-[#dcdbf5] bg-[#f2f1fc] text-[#4f4bcc]") ||
          "border-[#ecebe6] bg-white text-[#6d6a63] hover:border-[#dcdbf5]"
      ]}
    >
      {(@cat == "all" && gettext("All")) || Panels.category_name(@cat)}
    </button>
    """
  end

  @doc """
  Starred and Recent: what one author keeps reaching for, which is not the site's data, so they
  stay in the browser (`PbPalettePrefs`) and narrow whatever the category left.
  """
  def palette_pref_chips(assigns) do
    ~H"""
    <button
      :for={
        {mode, id, glyph, label, title} <- [
          {"fav", "pb-palette-fav", :star, gettext("Starred"),
           gettext("Show only starred components")},
          {"recent", "pb-palette-recent", :clock, gettext("Recent"),
           gettext("Show only recent components")}
        ]
      }
      type="button"
      id={id}
      data-pb-prefchip={mode}
      title={title}
      class={[
        "group/chip h-7 flex-none rounded-[8px] border px-[9px] text-[11px] font-semibold",
        "inline-flex items-center gap-1.5 border-[#ecebe6] bg-white text-[#6d6a63] hover:border-[#dcdbf5]",
        "data-[on=true]:border-[#dcdbf5] data-[on=true]:bg-[#f2f1fc] data-[on=true]:text-[#4f4bcc]"
      ]}
    >
      <Panels.icon name={glyph} size={12} class="group-data-[on=true]/chip:text-[#e0a52a]" />{label}
    </button>
    """
  end

  attr(:scope, :string,
    default: "all",
    doc: "the chips that are on: `all` (both), `global` or `tenant`"
  )

  attr(:picked, :any, default: nil, doc: "the component or `{:block, id}` being placed")
  attr(:target, :any, required: true, doc: "the table, whose `set_filter` event a chip pushes")

  @doc """
  What the G and T badges on the cards mean, as two chips that filter the cards by scope, and the
  note of what is being placed. Both on shows every card; a press on one isolates its cards, and a
  press on the other brings both back. The chip that is on alone stays on: its press pushes
  nothing (`aria-disabled`).
  """
  def palette_legend(assigns) do
    assigns = assign(assigns, :chips, scope_chips(assigns.scope))

    ~H"""
    <div class="mt-2.5 flex items-center gap-1.5">
      <button
        :for={chip <- @chips}
        type="button"
        id={"pb-palette-scope-#{chip.key}"}
        data-role="pb-scope-chip"
        data-scope={chip.key}
        aria-pressed={to_string(chip.on)}
        aria-disabled={chip.last && "true"}
        phx-click={
          !chip.last &&
            JS.push("set_filter",
              value: %{name: "scope", value: (chip.next == "all" && "") || chip.next},
              target: @target
            )
        }
        class={[
          "inline-flex h-6 items-center gap-1.5 rounded-[7px] border px-1.5 text-[9.5px] font-semibold",
          (chip.on && "border-(--pb-focus-line) bg-(--pb-focus-soft) text-(--pb-text-2)") ||
            "border-(--pb-border) bg-transparent text-(--pb-text-faint) opacity-60 hover:opacity-100",
          (chip.last && "cursor-default") || "cursor-pointer"
        ]}
      >
        <span class={[
          "grid size-[15px] flex-none place-items-center rounded-[4px] font-['Space_Grotesk'] text-[10px] font-bold leading-none",
          (chip.key == "global" && "bg-[#eef1fc] text-[#4f4bcc]") || "bg-[#fbf1df] text-[#8a5514]"
        ]}>
          {chip.badge}
        </span>{chip.label}
      </button>
    </div>

    <div :if={@picked} class="mt-2 text-[10px] font-bold text-[#4f4bcc]">
      {gettext("Placing %{label} — click the canvas or a layer", label: Panels.picked_label(@picked))}
    </div>
    """
  end

  defp scope_chips(scope) do
    [
      {:global, "global", gettext("G"), gettext("Global — all sites")},
      {:tenant, "tenant", gettext("T"), gettext("Tenant only")}
    ]
    |> Enum.map(fn {which, key, badge, label} ->
      on = scope in ["all", key]
      next = PaletteCard.toggle_scope(scope, which)
      %{key: key, badge: badge, label: label, on: on, next: next, last: next == scope}
    end)
  end

  @doc "The hover preview of a card, which `PbPaletteHover` fills and moves; the server never draws into it."
  def palette_preview(assigns) do
    ~H"""
    <div
      id="pb-card-preview"
      phx-hook="PbPaletteHover"
      phx-update="ignore"
      hidden
      class="pointer-events-none fixed z-[70] w-[380px] overflow-hidden rounded-[14px] border border-[#e6e5df] bg-white shadow-[0_16px_40px_-8px_rgba(30,28,24,.22),0_2px_6px_rgba(30,28,24,.06)]"
    >
      <div class="flex items-center gap-2 border-b border-[#f0efea] px-3 py-2.5">
        <span
          data-role="pb-card-preview-global"
          class="grid size-[15px] flex-none place-items-center rounded-[4px] bg-[#eef1fc] font-['Space_Grotesk'] text-[10px] font-bold leading-none text-[#4f4bcc]"
        >
          {gettext("G")}
        </span>
        <span
          data-role="pb-card-preview-tenant"
          hidden
          class="grid size-[15px] flex-none place-items-center rounded-[4px] bg-[#fbf1df] font-['Space_Grotesk'] text-[10px] font-bold leading-none text-[#8a5514]"
        >
          {gettext("T")}
        </span>
        <span
          data-role="pb-card-preview-head"
          class="min-w-0 flex-1 truncate text-[11.5px] font-semibold leading-none text-[#3a382f]"
        ></span>
        <span
          data-role="pb-card-preview-name"
          class="max-w-[45%] flex-none truncate font-['Space_Grotesk'] text-[9.5px] font-semibold leading-none text-[#a8a49b]"
        ></span>
      </div>
      <div
        data-role="pb-card-preview-body"
        class="relative h-[150px] bg-[#fcfcfb] transition-[height] duration-150"
      >
        <div class="pointer-events-none absolute inset-0 z-[1] ring-1 ring-inset ring-[#f0efea]">
        </div>
        <div
          data-role="pb-card-preview-note"
          class="absolute inset-0 grid place-items-center px-5 text-center text-[11px] font-medium leading-[1.5] text-[#8b877e]"
        >
        </div>
        <iframe
          data-role="pb-card-preview-frame"
          title={gettext("What this component looks like")}
          sandbox="allow-same-origin"
          scrolling="no"
          class={[
            "pointer-events-none absolute left-0 top-0 origin-top-left border-0 bg-white opacity-0 transition-opacity duration-150",
            Panels.document_frame()
          ]}
        ></iframe>
      </div>
      <div class="flex items-center gap-1.5 border-t border-[#f0efea] bg-[#fbfbf9] px-3 py-[7px] text-[9.5px] font-semibold text-[#a8a49b]">
        {gettext("Click to place, or drag onto the canvas")}
      </div>
    </div>
    """
  end

  attr(:group, :string, required: true)
  attr(:count, :integer, required: true)

  @doc "A group's head: its dot, its name and how many of its cards are shown."
  def palette_group_head(assigns) do
    ~H"""
    <div class="mb-2.5 flex items-center gap-2">
      <span
        class="size-[5px] flex-none rounded-full"
        style={"background:#{Panels.category_dot(@group)}"}
      />
      <span class="text-[10px] font-bold uppercase tracking-[0.11em] text-[#6d6a63]">
        {String.upcase(Panels.category_name(@group))}
      </span>
      <span class="h-px flex-1 bg-[#f0efea]"></span>
      <span class="font-['Space_Grotesk'] text-[9.5px] font-semibold text-[#6d6a63]">
        {@count}
      </span>
    </div>
    """
  end

  attr(:entry, :map, required: true, doc: "the component, a `MishkaCmsBuilder.PaletteEntry`")
  attr(:label, :string, required: true, doc: "the card's label, its kit prefix left out")

  attr(:template, :string,
    required: true,
    doc: "the markup a drag carries, through the site's preset, the same a press places"
  )

  attr(:picked, :any, default: nil)

  @doc """
  One card: a press arms the component (`pick`) and a drag (`PbPaletteItem`) carries its
  `data-template`. The kind of component is on its glyph (a live component's bolt), its examples
  button sits over the top-left corner and its star over the bottom-right, so every card is the
  same size. The star carries no event: starring is the browser's (`PbPalettePrefs`).
  """
  def palette_card(assigns) do
    ~H"""
    <span
      data-role="pb-compcell"
      data-name={@entry.name}
      data-label={@label}
      data-scope={(@entry.global? && "global") || "tenant"}
      class="group relative block"
    >
      <button
        type="button"
        id={"pb-comp-#{@entry.name}"}
        phx-hook="PbPaletteItem"
        draggable="true"
        data-template={@template}
        phx-click="pick"
        phx-value-name={@entry.name}
        aria-label={
          (@entry.global? &&
             gettext("Global · %{name} — click to place, or drag onto the canvas",
               name: @entry.name
             )) ||
            gettext("Tenant · %{name} — click to place, or drag onto the canvas",
              name: @entry.name
            )
        }
        class={[
          "relative flex h-[92px] w-full cursor-grab flex-col items-center gap-2 rounded-[12px] border px-2 pb-[11px] pt-[13px]",
          "shadow-[0_1px_2px_rgba(30,28,24,.04)] hover:border-[#dcdbf5] hover:shadow-[0_4px_12px_rgba(30,28,24,.07)]",
          (@picked == @entry.name && "border-[#4f4bcc] bg-[#f2f1fc]") ||
            ((@entry.global? && "border-[#ecebe6] bg-white") || "border-[#f0e6cd] bg-white")
        ]}
      >
        <span
          title={
            (@entry.global? && gettext("Global component — all sites")) ||
              gettext("Tenant component — this site only")
          }
          class={[
            "pointer-events-none absolute right-1.5 top-1.5 grid size-[15px] place-items-center rounded-[4px]",
            "font-['Space_Grotesk'] text-[10px] font-bold leading-none",
            (@entry.global? && "bg-[#eef1fc] text-[#4f4bcc]") || "bg-[#fbf1df] text-[#8a5514]"
          ]}
        >
          {(@entry.global? && gettext("G")) || gettext("T")}
        </span>
        <span class="relative flex-none">
          <span
            class="grid size-[30px] place-items-center rounded-[9px]"
            style={"background:#{Panels.category_tint(@entry.type)};color:#{Panels.category_dot(@entry.type)}"}
          >
            <Panels.icon name={Panels.entry_icon(@entry)} size={16} />
          </span>
          <span
            :if={PaletteEntry.optional(@entry, :stateful?)}
            data-role="pb-livedot"
            title={gettext("Live component — keeps its own state and answers its own events")}
            class="absolute -bottom-[3px] -right-[3px] grid size-[13px] place-items-center rounded-full border border-white bg-[#4f4bcc] text-white"
          >
            <Panels.icon name={:bolt} size={8} />
          </span>
        </span>
        <span class="line-clamp-2 w-full flex-none text-center text-[10.5px] font-semibold leading-[1.3] text-[#3a382f] [word-break:break-word]">
          {@label}
        </span>
      </button>
      <button
        :if={
          PaletteEntry.optional(@entry, :has_examples?) ||
            PaletteEntry.optional(@entry, :offers_options?)
        }
        type="button"
        data-role="pb-variantbtn"
        phx-click="show_examples"
        phx-value-name={@entry.name}
        aria-label={gettext("Browse examples for %{name}", name: @entry.name)}
        title={gettext("Browse the example variants of this component")}
        class="absolute left-px top-px grid size-6 place-items-center"
      >
        <span
          data-role="pb-variantdot"
          class="pointer-events-none grid size-[15px] place-items-center rounded-[4px] bg-[#fbf1df] font-['Space_Grotesk'] text-[10px] font-bold leading-none text-[#8a5514]"
        >
          !
        </span>
      </button>
      <button
        type="button"
        data-role="pb-fav"
        title={gettext("Keep this one at hand")}
        aria-label={gettext("Star %{name}", name: @entry.name)}
        class={[
          "absolute bottom-[3px] right-[3px] grid size-[19px] place-items-center rounded-[6px]",
          "text-[#c8c5bd] opacity-0 hover:bg-[#f6f5f2] hover:text-[#e0a52a]",
          "group-hover:opacity-100 focus-visible:opacity-100",
          "data-[on=true]:text-[#e0a52a] data-[on=true]:opacity-100"
        ]}
      >
        <Panels.icon name={:star} size={12} />
      </button>
    </span>
    """
  end

  attr(:state, :atom,
    required: true,
    values: [:loading, :failed, :ok],
    doc: "the state of the editor's read of the components"
  )

  attr(:empty?, :boolean, default: false, doc: "whether no card is shown")

  attr(:hits?, :boolean,
    default: false,
    doc: "whether the Blocks tab holds something for the words"
  )

  @doc """
  The editor's read of the components. While it runs, a skeleton the height the list will be; a
  failed read is not an empty site, so it says so and offers Try again (`retry_palette`), which
  keeps the document, the history and the selection. Once read, "No components match." when no
  card is shown, and the notes for an empty Starred or Recent, drawn hidden for `PbPalettePrefs`
  to reveal.
  """
  def palette_read(%{state: :loading} = assigns) do
    ~H"""
    <div data-role="pb-palette-skeleton" class="px-1">
      <div :for={group <- 1..2} class="mb-4">
        <div class="mb-[9px] h-[9px] w-[64px] animate-pulse rounded-[3px] bg-[#ecebe6]"></div>
        <div class="grid grid-cols-2 gap-[9px]">
          <div
            :for={tile <- 1..4}
            id={"pb-palette-skel-#{group}-#{tile}"}
            class="h-[92px] animate-pulse rounded-[13px] border border-[#f0efea] bg-[#faf9f6]"
          >
          </div>
        </div>
      </div>
    </div>
    """
  end

  def palette_read(%{state: :failed} = assigns) do
    ~H"""
    <div class="px-2.5 py-10 text-center">
      <p class="text-[12px] font-medium text-[#c0473d]">
        {gettext("The component list could not be loaded.")}
      </p>
      <button
        type="button"
        id="pb-palette-retry"
        phx-click="retry_palette"
        class="mt-3 inline-flex h-[28px] items-center gap-1.5 rounded-[8px] border border-[#ecebe6] bg-white px-3 text-[11px] font-bold text-[#3a382f] hover:border-[#c3c1f0] hover:text-[#4f4bcc]"
      >
        <Panels.icon name={:undo} size={12} /> {gettext("Try again")}
      </button>
    </div>
    """
  end

  def palette_read(assigns) do
    ~H"""
    <p
      :if={@empty?}
      class={[
        "px-2.5 text-center text-[12px] font-medium text-[#6d6a63]",
        (@hits? && "pb-4 pt-6") || "py-10"
      ]}
    >
      {gettext("No components match.")}
    </p>
    <p
      :for={
        {id, copy} <- [
          {"pb-palette-empty-fav",
           gettext("Nothing starred yet — press ★ on a card to keep it here.")},
          {"pb-palette-empty-recent", gettext("Nothing placed yet. What you use will collect here.")}
        ]
      }
      id={id}
      hidden
      class="px-2.5 py-10 text-center text-[12px] font-medium text-[#6d6a63]"
    >
      {copy}
    </p>
    """
  end

  attr(:hits, :list, required: true, doc: "the Blocks tab's sections, then its elements")
  attr(:query, :string, required: true, doc: "the words searched by, carried into the Blocks tab")
  attr(:empty?, :boolean, default: false, doc: "whether no card is shown")
  attr(:picked, :any, default: nil)

  @doc """
  What the Blocks tab holds for the same words: the first four, each placed from here as from its
  own tab (`pick_block`, or a drag), and a button into the Blocks tab with the words in its box and
  its chips on All. A `div`, not a `section`: `PbPalettePrefs` hides every `section` of the list
  that holds no visible card.
  """
  def palette_blocks(assigns) do
    ~H"""
    <div id="pb-palette-blocks" data-role="pb-palette-blocks">
      <div class="mb-2.5 flex items-center gap-2">
        <span class="size-[5px] flex-none rounded-full bg-[#4f4bcc]"></span>
        <span class="text-[10px] font-bold uppercase tracking-[0.11em] text-[#6d6a63]">
          {(@empty? && gettext("In Blocks")) || gettext("Also in Blocks")}
        </span>
        <span class="h-px flex-1 bg-[#f0efea]"></span>
        <span class="font-['Space_Grotesk'] text-[9.5px] font-semibold text-[#6d6a63]">
          {length(@hits)}
        </span>
      </div>

      <div class="flex flex-col gap-1.5">
        <button
          :for={hit <- Enum.take(@hits, 4)}
          type="button"
          id={"pb-palette-block-#{hit.id}"}
          phx-hook="PbPaletteItem"
          draggable="true"
          data-template={hit.template}
          phx-click="pick_block"
          phx-value-block={hit.id}
          title={
            gettext("%{description} — click to place, or drag onto the canvas",
              description: translate(hit.description)
            )
          }
          class={[
            "flex w-full cursor-grab items-center gap-2 rounded-[10px] border px-2.5 py-2 text-left",
            (Panels.picked_block_id(@picked) == hit.id && "border-[#4f4bcc] bg-[#f2f1fc]") ||
              "border-[#ecebe6] bg-white hover:border-[#c9c7ee] hover:bg-[#faf9fe]"
          ]}
        >
          <span class="grid size-[22px] flex-none place-items-center rounded-[6px] bg-[#f2f1ec] text-[#6d6a63]">
            <Panels.icon
              name={(hit.kind == :section && :card) || Panels.element_icon(hit.id)}
              size={12}
            />
          </span>
          <span class="min-w-0 flex-1">
            <span class="block truncate text-[11px] font-semibold text-[#3a382f]">
              {translate(hit.title)}
            </span>
            <span class="block truncate text-[10px] text-[#6d6a63]">
              {translate(hit.description)}
            </span>
          </span>
        </button>
      </div>

      <button
        type="button"
        id="pb-palette-blocks-open"
        phx-click={open_in_blocks(@query)}
        class="mt-2 inline-flex h-[26px] items-center gap-1.5 rounded-[8px] px-2 text-[10.5px] font-bold text-[#4f4bcc] hover:bg-[#f2f1fc]"
      >
        {(length(@hits) > 4 &&
            gettext("Show all %{count} in Blocks", count: length(@hits))) ||
          gettext("Show in Blocks")}
        <Panels.icon name={:arrow_right} size={11} />
      </button>
    </div>
    """
  end

  defp open_in_blocks(query) do
    JS.push("block_cat", value: %{cat: "all"})
    |> JS.push("block_query", value: %{value: query})
    |> JS.push("set_left_tab", value: %{tab: "blocks"})
  end

  defp translate(text) when is_binary(text), do: Gettext.gettext(MishkaCmsCore.Gettext, text)
  defp translate(other), do: other
end
