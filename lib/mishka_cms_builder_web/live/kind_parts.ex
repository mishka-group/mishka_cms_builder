# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindParts do
  @moduledoc """
  The parts of an editor kind's page that plugins add to: its right rail, its ⌘K commands, the
  toolbar over its canvas, its top bar buttons and its checks.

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
  | right rail | `builder:rails` | the kind's `rail` tabs, then Checks |
  | ⌘K | `builder:commands` | Undo, Redo, one per view |
  | canvas toolbar | `builder:canvas:toolbar` | the kind's `toolbar` actions |
  | checks | `builder:audit:checks` | the document's `problems/2` |
  | library | `builder:components` | the entries of the kind's `palette` tabs |

  The top bar's buttons are the kind's `topbar` section alone: no registry collects them.
  """
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsCore.Builder.Descriptor
  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Builder.Kind.Info

  @doc "The rail tabs of `kind` that `actor` may see, the kind's own first."
  @spec rails(module(), map() | nil) :: [Descriptor.t()]
  def rails(kind, actor) do
    key = Info.editor_key!(kind)

    own =
      kind
      |> Info.rail()
      |> Enum.reject(&(&1.render == :assistant))
      |> Enum.with_index(1)
      |> Enum.map(fn {tab, index} ->
        descriptor(key, :rail_tab, tab.name, tab.label, index * 10,
          render: tab.render,
          config: %{selection: tab.selection}
        )
      end)

    checks = descriptor(key, :rail_tab, :checks, gettext_noop("Checks"), 90, icon: "shield")

    :rails
    |> Events.collect(own ++ [checks])
    |> kept(key, actor)
  end

  @doc "The ⌘K commands of `kind` that `actor` may see."
  @spec commands(module(), map() | nil) :: [Descriptor.t()]
  def commands(kind, actor) do
    key = Info.editor_key!(kind)

    views =
      kind
      |> Info.editor_views!()
      |> Enum.with_index()
      |> Enum.map(fn {view, index} ->
        descriptor(key, :command, "view_#{view}", view_label(view), 50 + index,
          icon: "layers",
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
      ] ++ views

    :commands
    |> Events.collect(seed)
    |> kept(key, actor)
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
  icon; and `line` is the hint shown over it. An entry with `pick: false` is made at once when
  pressed, never picked or dragged: its `new_node/3` answers the ops it makes
  (`MishkaCmsCore.Builder.Kind.Document`).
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
          config: entry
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

  defp shown?(%{shown: {module, function}}, ctx), do: apply(module, function, [ctx]) == true
  defp shown?(_tab, _ctx), do: true

  @doc "The buttons over the canvas of `kind` that `actor` may see, the kind's own first."
  @spec toolbar(module(), map() | nil) :: [Descriptor.t()]
  def toolbar(kind, actor) do
    key = Info.editor_key!(kind)

    :canvas_toolbar
    |> Events.collect(actions(key, Info.toolbar(kind)))
    |> kept(key, actor)
  end

  @doc "The buttons on the right of the top bar: the kind's `topbar` section."
  @spec topbar(module()) :: [Descriptor.t()]
  def topbar(kind), do: actions(Info.editor_key!(kind), Info.topbar(kind))

  @doc """
  What is wrong with the document: its `problems/2`, then what `builder:audit:checks` plugins add
  for the kind. Each is a map with `message`, `level` (`:error` or `:warning`) and the `node` or
  `edge` it is about.
  """
  @spec findings(module(), [map()]) :: [map()]
  def findings(kind, problems) do
    key = Info.editor_key!(kind)

    seed =
      problems
      |> Enum.with_index()
      |> Enum.map(fn {problem, index} ->
        Map.merge(problem, %{key: "problem-#{index}", priority: index, editors: [key]})
      end)

    :audit_checks
    |> Events.collect(seed)
    |> Descriptor.for_editor(key)
  end

  defp actions(key, actions) do
    actions
    |> Enum.with_index(1)
    |> Enum.map(fn {action, index} ->
      descriptor(key, :toolbar_action, action.name, written(action.label), index * 10,
        icon: action.icon,
        run: action.run,
        config: %{primary: action.primary, label: action.label}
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

  defp view_label(:canvas), do: gettext_noop("Canvas view")
  defp view_label(:outline), do: gettext_noop("Outline view")
  defp view_label(:code), do: gettext_noop("Code view")
end
