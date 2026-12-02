# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindSheet do
  @moduledoc """
  The History sheet of an editor kind: its History tab (the session's undo steps, newest first,
  each with "Go back to here") and the tabs `builder:sheet:tabs` plugins add, such as a kind's
  named drafts and versions (`MishkaCmsBuilderWeb.Live.KindParts.sheet_tabs/2`).

  `open_sheet` `{tab}` opens it on a tab, `close_sheet` closes it and `history_go` `{index}`
  moves the document to a step of the History tab; `MishkaCmsBuilderWeb.Live.KindHost` answers
  each. A plugin's tab is its descriptor's `render`, handed `ctx`, `document`, `kind` and
  `editable?`.
  """
  use Phoenix.Component

  attr(:id, :string, default: "pb-kind-sheet")
  attr(:tab, :string, default: nil, doc: "the open tab's key, `nil` while the sheet is closed")
  attr(:tabs, :list, required: true, doc: "`KindParts.sheet_tabs/2`, History first")

  attr(:entries, :list,
    default: [],
    doc: "the History tab's rows: `%{index, label, at, actor, current?}`, newest first"
  )

  attr(:ctx, :map, required: true, doc: "the kind's ctx (`MishkaCmsCore.Builder.Kind.Document`)")
  attr(:document, :map, default: %{}, doc: "the document as plain maps")
  attr(:kind, :atom, required: true)
  attr(:editable?, :boolean, default: true, doc: "`false` for a watcher: nothing can be changed")

  @doc "The sheet. Drawn once the editor builds it; empty until then."
  def sheet(assigns) do
    ~H""
  end
end
