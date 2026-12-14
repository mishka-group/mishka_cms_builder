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

  ## Edited through a document session

  A document an editor kind edits (`MishkaCmsCore.Builder.Kind`) goes through
  `MishkaCmsBuilder.DocumentSession`, which knows nothing of its shape either. The document module
  answers the optional callbacks below for it: `cast/1` turns what a kind's `load/1` gives into
  the document, `dump/1` turns it back into the plain data the kind saves, `op/1` builds one
  change from raw event params, `apply_op/2` makes it, `entry/1`
  names it for the undo history and `selection/2` says what kind of item an id names. An op is a
  map or struct with a `:kind` (an atom, the `builder:node:before_<kind>` it passes) and an `:id`
  (the item it changes, or `nil`). `MishkaCmsBuilder.Document.Graph` is the graph canvas's.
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

  @doc "The document `plain` describes: what a kind's `load/1` gave, or the document itself."
  @callback cast(plain :: term()) :: {:ok, term()} | {:error, term()}

  @doc "The plain data a kind's `save/2` is handed: the document as `cast/1` would take it back."
  @callback dump(doc :: term()) :: term()

  @doc "One change built from raw event params, or why the params are not one."
  @callback op(params :: map()) :: {:ok, op()} | {:error, term()}

  @doc """
  Makes the change. The third element, when there is one, is the id of the item the change put
  in front of the admin, which the session selects.
  """
  @callback apply_op(op(), doc :: term()) ::
              {:ok, term()} | {:ok, term(), String.t() | nil} | {:error, term()}

  @doc """
  How the undo history names the change: its label, in the words of the kind the session edits
  (`nil` for none), and the field it wrote, if one.
  """
  @callback entry(op(), kind :: module() | nil) :: %{label: String.t(), field: String.t() | nil}

  @doc "What kind of item `id` names in `doc` (`{:node, id}`…), or `nil` when it names nothing."
  @callback selection(doc :: term(), id :: String.t()) :: {atom(), String.t()} | nil

  @doc """
  The changes `op/1` builds, each with the fields it needs, for whoever drives a session with no
  page of its own: `MishkaCmsBuilder.AgentKindDocument` answers them to an agent, so a kind's
  author names no op of its own.
  """
  @callback ops() :: [%{kind: atom(), needs: [atom()]}]

  @typedoc "One change to a document: a `:kind` and the `:id` of the item it changes."
  @type op :: %{
          required(:kind) => atom(),
          required(:id) => String.t() | nil,
          optional(atom()) => term()
        }

  @optional_callbacks cast: 1, dump: 1, op: 1, apply_op: 2, entry: 2, selection: 2, ops: 0
end
