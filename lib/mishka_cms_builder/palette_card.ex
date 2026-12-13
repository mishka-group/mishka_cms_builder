# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.PaletteCard do
  @moduledoc """
  One card of the page editor's Components panel: a component the page may place, a
  `MishkaCmsBuilder.PaletteEntry` from the database or an extension. The panel is a MishkaGervaz
  table over this resource, drawn by `MishkaCmsBuilderWeb.Templates.Palette` and painted by
  `MishkaCmsBuilderWeb.UIAdapters.Palette`: the count, the search box, the category chips, the
  scope legend, the cards in their groups, the loading and failed states, and what the Blocks tab
  holds for the same words.

  ## A resource with no table behind it

  The components are read once when the editor opens (`BuilderLive`'s `:palette` async read) and
  kept on the editor's session, never read again for the panel. So this resource has no data
  layer: Ash runs it on `Ash.DataLayer.Simple`, and its `:read` takes the components as an
  argument and hands one row for each to the data layer, which applies the search, the category
  and the sort in memory. The read costs no query.

  The table finds the components and what the cards draw with in its `path_params`
  (`t:context/0`), which the panel's mount fills. When the components, the picked one, the
  site's presets or whether the panel is shown change, the table is handed new `path_params` and
  reads again by itself, in memory.

  ## Read as it is drawn

  The table reads in the LiveView's own process (`read_in_process true`), so the cards are in the
  first render and in the render that answers each keystroke and each chip, with no loading state
  of the table's own and no pager: a kit is a couple of hundred components at most, read in one
  page. The skeleton the panel shows is the one of the editor's own read of the components,
  `palette_state: :loading`, as before.

  ## The category and the search

  The category chips are the table's `:group` filter (the card's extension name or its category,
  `group/1`), with `visible false`, so the search box's form keeps it when it changes; a chip sets
  it with the table's `set_filter` event, and All clears it. The search is the `:search` text
  filter over the component's name, label and description, matched without case. Starred and
  Recent stay the browser's (`PbPalettePrefs`), over the cards the table draws.

  The G and T chips of the legend are the table's `:scope` filter (`scope/1`, `toggle_scope/2`),
  also `visible false`: both on is no filter, and one chip alone shows that scope's cards, with the
  category and the search kept.

  The table's `on_filter` hook sends the page `{MishkaCmsBuilder.PaletteCard, :filtered, values}`,
  and the page keeps them, so a panel drawn again opens with the reader's words and chip (the
  mount's `filters`).

  ## Realtime

  Off: no resource stores or announces a card. The components reach the table in its
  `path_params` from the editor's session, so the table reads again whenever they change.
  """

  use Ash.Resource,
    otp_app: :mishka_cms_builder,
    domain: MishkaCmsBuilder,
    extensions: [MishkaGervaz.Resource],
    primary_read_warning?: false

  use MishkaGervaz.Messages, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.PaletteEntry
  alias MishkaCmsCore.Localized

  @typedoc """
  What the Components panel's table is handed in its `path_params`: the `components`
  (`MishkaCmsBuilder.PaletteEntry`), the `site_name` and the site's `component_presets` a card's
  drag template goes through, the component (or `{:block, id}`) `picked` now, the state of the
  editor's read of the components (`palette_state`: `:loading`, `:failed`, `:ok`, or `nil` when
  there is none), the Blocks tab's `block_library` and `element_library` the search also
  looks in, and whether the panel is `hidden` behind another left tab (kept in the page, so coming
  back costs nothing).
  """
  @type context :: %{
          components: [PaletteEntry.t()],
          site_name: String.t() | nil,
          component_presets: map(),
          picked: String.t() | {:block, String.t()} | nil,
          palette_state: :loading | :failed | :ok | nil,
          block_library: [map()],
          element_library: [map()],
          hidden: boolean()
        }

  mishka_gervaz do
    table do
      identity do
        name :builder_palette
        route "/admin/dashboard/runtime/builder"
        stream_name :builder_palette
      end

      source do
        read_in_process true

        actions do
          read :read
          get :read
        end
      end

      pagination do
        type :load_more
        page_size 1000

        ui do
          show_total false
        end
      end

      columns do
        default_sort position: :asc

        column :label do
          label fn -> dgettext("mishka_gervaz", "Component") end
        end
      end

      filters do
        filter :group, :select do
          visible false
        end

        filter :scope, :select do
          visible false
        end

        filter :search, :text do
          fields [:name, :label, :description]

          ui do
            label fn -> dgettext("mishka_gervaz", "Search components") end
          end
        end
      end

      realtime do
        enabled false
      end

      url_sync do
        enabled false
      end

      hooks do
        on_load fn query, state -> {:cont, __MODULE__.listed(query, state)} end
        on_filter fn values, socket -> __MODULE__.filtered(values, socket) end
      end

      presentation do
        template MishkaCmsBuilderWeb.Templates.Palette
        ui_adapter MishkaCmsBuilderWeb.UIAdapters.Palette
        keep_loaded_records true
      end
    end
  end

  actions do
    read :read do
      primary? true

      argument :components, {:array, :term}, default: []

      pagination offset?: true,
                 required?: false,
                 countable: false,
                 default_limit: 1000,
                 max_page_size: 1000

      prepare fn query, _context -> __MODULE__.cards(query) end
    end
  end

  attributes do
    attribute :id, :string do
      primary_key? true
      allow_nil? false
      public? true
    end

    attribute :name, :string, public?: true
    attribute :label, :string, public?: true
    attribute :description, :string, public?: true
    attribute :group, :string, public?: true
    attribute :scope, :string, public?: true
    attribute :position, :integer, public?: true
    attribute :entry, :term, public?: true
  end

  @doc "The table's `on_load` hook: the components in its `path_params` become the read's `components`."
  @spec listed(Ash.Query.t(), map()) :: Ash.Query.t()
  def listed(query, %{path_params: %{components: components}}) when is_list(components),
    do: Ash.Query.set_argument(query, :components, components)

  def listed(query, _state), do: query

  @doc """
  The table's `on_filter` hook: the page hears the filter values the reader chose, as
  `{MishkaCmsBuilder.PaletteCard, :filtered, values}`, to hand them back when it draws the panel
  again.
  """
  @spec filtered(map(), Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def filtered(values, socket) do
    send(self(), {__MODULE__, :filtered, values})
    socket
  end

  @doc "The read's preparation: one row for each of its `components`, handed to the data layer."
  @spec cards(Ash.Query.t()) :: Ash.Query.t()
  def cards(%Ash.Query{arguments: arguments} = query) do
    rows = rows(arguments[:components] || [])
    Ash.DataLayer.Simple.set_data(query, rows)
  end

  @doc """
  One row for each component, in the alphabetical order of their labels in the admin's language
  (CLDR collation, `MishkaCmsCore.Localized.sort_by/3`): `Élan` before `Zoe`.
  """
  @spec rows([PaletteEntry.t()]) :: [Ash.Resource.Record.t()]
  def rows(components) do
    components
    |> Localized.sort_by(& &1.label)
    |> Enum.with_index()
    |> Enum.map(fn {entry, position} ->
      struct(__MODULE__, %{
        id: to_string(entry.name),
        name: to_string(entry.name),
        label: entry.label,
        description: entry.description,
        group: group(entry),
        scope: scope(entry),
        position: position,
        entry: entry
      })
    end)
  end

  @doc """
  The group a card is filed under: its extension's name, or its category. The builder sets
  `group`, and an entry a plugin contributes carries its category alone.
  """
  @spec group(map()) :: String.t()
  def group(entry), do: to_string(PaletteEntry.optional(entry, :group) || entry.type || "general")

  @doc """
  Which sites the card is for, as the scope filter reads it: `"global"` for every site's, `"tenant"`
  for this site's own.
  """
  @spec scope(map()) :: String.t()
  def scope(%{global?: false}), do: "tenant"
  def scope(_entry), do: "global"

  @doc """
  The scope filter after the reader presses the G or the T chip (`which`, `:global` or `:tenant`),
  from the one it holds now (`"all"`, `"global"` or `"tenant"`). With both on, a press isolates
  that chip: G shows the global cards alone, T the tenant ones. With one on, pressing the other
  turns both on again, and pressing the one that is on changes nothing, so a chip is always on.
  """
  @spec toggle_scope(String.t(), :global | :tenant) :: String.t()
  def toggle_scope("all", :global), do: "global"
  def toggle_scope("all", :tenant), do: "tenant"
  def toggle_scope("tenant", :global), do: "all"
  def toggle_scope("global", :tenant), do: "all"
  def toggle_scope(scope, _which), do: scope

  @doc "Whether the card is an installed extension's own, filed under the extension's name."
  @spec extension?(map()) :: boolean()
  def extension?(entry), do: PaletteEntry.optional(entry, :extension?) == true
end
