# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindParts do
  @moduledoc """
  The parts of an editor kind's page that plugins add to: its right rail, its ⌘K commands, the
  toolbar over its canvas and its top bar buttons. Its Audit's findings, fixes and insights are
  collected by `MishkaCmsBuilderWeb.Live.KindAudit`.

  Each one is collected on the same `builder:*` registry the page editor collects
  (`MishkaCmsCore.Builder.Events`) and kept to the kind's key with
  `MishkaCmsCore.Builder.Descriptor.for_editor/2`, then to what the viewer may see with
  `Descriptor.permitted/2`. The seed is the kind's own `rail`, `toolbar` and `topbar` sections
  (`MishkaCmsCore.Builder.Kind.Dsl`), turned into descriptors tagged `editors: [key]`, and the
  builder's own entries for every kind. So there is one way in: a third extension adds a rail tab
  to a workflow editor with the hook it would use for the page editor, naming the kind's key in
  `editors`, and an entry that names no `editors` stays in the page editor.

  | Part | Registry | Seed |
  |---|---|---|
  | left panel and right rail | `builder:rails` | Layers, Assistant and Audit, then the kind's `rail` tabs (`rails/2`) |
  | ⌘K | `builder:commands` | Undo, Redo, one per view, the bars' buttons, Fit, History, Shortcuts, Preview, the publish menu |
  | canvas toolbar | `builder:canvas:toolbar` | the kind's `toolbar` actions |
  | Audit | `builder:audit:checks`, `builder:audit:fixes`, `builder:audit:insights` | the document's `problems/2` (collected by `MishkaCmsBuilderWeb.Live.KindAudit`) |
  | library | `builder:components` | the entries of the kind's `palette` tabs, or the body one draws itself (`palette/2`) |
  | view switch | `builder:views` | the kind's `editor views` |
  | History sheet | `builder:sheet:tabs` | History |
  | right-press menu | `builder:context:actions` | the builder's own items, below |

  The top bar's buttons are the kind's `topbar` section alone: no registry collects them.
  """
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.Assistant
  alias MishkaCmsBuilder.Graph.Edge
  alias MishkaCmsBuilder.LibraryEntry
  alias MishkaCmsCore.Builder.Descriptor
  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Builder.Kind.Info

  @doc """
  The panel tabs of `kind` that `actor` may see, split between the two sides: `%{left:, right:}`.

  The left panel holds the Inspector: the tabs that follow what is chosen on the canvas (a tab
  that names a `selection`), drawn as one tab, Inspector, that shows the one for what is chosen
  (`MishkaCmsBuilderWeb.Live.KindChrome`). The kind's first tab, when it names no `selection` and a
  later one does, is what the Inspector shows while nothing is chosen, such as a workflow's own
  settings: its descriptor carries `config.empty: true`. A plugin's tab may say the same with
  `config: %{empty: true}`, or follow a selection with `config: %{selection: :node}`. A plugin's
  tab that says `config: %{side: :left}` gets a left tab of its own.

  The right rail is the page editor's: Layers (when `MishkaCmsCore.Builder.Kind.Info.tree?/1`),
  Assistant and Audit, the builder's own (their `render` is `nil`), then the kind's tabs that follow
  no selection and every other plugin tab. The Assistant tab takes the `render` of the assistant the
  site `site_id` uses (`MishkaCmsBuilder.Assistant.pick/3`); with none it draws the builder's empty
  state (`MishkaCmsBuilderWeb.Live.KindAssistant`), told by `config.pick` whether there is one to
  pick. The Audit tab's `config.asks?` says whether that assistant takes a finding
  (`MishkaCmsBuilder.Assistant.takes?/1`). A seeded key stays the builder's (`MishkaCmsCore.Builder.Events.collect/2`). A tab with
  `config.chip_of` is drawn by the tab it names, as a chip, and is on neither side.
  """
  @spec rails(module(), map() | nil, String.t() | nil) :: %{
          left: [Descriptor.t()],
          right: [Descriptor.t()]
        }
  def rails(kind, actor, site_id \\ nil) do
    key = Info.editor_key!(kind)
    tabs = Enum.reject(Info.rail(kind), &(&1.render == :assistant))
    empty = empty_tab(tabs)

    own =
      tabs
      |> Enum.with_index(1)
      |> Enum.map(fn {tab, index} ->
        descriptor(key, :rail_tab, tab.name, tab.label, 100 + index * 10,
          icon: tab.icon,
          render: tab.render,
          config: %{selection: tab.selection, empty: tab.name == empty, own: true}
        )
      end)

    collected = Events.collect(:rails, seeded(key, kind) ++ own)
    pick = Assistant.pick(collected, key, site_id, actor)

    {left, right} =
      collected
      |> Enum.reject(&Assistant.assistant?/1)
      |> kept(key, actor)
      |> Enum.map(&with_assistant(&1, pick))
      |> Enum.reject(& &1.config[:chip_of])
      |> Enum.split_with(&left?/1)

    %{left: left, right: right}
  end

  defp seeded(key, kind) do
    layers =
      case Info.tree?(kind) do
        true -> [descriptor(key, :rail_tab, :layers, gettext_noop("Layers"), 10, icon: "layers")]
        false -> []
      end

    layers ++
      [
        descriptor(key, :rail_tab, :assistant, gettext_noop("Assistant"), 20, icon: "sparkle"),
        descriptor(key, :rail_tab, :audit, gettext_noop("Audit"), 30, icon: "shield")
      ]
  end

  defp with_assistant(%{key: "assistant"} = tab, {:ok, %{render: render}}),
    do: %{tab | render: render}

  defp with_assistant(%{key: "assistant"} = tab, pick), do: %{tab | config: %{pick: pick}}

  defp with_assistant(%{key: "audit", render: nil} = tab, {:ok, assistant}),
    do: %{tab | config: Map.put(tab.config || %{}, :asks?, Assistant.takes?(assistant))}

  defp with_assistant(tab, _pick), do: tab

  @doc """
  Whether a panel tab stands in the left panel: it follows the selection (so it is the
  Inspector), or it asks for the left with `config.side`.
  """
  @spec left?(Descriptor.t()) :: boolean()
  def left?(%{config: config} = tab), do: follows?(tab) or config[:side] in [:left, "left"]

  @doc """
  Whether a panel tab follows what is chosen: it is one of the Inspector's, shown for its
  `selection`, or while nothing is chosen when it says `empty`.
  """
  @spec follows?(Descriptor.t()) :: boolean()
  def follows?(%{config: config}), do: config[:selection] != nil or config[:empty] == true

  @doc """
  The keys of the left panel's tabs, in order: `"library"` when the kind has a library,
  `"inspector"` when a tab follows the selection, then each plugin tab asking for the left.
  """
  @spec left_keys(list(), %{left: [Descriptor.t()]}) :: [String.t()]
  def left_keys(palette, %{left: left}) do
    library = (palette != [] && ["library"]) || []
    inspector = (Enum.any?(left, &follows?/1) && ["inspector"]) || []

    library ++ inspector ++ for(tab <- left, not follows?(tab), do: tab.key)
  end

  defp empty_tab([%{selection: nil, name: name} | rest]) do
    case Enum.any?(rest, & &1.selection) do
      true -> name
      false -> nil
    end
  end

  defp empty_tab(_tabs), do: nil

  @doc """
  The ⌘K commands of `kind` that `actor` may see: Undo, Redo and one per view, then every button
  of the toolbar and the top bar with a written label, Fit, the History sheet, the shortcuts, and
  Preview and the publish menu's items when the kind has them (`Info.preview?/1`, `Info.stage?/1`).

  A command the builder answers through an event it already has carries that event in its
  `config` (`%{event: "kind_action", value: %{key: "tidy"}}`): the palette pushes it, so running a
  command does what pressing its button does.
  """
  @spec commands(module(), map() | nil) :: [Descriptor.t()]
  def commands(kind, actor) do
    key = Info.editor_key!(kind)

    views =
      kind
      |> Info.editor_views!()
      |> Enum.with_index()
      |> Enum.map(fn {view, index} ->
        descriptor(key, :command, "view_#{view}", view_label(view), 50 + index,
          icon: view_icon(view),
          description: gettext_noop("Switch the view")
        )
      end)

    seed =
      [
        descriptor(key, :command, :undo, gettext_noop("Undo"), 30,
          shortcut: "⌘Z",
          icon: "undo",
          description: gettext_noop("Step back one change")
        ),
        descriptor(key, :command, :redo, gettext_noop("Redo"), 40,
          shortcut: "⇧⌘Z",
          icon: "redo",
          description: gettext_noop("Step forward again")
        )
      ] ++ views ++ buttons(key, kind) ++ builder_commands(key, kind)

    :commands
    |> Events.collect(seed)
    |> kept(key, actor)
  end

  defp buttons(key, kind) do
    (Info.toolbar(kind) ++ Info.topbar(kind))
    |> Enum.filter(&is_binary(&1.label))
    |> Enum.with_index()
    |> Enum.map(fn {action, index} ->
      descriptor(key, :command, "action_#{action.name}", action.label, 60 + index,
        icon: action.icon || "bolt",
        description: gettext_noop("The same as its button on the editor's bar"),
        config: %{event: "kind_action", value: %{key: to_string(action.name)}}
      )
    end)
  end

  defp builder_commands(key, kind) do
    stage =
      case Info.stage?(kind) do
        true ->
          [
            {:publish, gettext_noop("Publish"), "rocket", nil, "stage_publish", %{},
             gettext_noop("Make the draft live")},
            {:save_draft, gettext_noop("Save a named draft"), "draft", "⌘S", "draft_save_as", %{},
             gettext_noop("Keep this draft under a name")},
            {:live_again, gettext_noop("Start again from the live version"), "refresh", nil,
             "snapshot_use", %{ref: "live"}, gettext_noop("The draft becomes what is live now")}
          ]

        false ->
          []
      end

    preview =
      case Info.preview?(kind) do
        true ->
          [
            {:preview, Info.preview_label!(kind), "eye", "⌘P", "preview_toggle", %{},
             gettext_noop("Try the draft out on the canvas")}
          ]

        false ->
          []
      end

    ([
       {:fit, gettext_noop("Fit"), "frames", "⇧1", "shortcut", %{key: "fit"},
        gettext_noop("Show everything on the canvas")},
       {:history, gettext_noop("History"), "history", nil, "open_sheet", %{tab: "history"},
        gettext_noop("The changes of this session")},
       {:shortcuts, gettext_noop("Shortcuts"), "key", "?", "shortcut", %{key: "help"},
        gettext_noop("Every key the editor answers")}
     ] ++ stage ++ preview)
    |> Enum.with_index()
    |> Enum.map(fn {{name, label, icon, shortcut, event, value, description}, index} ->
      descriptor(key, :command, name, label, 80 + index,
        icon: icon,
        shortcut: shortcut,
        description: description,
        config: %{event: event, value: value}
      )
    end)
  end

  @doc """
  The library of `kind`: its `palette` tabs, each `{name, label, entries}`, with the entries a
  `builder:components` plugin added for the kind. A kind's entry is a map its `entries` function
  answers (`key` or `type`, `label`, and `icon`, `group` and anything its `new_node/3` reads); it
  becomes a `:palette_entry` descriptor whose `group` is the tab and whose `config` is the entry.
  A plugin's entry names its tab in `group`. A tab whose `shown` answers `false` is left out.

  How the library draws an entry comes from its map too: entries that name a `section` are drawn
  under its `section_label`, in the order they come; an entry with a `tile` colour (and its `ink`)
  is a tile, two in a row; an `svg` is the `d` of its icon's path, drawn in place of a builder
  icon; `line` is the hint shown over it; and `badge` is a word or two in a chip after its label,
  such as "Later" on one that cannot be added yet. `words` is a text of other names people know it
  by ("http, api, rest"), never shown: the Library's search and Quick add find an entry by them, as
  by its label, its `line` and its section. An entry with `pick: false` is made at once when
  pressed, never picked or dragged: its `new_node/3` answers the ops it makes
  (`MishkaCmsCore.Builder.Kind.Document`). Carried a little, it shows a note on the canvas: its
  `drag_tip` when it has one, else the builder's own.

  A tab may draw its own body instead of a list of entries, for one whose rows follow what is
  chosen, are searched where they are kept or come a page at a time: its entry carries a `render`,
  a `Phoenix.LiveComponent` or `{module, function}`, drawn under the tabs with the assigns a
  `rail` tab gets (`session`, `kind`, `current_user`, `overlay`, `editable?`), only while the tab
  is open (`drawn/2`). The Library has one search for all its tabs: such a tab gets its words as
  `query` and, for a box of its own (`MishkaCmsBuilderWeb.UIAdapters.Library.library_search/1`),
  the table to send them to as `search_target`, so what is typed in one tab narrows the others too.
  It changes the document as a rail tab does, with
  `MishkaCmsBuilder.DocumentSession.apply_ops/4`. A plugin's `:palette_entry` with a `render` does
  the same for the tab its `group` names.
  """
  @spec palette(module(), map()) :: [{String.t(), String.t(), [Descriptor.t()]}]
  def palette(kind, ctx) do
    key = Info.editor_key!(kind)
    tabs = Enum.filter(Info.palette(kind), &shown?(&1, ctx))

    own =
      for %{entries: {module, function}} = tab <- tabs,
          {entry, index} <- Enum.with_index(apply(module, function, [ctx]), 1) do
        name = to_string(entry[:key] || entry[:type])

        descriptor(key, :palette_entry, "#{tab.name}:#{name}", entry[:label] || name, index,
          icon: entry[:icon],
          group: to_string(tab.name),
          render: entry[:render],
          config: Map.put(entry, :own, true)
        )
      end

    entries =
      :components
      |> Events.collect(own)
      |> kept(key, ctx.actor)

    for tab <- tabs do
      name = to_string(tab.name)
      {name, tab.label, Enum.filter(entries, &(&1.group == name))}
    end
  end

  @doc """
  The entry that draws the body of the tab of `palette` the Library shows for `tab`
  (`MishkaCmsBuilder.LibraryEntry.shown_tab/2`), its first one with a `render`; `nil` for a tab
  whose entries are listed, and for a kind with no library.
  """
  @spec drawn([{String.t(), String.t(), [Descriptor.t()]}], String.t() | nil) ::
          Descriptor.t() | nil
  def drawn([], _tab), do: nil

  def drawn(palette, tab) do
    {_name, _label, entries} = LibraryEntry.shown_tab(palette, tab)
    Enum.find(entries, & &1.render)
  end

  @doc """
  What the Inspector's head says of the chosen part, from the optional `head/1` of the module that
  draws `tab` (its `render`, a LiveComponent or the module of `{module, function}`), called with
  `session` and `kind`: `%{line:, svg:, tile:, ink:}`, the line under the part's name (text, or a
  template with a link in it), the `d` of its icon's path and the colours of the icon's tile. `nil`
  for a module without one, or one that answers `nil`: the head then says the tab's own label and
  icon.
  """
  @spec head(Descriptor.t(), map()) :: map() | nil
  def head(%{render: {module, _function}}, assigns), do: head_of(module, assigns)
  def head(%{render: module}, assigns) when is_atom(module), do: head_of(module, assigns)
  def head(_tab, _assigns), do: nil

  defp head_of(nil, _assigns), do: nil

  defp head_of(module, assigns) do
    case Code.ensure_loaded?(module) and function_exported?(module, :head, 1) do
      true -> module.head(Map.take(assigns, [:session, :kind]))
      false -> nil
    end
  end

  defp shown?(%{shown: {module, function}}, ctx), do: apply(module, function, [ctx]) == true
  defp shown?(_tab, _ctx), do: true

  @doc """
  The views of `kind` that `actor` may see: the kind's `editor views` (`canvas`, `outline`,
  `code`, drawn by the builder, so their `render` is `nil`), then a `builder:views` plugin's, whose
  `render` draws it in place of the canvas. The `key` is the view's name in the address.
  """
  @spec views(module(), map() | nil) :: [Descriptor.t()]
  def views(kind, actor) do
    key = Info.editor_key!(kind)

    seed =
      kind
      |> Info.editor_views!()
      |> Enum.with_index(1)
      |> Enum.map(fn {view, index} ->
        descriptor(key, :view, view, view_name(view), index * 10, icon: view_icon(view))
      end)

    kept(Events.collect(:views, seed), key, actor)
  end

  @doc """
  The tabs of the History sheet of `kind` that `actor` may see: the builder's History (its
  `render` is `nil`), then what `builder:sheet:tabs` plugins add, such as a kind's named drafts
  and versions.
  """
  @spec sheet_tabs(module(), map() | nil) :: [Descriptor.t()]
  def sheet_tabs(kind, actor) do
    key = Info.editor_key!(kind)
    history = descriptor(key, :sheet_tab, :history, gettext_noop("History"), 10, icon: "history")

    kept(Events.collect(:sheet_tabs, [history]), key, actor)
  end

  @doc """
  Whose clock a moment of the kind's page is written in: `{:zone, at}`, moved into the time zone the
  kind's `load/1` names with `zone` (such as its site's), else `{:reader, at}`, which the
  `PbLocalTime` hook puts in the reader's own. A zone nobody knows is no zone.
  """
  @spec clock(DateTime.t() | nil, String.t() | nil) :: {:zone | :reader, DateTime.t() | nil}
  def clock(%DateTime{} = at, zone) when is_binary(zone) do
    case DateTime.shift_zone(at, zone) do
      {:ok, local} -> {:zone, local}
      {:error, _unknown} -> {:reader, at}
    end
  end

  def clock(at, _none), do: {:reader, at}

  @doc """
  The items of the menu a right press opens in `kind`, that `actor` may see; `on?/2` says
  where each one shows (on a `:node`, a `:container`, an `:edge` or the `:canvas`). The
  builder's own items have no `run`: the canvas answers them as a `ctx` event
  (`MishkaCmsBuilderWeb.Canvas.event/5`). A `builder:context:actions` plugin's item carries its
  `run`, which the host calls (`MishkaCmsCore.Builder.Descriptor`). An item with
  `config.shown` `{module, function}` shows only where that function, handed
  `%{action, type, id, document, ctx}` (the item's own key, the pressed part and the document as
  plain data), answers `true`, such as an item that would change a line into the kind it already
  is (`shown_for?/2`); one function serves several items by their `action`.

  | Where | The builder's own items, by `key` |
  |---|---|
  | a card or a node | `rename`, `duplicate`, `copy`, `cut`, `paste`, `code`, `remove` |
  | an edge | `insert`, `condition`, `reset_route`, `remove` |
  | the canvas | `paste`, `add_container`, `tidy`, `fit` |

  The menu shows its items by their `group`, one section each in the order a section's first
  item comes, a line between two sections: the builder's are `edit`, `clipboard`, `add`,
  `arrange`, `view` and `danger` (Remove, last and red), and a plugin's item with no group goes
  into `more`. A section the builder titles (Add, Arrange, View) shows its title over it, and a
  plugin's group shows as its own title. An item may also carry, in `config`, `meta` (a short
  muted word on its right), and `checked` or `disabled`, each `true` or a `{module, function}`
  asked as `config.shown` is (`flag?/3`). An item with `checked` is one of a set of choices, read
  as a radio item checked or not; `choice: false` makes it a plain item that only shows a check
  mark, and `choice: true` a choice that names no `checked`. A plugin's `run` may answer
  `{:window, module, params}` to open its window with `params` (such as the line's ends), and
  `{:inspect, {type, id}, field}` to choose that part and open the Inspector with the focus in
  the field whose DOM id is `field`. An item whose `config.choices` names a `{module, function}` asks it, as `config.shown` is, for
  what it may be done with on the part pressed (`choices/2`): with two or more the item opens a
  submenu of them, and the one picked is handed to `run` as `choice`; with one it runs with
  that one at once. With `config.choices_as: :dots` its choices are drawn instead as a row of
  colour dots in the menu itself, each in the edge tone its choice names, the one
  `config.picked` names checked (`picked/2`), a press on a dot running the item with it.
  """
  @spec context_actions(module(), map() | nil) :: [Descriptor.t()]
  def context_actions(kind, actor) do
    key = Info.editor_key!(kind)

    kept(Events.collect(:context_actions, context_seed(key)), key, actor)
  end

  @doc """
  Whether a context action shows on `on`: what its `config.on` names, or everywhere when it
  names nothing.
  """
  @spec on?(Descriptor.t() | map(), :node | :container | :edge | :canvas) :: boolean()
  def on?(%{config: %{on: on}}, where) when is_list(on), do: where in on
  def on?(_action, _where), do: true

  @doc """
  Whether a context action shows for the part pressed: its `config.shown` `{module, function}`
  called with `target` (`%{type, id, document, ctx}`) and the item's key as `action`, which must
  answer `true`; every action without one shows.
  """
  @spec shown_for?(Descriptor.t() | map(), map()) :: boolean()
  def shown_for?(%{key: key, config: %{shown: {module, function}}}, target),
    do: apply(module, function, [Map.put(target, :action, key)]) == true

  def shown_for?(_action, _target), do: true

  @doc """
  Whether a context action's `config` flag `field` (`:checked` or `:disabled`) holds for the part
  pressed: `true`, or a `{module, function}` that, handed `target` with the item's key as
  `action`, answers `true`.
  """
  @spec flag?(Descriptor.t() | map(), :checked | :disabled, map()) :: boolean()
  def flag?(%{key: key} = action, field, target) do
    case action |> Map.get(:config, %{}) |> Map.get(field) do
      true -> true
      {module, function} -> apply(module, function, [Map.put(target, :action, key)]) == true
      _other -> false
    end
  end

  @doc """
  The choices a context action offers on the part pressed: its `config.choices`
  `{module, function}`, handed `target` with the item's key as `action`, answers
  `[{id, name}]` or `[{id, name, tone}]` (an edge tone the choice is drawn in), given here as
  `%{id, label, tone}` in its order; an action without one has none.
  """
  @spec choices(Descriptor.t() | map(), map()) :: [
          %{id: String.t(), label: String.t(), tone: atom() | String.t() | nil}
        ]
  def choices(%{key: key, config: %{choices: {module, function}}}, target) do
    module
    |> apply(function, [Map.put(target, :action, key)])
    |> List.wrap()
    |> Enum.flat_map(fn
      {id, name} when is_binary(id) -> [%{id: id, label: to_string(name), tone: nil}]
      {id, name, tone} when is_binary(id) -> [%{id: id, label: to_string(name), tone: tone}]
      _other -> []
    end)
  end

  def choices(_action, _target), do: []

  @doc """
  What a context action shows as set on the part pressed: its `config.picked`
  `{module, function}`, asked as `config.choices` is; `nil` when it names none or answers no
  string. For a row of dots it is the id of the picked choice, or the line's own `"#rrggbb"`
  colour; for a text field (`config.input: :text`) the words the field opens with; for a colour
  field (`config.input: :colour`) the colour it opens with.
  """
  @spec picked(Descriptor.t() | map(), map()) :: String.t() | nil
  def picked(%{key: key, config: %{picked: {module, function}}}, target) do
    case apply(module, function, [Map.put(target, :action, key)]) do
      id when is_binary(id) -> id
      _none -> nil
    end
  end

  def picked(_action, _target), do: nil

  @doc """
  The four colours an edge is drawn in (`line`, `fill`, `border`, `ink`): its tone's from
  `tones` (`MishkaCmsCore.Builder.Kind.Info.edge_tones/1`), the plain ones for a tone the kind
  does not have, or, for a `"#rrggbb"` colour of its own (`MishkaCmsBuilder.Graph.Edge.hex?/1`),
  that colour for the line and the badge, with black or white words on it, whichever reads
  better (`ink_on/1`).
  """
  @spec edge_colours(map(), atom() | String.t() | nil) :: %{atom() => String.t()}
  def edge_colours(tones, tone) do
    case Edge.hex?(tone) do
      true -> %{line: tone, fill: tone, border: tone, ink: ink_on(tone)}
      false -> Map.get(tones, tone, tones.plain)
    end
  end

  @doc """
  `"#000000"` or `"#ffffff"`, whichever has the higher WCAG contrast on the `"#rrggbb"` colour
  `hex`.
  """
  @spec ink_on(String.t()) :: String.t()
  def ink_on("#" <> digits) do
    lightness =
      digits
      |> Base.decode16!(case: :mixed)
      |> :binary.bin_to_list()
      |> Enum.map(&linear(&1 / 255))
      |> Enum.zip_with([0.2126, 0.7152, 0.0722], &(&1 * &2))
      |> Enum.sum()

    case (lightness + 0.05) / 0.05 >= 1.05 / (lightness + 0.05) do
      true -> "#000000"
      false -> "#ffffff"
    end
  end

  defp linear(channel) when channel <= 0.04045, do: channel / 12.92
  defp linear(channel), do: :math.pow((channel + 0.055) / 1.055, 2.4)

  @cards [:node, :container]

  defp context_seed(key) do
    [
      {:rename, gettext_noop("Rename"), "pen", "edit", @cards},
      {:duplicate, gettext_noop("Duplicate"), "copy", "edit", @cards},
      {:copy, gettext_noop("Copy"), "copy", "clipboard", @cards},
      {:cut, gettext_noop("Cut"), "move", "clipboard", @cards},
      {:paste, gettext_noop("Paste"), "paperclip", "clipboard", @cards ++ [:canvas]},
      {:code, gettext_noop("Code"), "code", "edit", @cards},
      {:insert, gettext_noop("Add a step here"), "plus", "edit", [:edge]},
      {:condition, gettext_noop("Edit settings"), "edit", "edit", [:edge]},
      {:reset_route, gettext_noop("Reset the route"), "refresh", "edit", [:edge]},
      {:add_container, gettext_noop("Add a group"), "frames", "add", [:canvas]},
      {:tidy, gettext_noop("Tidy up"), "grid", "arrange", [:canvas]},
      {:fit, gettext_noop("Fit"), "layout", "view", [:canvas]},
      {:remove, gettext_noop("Remove"), "trash", "danger", @cards ++ [:edge]}
    ]
    |> Enum.with_index(1)
    |> Enum.map(fn {{name, label, icon, group, on}, index} ->
      descriptor(key, :context_action, name, label, index * 10,
        icon: icon,
        group: group,
        config: %{on: on}
      )
    end)
    |> Enum.concat(grouping_seed(key))
  end

  # Grouping and walking in and out of groups, between Fit and Remove.
  defp grouping_seed(key) do
    [
      {:group, gettext_noop("Group"), "frames", "arrange", %{on: @cards}},
      {:ungroup, gettext_noop("Ungroup"), "frame", "arrange", %{on: [:container]}},
      {:into, gettext_noop("Choose what is inside"), "chevron_down", "view", %{on: [:container]}},
      {:out, gettext_noop("Choose its group"), "chevron_up", "view",
       %{on: @cards, shown: {__MODULE__, :inside?}}}
    ]
    |> Enum.with_index(1)
    |> Enum.map(fn {{name, label, icon, group, config}, index} ->
      descriptor(key, :context_action, name, label, 120 + index,
        icon: icon,
        group: group,
        config: config
      )
    end)
  end

  @doc """
  Whether the part pressed sits inside a group: a node always does, a container when it has a
  parent. The `shown` of the menu's "Choose its group".
  """
  @spec inside?(map()) :: boolean()
  def inside?(%{type: :node}), do: true

  def inside?(%{type: :container, id: id, document: %{containers: containers}}),
    do: Enum.any?(containers, &(Map.get(&1, :id) == id and is_binary(Map.get(&1, :parent))))

  def inside?(_target), do: false

  @doc "The buttons over the canvas of `kind` that `actor` may see, the kind's own first."
  @spec toolbar(module(), map() | nil) :: [Descriptor.t()]
  def toolbar(kind, actor) do
    key = Info.editor_key!(kind)

    :canvas_toolbar
    |> Events.collect(actions(key, Info.toolbar(kind)))
    |> kept(key, actor)
  end

  @doc """
  The kind's own controls of the top bar: its `topbar` section, each a descriptor whose `config`
  carries `primary`, `priority` (1 to 3 or `nil`), `label` (text or `{module, function}`), `place` (`:bar`, `:status`, `:title`
  or `:more`), `tone` (the `{module, function}` that tints a `:status` chip, or `nil`) and `shown`
  (the `{module, function}` that answers whether this person sees it, or `nil`).
  """
  @spec topbar(module()) :: [Descriptor.t()]
  def topbar(kind), do: actions(Info.editor_key!(kind), Info.topbar(kind))

  defp actions(key, actions) do
    actions
    |> Enum.with_index(1)
    |> Enum.map(fn {action, index} ->
      descriptor(key, :toolbar_action, action.name, written(action.label), index * 10,
        icon: action.icon,
        run: action.run,
        config: %{
          primary: action.primary,
          priority: action.priority,
          label: action.label,
          place: action.place,
          tone: action.tone,
          shown: action.shown
        }
      )
    end)
  end

  defp written(label) when is_binary(label), do: label
  defp written(_label), do: nil

  defp kept(entries, key, actor) do
    entries
    |> Descriptor.for_editor(key)
    |> Descriptor.permitted(actor)
  end

  defp descriptor(editor, kind, key, label, priority, opts) do
    {:ok, built} =
      Descriptor.builder(%{
        key: to_string(key),
        kind: kind,
        label: label,
        priority: priority,
        icon: opts[:icon],
        shortcut: opts[:shortcut],
        description: opts[:description],
        group: opts[:group],
        render: opts[:render],
        run: opts[:run],
        config: opts[:config] || %{},
        editors: [editor]
      })

    built
  end

  defp view_name(:canvas), do: gettext_noop("Canvas")
  defp view_name(:outline), do: gettext_noop("Outline")
  defp view_name(:code), do: gettext_noop("Code")

  defp view_icon(:canvas), do: "layout"
  defp view_icon(:outline), do: "list"
  defp view_icon(:code), do: "code"

  defp view_label(:canvas), do: gettext_noop("Canvas view")
  defp view_label(:outline), do: gettext_noop("Outline view")
  defp view_label(:code), do: gettext_noop("Code view")
end
