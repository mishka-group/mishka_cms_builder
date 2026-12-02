# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindTree do
  @moduledoc """
  The Layers tab of an editor kind's left panel: the document as a tree, drawn from the rows the
  canvas answers (`MishkaCmsBuilderWeb.Canvas.tree/1`), shown when the kind's
  `MishkaCmsCore.Builder.Kind.Info.tree?/1` holds.

  A row is pressed to choose its part (`tree_select` `{type, id}`), double-pressed to rename it
  (`tree_rename` `{type, id, value}`), folded (`tree_toggle` `{id}`), dragged to move it
  (`tree_drop` `{type, id, parent, index}`) and right-pressed for the menu (`ctx`
  `{action, type, id}`); the box above the rows filters them (`tree_filter` `{value}`).
  `MishkaCmsBuilderWeb.Live.KindHost` answers each.
  """
  use Phoenix.Component

  attr(:id, :string, default: "pb-kind-tree")
  attr(:rows, :list, required: true, doc: "the canvas's `tree/1` rows, in the order drawn")
  attr(:selection, :any, default: nil, doc: "what is chosen, `{type, id}` or `nil`")
  attr(:filter, :string, default: "", doc: "the words the rows are filtered by")
  attr(:collapsed, :list, default: [], doc: "the ids of the folded rows")

  attr(:actions, :list,
    default: [],
    doc: "the right-press menu's items, `KindParts.context_actions/2`"
  )

  attr(:editable?, :boolean, default: true, doc: "`false` for a watcher: rows are chosen only")

  @doc "The tree. Drawn by the Layers tab once the editor builds it; empty until then."
  def tree(assigns) do
    ~H""
  end
end
