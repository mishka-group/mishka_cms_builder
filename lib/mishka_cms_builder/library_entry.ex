# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.LibraryEntry do
  @moduledoc """
  One entry of an editor kind's Library, the left panel the Automation workflow builder and every
  other editor kind draw (`MishkaCmsBuilderWeb.Live.KindChrome`). The Library is a MishkaGervaz
  table over this resource, drawn by `MishkaCmsBuilderWeb.Templates.Library` and painted by
  `MishkaCmsBuilderWeb.UIAdapters.Library`: the palette tabs, the search box, the entries under
  their section headings, the empty sentence and the note of a picked entry.

  ## A resource with no table behind it

  The entries are the kind's palette (`MishkaCmsBuilderWeb.Live.KindParts.palette/2`), worked
  out in memory from the kind and the `builder:components` plugins, never stored. So this resource
  has no data layer: Ash runs it on `Ash.DataLayer.Simple`, and its `:read` takes the palette and
  the tab as arguments and hands the tab's entries to the data layer, which applies the search and
  the sort in memory. The read costs no query.

  The table finds the palette in its `path_params` (`t:context/0`), which the Library's mount fills
  from the kind's host. When the palette or the picked entry changes, the table is handed new
  `path_params` and reads again by itself.

  ## Read as it is drawn

  The table reads in the LiveView's own process (`read_in_process true`), so the entries are in
  the first render, before the socket connects too, and in the render that answers each keystroke
  in the search box and each press on a tab: there is no loading state, no skeleton and no pager.
  A kind's palette is a few dozen entries, so every one is read in one page.

  ## The tab and the search

  The tabs are the table's `:tab` filter. It has `visible false`, so the search box's form keeps
  it when it changes, and the tab buttons set it with the table's `set_filter` event. Its value
  reaches the read as the `tab` argument (its `apply`): a tab the palette no longer holds, or none,
  is the first tab, as before. The search is the `:search` text filter over what each entry is
  found by, in the reader's language and matched without case, as Quick add on the canvas finds it:
  its label, its hint (`line`), its section and the other `words` people know it by.

  The table's `on_filter` hook sends the page `{MishkaCmsBuilder.LibraryEntry, :filtered, values}`,
  and the kind's host keeps them: the Library is taken out of the DOM while another left tab is
  open, and drawn again it opens with the tab and the words the reader had chosen (the mount's
  `filters`).

  ## Realtime

  Off: no resource stores or announces an entry. The palette is worked out in memory from the kind
  and its plugins, and reaches the table in its `path_params`, so the table reads again whenever it
  changes.
  """

  use Ash.Resource,
    otp_app: :mishka_cms_builder,
    domain: MishkaCmsBuilder,
    extensions: [MishkaGervaz.Resource],
    primary_read_warning?: false

  use MishkaGervaz.Messages, backend: MishkaCmsCore.Gettext

  @typedoc """
  What the Library's table is handed in its `path_params`: the kind's `palette` (its tabs, each
  `{name, label, entries}`), the key of the entry `picked` now and the `class` of the panel (the
  dulled look while the canvas is read-only).
  """
  @type context :: %{
          palette: [{String.t(), String.t(), [map()]}],
          picked: String.t() | nil,
          class: term()
        }

  mishka_gervaz do
    table do
      identity do
        name :builder_library
        route "/admin/dashboard/runtime/builder"
        stream_name :builder_library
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
          label fn -> dgettext("mishka_gervaz", "Entry") end
        end
      end

      filters do
        filter :tab, :select do
          visible false
          virtual true
          apply fn query, value, _state -> Ash.Query.set_argument(query, :tab, value) end
        end

        filter :search, :text do
          fields [:found_by]

          ui do
            label fn -> dgettext("mishka_gervaz", "Search the library") end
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
        template MishkaCmsBuilderWeb.Templates.Library
        ui_adapter MishkaCmsBuilderWeb.UIAdapters.Library
        keep_loaded_records true
      end
    end
  end

  actions do
    read :read do
      primary? true

      argument :palette, {:array, :term}, default: []
      argument :tab, :string

      pagination offset?: true,
                 required?: false,
                 countable: false,
                 default_limit: 1000,
                 max_page_size: 1000

      prepare fn query, _context -> __MODULE__.entries(query) end
    end
  end

  attributes do
    attribute :id, :string do
      primary_key? true
      allow_nil? false
      public? true
    end

    attribute :tab, :string, public?: true
    attribute :label, :string, public?: true
    attribute :found_by, :string, public?: true
    attribute :position, :integer, public?: true
    attribute :entry, :term, public?: true
  end

  @doc "The table's `on_load` hook: the palette in its `path_params` becomes the read's `palette`."
  @spec listed(Ash.Query.t(), map()) :: Ash.Query.t()
  def listed(query, %{path_params: %{palette: palette}}) when is_list(palette),
    do: Ash.Query.set_argument(query, :palette, palette)

  def listed(query, _state), do: query

  @doc """
  The table's `on_filter` hook: the page hears the filter values the reader chose, as
  `{MishkaCmsBuilder.LibraryEntry, :filtered, values}`, to hand them back when it draws the
  Library again.
  """
  @spec filtered(map(), Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def filtered(values, socket) do
    send(self(), {__MODULE__, :filtered, values})
    socket
  end

  @doc "The read's preparation: the entries of its `tab` (the first tab when it names none), handed to the data layer."
  @spec entries(Ash.Query.t()) :: Ash.Query.t()
  def entries(%Ash.Query{arguments: arguments} = query) do
    rows = rows(arguments[:palette] || [], arguments[:tab])
    Ash.DataLayer.Simple.set_data(query, rows)
  end

  @doc """
  The rows of the tab named `tab` of `palette`, in the order the kind gives them; the first tab's
  when `palette` has no tab of that name. Each row's `label` is the entry's label in the reader's
  language, and its `found_by` the text the search matches.
  """
  @spec rows([{String.t(), String.t(), [map()]}], String.t() | nil) :: [Ash.Resource.Record.t()]
  def rows([], _tab), do: []

  def rows(palette, tab) do
    {name, _label, entries} = shown_tab(palette, tab)

    for {entry, position} <- Enum.with_index(entries) do
      struct(__MODULE__, %{
        id: entry.key,
        tab: name,
        label: translate(entry.label) || "",
        found_by: found_by(entry),
        position: position,
        entry: entry
      })
    end
  end

  defp found_by(%{label: label, config: config}) do
    [label, config[:line], config[:section_label], config[:words]]
    |> Enum.map(&translate/1)
    |> Enum.filter(&is_binary/1)
    |> Enum.join(" ")
  end

  @doc "The tab of `palette` the Library shows for the `tab` filter's value: that tab, else the first."
  @spec shown_tab([{String.t(), String.t(), [map()]}], String.t() | nil) ::
          {String.t(), String.t(), [map()]}
  def shown_tab([first | _rest] = palette, tab), do: List.keyfind(palette, tab, 0, first)

  defp translate(text) when is_binary(text), do: Gettext.gettext(MishkaCmsCore.Gettext, text)
  defp translate(other), do: other
end
