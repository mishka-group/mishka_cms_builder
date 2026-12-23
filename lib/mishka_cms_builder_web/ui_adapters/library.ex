# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.UIAdapters.Library do
  @moduledoc """
  The UI adapter of an editor kind's Library (`MishkaCmsBuilder.LibraryEntry`): how each piece
  `MishkaCmsBuilderWeb.Templates.Library` lays out looks, in the editor's own look.

    * `library_tab/1`: one palette tab;
    * `library_search/1`: the search box, the table's filter form;
    * `library_section/1`: a section's heading;
    * `library_entry/1`: one entry, a tile or a row, that a press picks (or adds) and a drag puts
      on a container;
    * `library_note/1`: a quiet sentence in place of the entries, such as "Nothing in the library
      matches.";
    * `library_picked/1`: the note over the panel's foot while an entry is picked.

  How an entry is drawn comes from its map (`MishkaCmsBuilderWeb.Live.KindParts.palette/2`): a
  `tile` colour (and its `ink`) makes it a tile, an `svg` is the `d` of its icon's path, drawn in
  place of a builder icon, `line` is the hint over it, `badge` a chip after its label, `drag_tip` the note a drag shows, and
  `pick: false` makes it at once when pressed, never picked or dragged.

  Every other component is `MishkaCmsCoreWeb.UIAdapters.Admin`'s.
  """

  use MishkaGervaz.Behaviours.UIAdapter,
    fallback: MishkaCmsCoreWeb.UIAdapters.Admin,
    pieces: [
      :library_tab,
      :library_search,
      :library_section,
      :library_entry,
      :library_note,
      :library_picked
    ]

  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilderWeb.Live.Panels
  alias Phoenix.LiveView.JS

  attr(:id, :string, required: true)
  attr(:name, :string, required: true, doc: "the tab's name, the `tab` filter's value")
  attr(:label, :string, required: true)
  attr(:on, :boolean, default: false, doc: "whether this tab is the one shown")
  attr(:target, :any, required: true, doc: "the table, whose `set_filter` event the press pushes")

  @doc "One palette tab: a press shows its entries."
  def library_tab(assigns) do
    ~H"""
    <button
      type="button"
      id={@id}
      phx-click={JS.push("set_filter", value: %{name: "tab", value: @name}, target: @target)}
      class={[
        "h-[30px] min-w-0 flex-1 truncate rounded-[8px] px-1 text-[10.5px] font-bold",
        (@on && "bg-(--pb-float) text-(--pb-focus) shadow-[0_1px_3px_rgba(30,28,24,.12)]") ||
          "text-(--pb-text-muted)"
      ]}
    >
      {@label}
    </button>
    """
  end

  attr(:id, :string,
    default: "pb-kind-library-search",
    doc:
      "the form's id: a tab that draws its own body and searches it with this box gives its own, as both are on the page while the tabs change"
  )

  attr(:query, :string, default: "", doc: "the words the table searches by now")
  attr(:target, :any, required: true, doc: "the table, whose `filter` event the form pushes")

  @doc "The search box: the table's filter form, with its `search` filter's input."
  def library_search(assigns) do
    ~H"""
    <form
      id={@id}
      phx-change="filter"
      phx-submit="filter"
      phx-target={@target}
      class="flex-none px-3.5 pt-3"
    >
      <input
        type="text"
        name="search"
        value={@query}
        phx-debounce="80"
        aria-label={gettext("Search the library")}
        placeholder={gettext("Search…")}
        autocomplete="off"
        class="h-8 w-full rounded-[9px] border border-(--pb-border) bg-(--pb-subtle) px-2.5 text-[12px] outline-none focus:border-(--pb-focus-glow)"
      />
    </form>
    """
  end

  attr(:title, :string, required: true, doc: "the section's label, translated here")

  @doc "A section's heading over its entries."
  def library_section(assigns) do
    ~H"""
    <h3 class="mb-1.5 mt-1 text-[10.5px] font-bold uppercase tracking-[0.06em] text-(--pb-text-muted-2)">
      {translate(@title)}
    </h3>
    """
  end

  attr(:entry, :map, required: true, doc: "the palette entry, a `:palette_entry` descriptor")
  attr(:picked, :string, default: nil, doc: "the key of the entry picked now")

  @doc """
  One entry: a press picks it (`pick_entry`), or makes it at once (`add_entry`) when its map says
  `pick: false`, and closes the narrow screen's library drawer. Its `data-graph-entry`,
  `draggable` and `data-drag-tip` are what `PbGraph`'s drag reads.
  """
  def library_entry(assigns) do
    ~H"""
    <button
      type="button"
      id={"pb-kind-entry-#{String.replace(@entry.key, ":", "-")}"}
      data-testid="kind-entry"
      data-graph-entry={@entry.key}
      draggable={to_string(@entry.config[:pick] != false)}
      data-drag-tip={@entry.config[:drag_tip]}
      phx-click={
        JS.push((@entry.config[:pick] == false && "add_entry") || "pick_entry")
        |> JS.remove_attribute("data-open-library", to: "#pb-kind-body")
      }
      phx-value-key={@entry.key}
      aria-pressed={to_string(@entry.key == @picked)}
      title={@entry.config[:line]}
      class={[
        "flex w-full min-w-0 touch-pan-y select-none items-center gap-2 border text-left font-semibold",
        (@entry.config[:tile] &&
           "min-h-[44px] rounded-[11px] px-2 py-1.5 text-[11.5px] leading-[1.25]") ||
          "rounded-[10px] px-2.5 py-2 text-[12px]",
        (@entry.key == @picked && "border-(--pb-focus-glow) bg-(--pb-focus-soft) text-(--pb-focus)") ||
          "border-(--pb-border) bg-(--pb-float) text-(--pb-text-code) hover:border-(--pb-border-hover)"
      ]}
    >
      <span
        :if={@entry.config[:svg]}
        class="grid size-[26px] flex-none place-items-center rounded-[8px]"
        style={"background:#{@entry.config[:tile] || "var(--pb-fill)"};color:#{@entry.config[:ink] || "var(--pb-text-3)"}"}
      >
        <svg
          width="13"
          height="13"
          viewBox="0 0 24 24"
          aria-hidden="true"
          fill="none"
          stroke="currentColor"
          stroke-width="1.8"
          stroke-linecap="round"
          stroke-linejoin="round"
        >
          <path d={@entry.config[:svg]} />
        </svg>
      </span>
      <Panels.icon
        :if={@entry.icon && !@entry.config[:svg]}
        name={Panels.icon_name(@entry.icon)}
        size={13}
        class="flex-none text-(--pb-text-muted)"
      />
      <span class={[
        "min-w-0",
        (@entry.config[:tile] && "break-words [hyphens:auto]") || "truncate"
      ]}>
        {translate(@entry.label)}
        <span
          :if={@entry.config[:badge]}
          class="ml-1 inline-block whitespace-nowrap rounded-full bg-(--pb-fill) px-1.5 py-px align-middle text-[9.5px] font-bold text-(--pb-text-muted)"
          data-testid="kind-entry-badge"
        >
          {translate(@entry.config[:badge])}
        </span>
      </span>
    </button>
    """
  end

  attr(:text, :string, required: true)

  @doc "A quiet sentence in place of the entries."
  def library_note(assigns) do
    ~H"""
    <p class="py-6 text-center text-[12px] font-medium text-(--pb-text-muted)">{@text}</p>
    """
  end

  @doc """
  The note over the panel's foot while an entry is picked; Escape puts the entry back
  (`unpick_entry`, to the kind's host).
  """
  def library_picked(assigns) do
    ~H"""
    <p
      id="pb-kind-library-picked"
      phx-window-keydown="unpick_entry"
      phx-key="Escape"
      class="absolute inset-x-3.5 bottom-3 z-10 rounded-[9px] bg-(--pb-focus-soft) px-2.5 py-1.5 text-[11px] font-semibold text-(--pb-focus) shadow-[0_4px_14px_rgba(30,28,24,.12)]"
    >
      {gettext("Press a group to put it there, or Escape to put it back.")}
    </p>
    """
  end

  defp translate(text) when is_binary(text), do: Gettext.gettext(MishkaCmsCore.Gettext, text)
  defp translate(other), do: other
end
