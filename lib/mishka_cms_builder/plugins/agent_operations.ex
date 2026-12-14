# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Plugins.AgentOperations do
  @moduledoc """
  The `"agent:operations"` plugin that declares the editor's tools for an agent
  (`MishkaCmsBuilder.AgentDocument`), so whatever reads the core's operations, a tool caller such
  as an MCP hub, finds them beside the core's own.

  | Operation | Action | Checked |
  |---|---|---|
  | `builder:document:read` | `:read_document` | the answer (app) |
  | `builder:document:apply` | `:apply_ops` | the history row the change wrote, an agent's (db) |
  | `builder:document:undo` | `:undo` | the history row the revert wrote, an agent's (db) |
  | `builder:template:create` | `:create_template` | the template's row (db) |
  | `builder:kind:read` | `MishkaCmsBuilder.AgentKindDocument` `:read_kind` | the answer (app) |
  | `builder:kind:apply` | `:apply_ops` | the action committed (app) |
  | `builder:kind:undo` | `:undo` | the action committed (app) |
  | `builder:kind:check` | `:check` | the answer (app) |

  The same action serves a master and a site admin (`master_action` is unset): the site is the
  call's tenant, and the action reads the document as the editor page does. Receipts are read by
  whoever may open the editor: a page's, a layout's or a component's admins, or a code admin, and
  for a kind's tools whoever holds one of the installed kinds' `permissions` (read when the
  operations are asked for, so a kind installed later is counted). A kind keeps no durable
  history, so its apply and undo are verified by the action alone.
  """
  use MishkaCmsCore.Agent.Operation

  alias MishkaCmsBuilder.{AgentDocument, AgentKindDocument, HistoryEvent, Snippet}
  alias MishkaCmsCore.Agent.Operation
  alias MishkaCmsCore.Builder.Kind
  alias MishkaCmsCore.Builder.Kind.Info

  @editors [
    "admin:dashboard:runtime:page",
    "admin:dashboard:runtime:layout",
    "admin:dashboard:runtime:component",
    "admin:dashboard:code",
    "admin:api:runtime:page",
    "admin:api:runtime:layout",
    "admin:api:runtime:component",
    "admin:api:code"
  ]

  @changed [
    :dispatched,
    :action_committed,
    {:db_read_back, :history_row,
     resource: HistoryEvent, by: &__MODULE__.history_row/1, expect: [author_type: :agent]}
  ]

  @operations [
    Operation.new!(%{
      name: "builder:document:read",
      resource: AgentDocument,
      action: :read_document,
      visibility: @editors,
      description: "A page, layout or component read as HEEx with node ids.",
      stages: [:dispatched, :action_committed],
      required: [:action_committed]
    }),
    Operation.new!(%{
      name: "builder:document:apply",
      resource: AgentDocument,
      action: :apply_ops,
      visibility: @editors,
      description:
        "Editor ops applied to a draft of a page, layout or error page, as one step; for a component, to the editor a person has open on it, unsaved until they publish.",
      stages: @changed,
      required: [:action_committed, :history_row]
    }),
    Operation.new!(%{
      name: "builder:document:undo",
      resource: AgentDocument,
      action: :undo,
      visibility: @editors,
      description:
        "A draft taken back to how it was before one of the caller's changes; for a component, the step taken back in its open editor.",
      stages: @changed,
      required: [:action_committed, :history_row]
    }),
    Operation.new!(%{
      name: "builder:template:create",
      resource: AgentDocument,
      action: :create_template,
      visibility: @editors,
      description: "A template saved for an editor to place again.",
      stages: [
        :dispatched,
        :action_committed,
        {:db_read_back, :template_row,
         resource: Snippet, by: &__MODULE__.template_row/1, expect: [name: :present]}
      ],
      required: [:action_committed, :template_row]
    })
  ]

  @kind_operations [
    {"builder:kind:read", :read_kind,
     "The record of an editor kind read as its editor holds it, with the ops it takes."},
    {"builder:kind:apply", :apply_ops,
     "Ops applied to an editor kind's record through its editor session, as one step."},
    {"builder:kind:undo", :undo, "One of the caller's own steps on an editor kind taken back."},
    {"builder:kind:check", :check, "What an editor kind's Audit finds wrong with its record."}
  ]

  @impl MishkaCmsCore.Agent.Operation
  def operations, do: @operations ++ kind_operations()

  defp kind_operations do
    visibility = Kind.all() |> Enum.flat_map(&Info.editor_permissions!/1) |> Enum.uniq()

    for {name, action, description} <- @kind_operations do
      Operation.new!(%{
        name: name,
        resource: AgentKindDocument,
        action: action,
        visibility: visibility,
        description: description,
        stages: [:dispatched, :action_committed],
        required: [:action_committed]
      })
    end
  end

  @doc false
  def history_row(%{result: {:ok, %{history_id: id}}}) when is_binary(id), do: [id: id]
  def history_row(_ctx), do: []

  @doc false
  def template_row(%{result: {:ok, %{id: id}}}) when is_binary(id), do: [id: id]
  def template_row(_ctx), do: []
end
