# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Templates.Library do
  @moduledoc """
  A MishkaGervaz custom table template: an editor kind's Library in its left panel, over
  `MishkaCmsBuilder.LibraryEntry`.

  Top to bottom: the palette tabs (only when the kind has more than one), the search box, the
  entries of the tab shown under their section headings ("Nothing in the library matches." when
  none is left), and, while an entry is picked, the note that floats over the panel's foot, so no
  entry moves under the pointer. A tab whose body the kind draws itself
  (`MishkaCmsBuilderWeb.Live.KindParts.drawn/2`) shows the palette tabs alone, and its body stands
  under them.

  ## What it reads

  The rows are the read's: `state.loaded_records` (`keep_loaded_records true`), the shown tab's
  entries the search left, in the kind's order. The tabs, the picked entry and the panel's class
  come from the table's `path_params` (`t:MishkaCmsBuilder.LibraryEntry.context/0`); the tab shown
  and the words in the box are the table's own filter values.

  ## Which presses go where

  A tab pushes the table's own `set_filter` event (`tab`), and the search box the table's
  `filter` event, both with `phx-target={@myself}`. A press on an entry pushes `pick_entry` (or
  `add_entry` for an entry with `pick: false`) with its `key`, and Escape over the picked note
  `unpick_entry`: they carry no target and land in the kind's host. Dragging an entry onto a
  container is `PbGraph`'s drop, which reads each entry's `data-graph-entry`, `draggable` and
  `data-drag-tip`.

  ## How it looks

  Each piece is drawn by the table's UI adapter's `library_*` function,
  `MishkaCmsBuilderWeb.UIAdapters.Library`.
  """

  use MishkaGervaz.Table.Behaviours.Template
  use Gettext, backend: MishkaCmsCore.Gettext

  import MishkaGervaz.Helpers, only: [dynamic_component: 1]

  alias MishkaCmsBuilder.LibraryEntry
  alias MishkaCmsBuilderWeb.Live.KindParts

  @impl true
  def name, do: :builder_library

  @impl true
  def label, do: gettext("Library")

  @impl true
  def icon, do: "hero-squares-2x2"

  @impl true
  def description, do: gettext("The parts an editor kind adds to its document")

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
    assigns =
      assign(assigns,
        entry: record.entry,
        ui: static.ui_adapter,
        picked: state.path_params[:picked]
      )

    ~H"""
    <.dynamic_component module={@ui} function={:library_entry} entry={@entry} picked={@picked} />
    """
  end

  defp panel(%{state: state, static: static} = assigns) do
    context = (state && state.path_params) || %{}
    palette = context[:palette] || []
    filters = (state && state.filter_values) || %{}

    assigns =
      assign(assigns,
        id: static.id,
        ui: static.ui_adapter,
        palette: palette,
        tab: shown_tab(palette, filters[:tab]),
        query: filters[:search] || "",
        picked: context[:picked],
        drawn?: KindParts.drawn(palette, filters[:tab]) != nil,
        class: context[:class],
        sections: sections(assigns.rows)
      )

    ~H"""
    <div
      id={@id}
      class={[
        "relative flex min-h-0 flex-col",
        (@drawn? && ["flex-none", @picked && "pb-14"]) || "flex-1",
        @class
      ]}
    >
      <div :if={length(@palette) > 1} class="flex flex-none gap-0.5 px-3.5 pt-3">
        <div class="flex min-w-0 flex-1 gap-0.5 rounded-[10px] bg-(--pb-fill) p-[3px]">
          <.dynamic_component
            :for={{name, label, _entries} <- @palette}
            module={@ui}
            function={:library_tab}
            id={"pb-kind-library-tab-#{name}"}
            name={name}
            label={label}
            on={name == @tab}
            target={@myself}
          />
        </div>
      </div>
      <.dynamic_component
        :if={not @drawn?}
        module={@ui}
        function={:library_search}
        query={@query}
        target={@myself}
      />
      <div
        :if={not @drawn?}
        class={["min-h-0 flex-1 space-y-1 overflow-y-auto px-3.5 py-3", @picked && "pb-14"]}
      >
        <.dynamic_component
          :if={@rows == []}
          module={@ui}
          function={:library_note}
          text={gettext("Nothing in the library matches.")}
        />
        <section
          :for={{section, rows} <- @sections}
          data-testid="kind-library-section"
          class="pb-2"
        >
          <.dynamic_component :if={section} module={@ui} function={:library_section} title={section} />
          <div class={(tiles?(rows) && "grid grid-cols-2 gap-[7px]") || "space-y-1"}>
            <.render_item :for={row <- rows} record={row} static={@static} state={@state} />
          </div>
        </section>
      </div>
      <.dynamic_component :if={@picked} module={@ui} function={:library_picked} />
    </div>
    """
  end

  defp shown_tab([], _tab), do: nil

  defp shown_tab(palette, tab) do
    {name, _label, _entries} = LibraryEntry.shown_tab(palette, tab)
    name
  end

  defp sections(rows),
    do: rows |> Enum.chunk_by(& &1.entry.config[:section]) |> Enum.map(&{section_label(&1), &1})

  defp section_label([row | _rest]), do: row.entry.config[:section_label]

  defp tiles?(rows), do: Enum.all?(rows, & &1.entry.config[:tile])
end
