# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Document do
  @moduledoc """
  What the undo machinery needs to know about a document, and nothing more.

  `MishkaCmsBuilder.States.EditorHistoryState` and `MishkaCmsBuilder.EditorSession.Journal.Stack`
  store, trim and walk patches without knowing what they patch. A document module tells them how to
  make a patch, apply one, weigh one, and name or find a node. `MishkaCmsBuilder.Document.Tree` is
  the page editor's.
  """

  @doc "The patch that turns `now` back into `before`."
  @callback patch(before :: term(), now :: term()) :: term()

  @doc "Applies a patch, giving back the document it was built from."
  @callback apply_patch(doc :: term(), patch :: term()) :: term()

  @doc "Roughly what a patch costs to keep, in bytes."
  @callback bytes(patch :: term()) :: non_neg_integer()

  @doc "The name a person would use for node `id`, or `nil`."
  @callback label(doc :: term(), id :: String.t() | nil) :: String.t() | nil

  @doc "Whether node `id` exists in `doc`."
  @callback has?(doc :: term(), id :: String.t() | nil) :: boolean()
end
