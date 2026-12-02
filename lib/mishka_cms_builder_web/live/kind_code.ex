# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindCode do
  @moduledoc """
  An editor kind's code: the Code view (`editor/1`), the whole document as text in the kind's
  `editor code language`, and the drawer under the canvas (`drawer/1`), one chosen part's
  text.

  With `editor code write: true` the holder edits the text and applies it: `code_apply`
  `{text}` (read back with the document's `from_code/3`), `code_discard`, and in the drawer
  `part_code_apply` `{type, id, text}` (`from_part_code/4`); `toggle_code` opens and closes
  the drawer. What could not be applied is a list of findings (`%{message, line, target}`,
  `MishkaCmsCore.Builder.Kind.Document`). `MishkaCmsBuilderWeb.Live.KindHost` answers each.
  A watcher reads only.
  """
  use Phoenix.Component

  attr(:id, :string, default: "pb-kind-code")
  attr(:text, :string, required: true, doc: "the document's text, the kind's `code/2`")
  attr(:language, :string, default: "text", doc: "the kind's `editor code language`")
  attr(:writable?, :boolean, default: false, doc: "the kind writes code and this page holds it")

  attr(:findings, :list,
    default: [],
    doc: "what stopped the last apply, `%{message, line, target}`"
  )

  attr(:said, :string, default: nil, doc: "the sentence after the last apply")

  @doc "The Code view. Drawn once the editor builds it; empty until then."
  def editor(assigns) do
    ~H""
  end

  attr(:id, :string, default: "pb-kind-code-drawer")
  attr(:open?, :boolean, default: false)
  attr(:target, :any, default: nil, doc: "the chosen part, `{type, id}`, or `nil`")
  attr(:text, :string, default: nil, doc: "its code, the kind's `part_code/3`; `nil` for none")
  attr(:language, :string, default: "text")
  attr(:writable?, :boolean, default: false)
  attr(:findings, :list, default: [])

  @doc "The code drawer under the canvas. Drawn once the editor builds it; empty until then."
  def drawer(assigns) do
    ~H""
  end
end
