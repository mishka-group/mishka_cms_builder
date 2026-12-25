# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.AgentKindDocument do
  @moduledoc """
  The editor's tools for an agent on an editor kind's record (`MishkaCmsCore.Builder.Kind`, any
  kind a package adds on `builder:kinds`, such as a workflow): read it, try a change on a copy,
  change it, take one of its own changes back and list what its Audit finds. Four generic actions,
  declared on the core's `"agent:operations"` event (`MishkaCmsBuilder.Plugins.AgentOperations`).
  A page, a layout and an error page are `MishkaCmsBuilder.AgentDocument`'s.

  | Action | Operation |
  |---|---|
  | `:read_kind` | `builder:kind:read` |
  | `:apply_ops` | `builder:kind:apply` |
  | `:undo` | `builder:kind:undo` |
  | `:check` | `builder:kind:check` |

  ## The editor's own session

  An agent's change takes the path a person's takes: `MishkaCmsBuilder.DocumentSession.apply_ops/4`,
  so each op is built by the canvas's document module (`op/1`, a guarded struct, so a tampered op is
  refused with its field and the reason), passes `builder:node:before_<kind>`, the kind's own
  `check/3` (which finds the agent's name as `ctx.agent` and the person as `ctx.actor`) and the
  page's lock, and the run is one undo step whose History row names the agent. It is saved through
  the kind's `save/2` (`MishkaCmsBuilder.DocumentSession.save/2`, in
  `MishkaCmsBuilder.EditorSession.Keeper`'s turn) when the kind saves on each change; a `:staged`
  kind keeps it in the session until a person saves.

  Which session:

    1. a `:single` kind's record held by someone (`MishkaCmsBuilder.Hold`): the holder's session,
       so the holder sees the change land and everyone watching follows it; a change the holder's
       page may not make now (it looks at a version, runs a preview) is refused with its sentence.
       The agent never takes the hold;
    2. else the session the person who turned agents on has open on the record;
    3. else the session of the person the agent works as;
    4. else a new one, opened from the kind's `load/1` as that person.

  A session no page holds catches up with the record first when the record's draft stamp moved and
  the session has nothing unsaved.

  The ops an agent may send are the canvas's: `:read_kind` answers them (`ops`, each with the fields
  it needs, from the document module's `ops/0`). For a graph they are
  `MishkaCmsBuilder.Graph.Op`'s. A kind's author writes no agent code.

  ## Dry run

  `apply_ops` with `dry_run: true` runs the same ops, checked the same way, on a copy: nothing is
  stored, saved or announced. The answer holds the document as it would be, the parts the ops
  `touched` (added, changed and removed ids) and the kind's `problems/2` on the result, the same a
  real apply answers.

  ## The Elixir an agent may write

  None of its own. A kind holds its own code to its own rule in `check/3` (a script only its
  writers may change), with the agent's person as `ctx.actor`. A kind whose document holds HEEx
  names the data keys that hold it with the optional `heex_fields/0` callback of
  `MishkaCmsCore.Builder.Kind.Document` (`["template"]`, read with
  `MishkaCmsCore.Builder.Kind.Info.heex_fields/1`): every new value under such a key, anywhere in
  the document, is held to `MishkaCmsCore.Runtime.AgentHeex` inside the change, so a refused one
  leaves the session as it was. A value the document already held may be moved or copied.

  ## Who may

  A person has turned agents on for the record (`MishkaCmsBuilder.AgentAccess`, `{:kind, key}`),
  in the Assistant tab of the kind's editor; while it is off every call is refused with a sentence
  that says so (`MishkaCmsBuilder.Resources.Checks.AgentsOn`). The kind's editor permission
  (`MishkaCmsBuilder.Resources.Checks.OpensEditor`, `MishkaCmsCore.Builder.Kind.allowed?/2`), and
  the record read by the kind's `load/1` as the actor, exactly as the editor page reads it.

  The site's own assistant needs no switch: a call that carries what a person on the editor's page
  asked of it (`MishkaCmsBuilder.Assistant.context/1`) is let in by
  `MishkaCmsBuilder.Resources.Checks.AssistantAsked`, works in the session of the page that asked,
  as that person, and is no agent in Presence. Everything else above holds for it as well.

  The agent is kept in `MishkaCmsBuilder.Presence` on the record (`MishkaCmsBuilder.AgentPresence`),
  named with the person it works as.
  """
  use Ash.Resource,
    otp_app: :mishka_cms_builder,
    domain: MishkaCmsBuilder,
    authorizers: [Ash.Policy.Authorizer]

  alias MishkaCmsBuilder.Resources.Actions.AgentKindDocument, as: Run
  alias MishkaCmsBuilder.Resources.Checks.{AgentsOn, AssistantAsked, OpensEditor}

  actions do
    action :read_kind, :map do
      description "Reads the record of an editor kind (kind is its key, such as a workflow's) as its editor holds it: the document, the problems its Audit finds, and ops, the changes apply takes with the fields each needs."

      argument :kind, :string, allow_nil?: false, constraints: [max_length: 120]
      argument :id, :string, allow_nil?: false, constraints: [max_length: 120]

      run {Run, step: :read}
    end

    action :apply_ops, :map do
      description "Changes the record of an editor kind with a list of ops, as one undoable step named by label, in the editor session everyone with it open sees. For a graph the ops are add_container, add_node, move_node, place, nest, rename, set_data, remove_node, remove_container, add_edge, set_edge, move_edge, remove_edge and replace; read answers the fields each needs. An op the kind refuses refuses the whole list, with the field and the reason. Answers the step's step_id (for undo), whether it was saved, and the problems. With dry_run true nothing is written: it answers the document as it would be, the parts touched and the problems."

      argument :kind, :string, allow_nil?: false, constraints: [max_length: 120]
      argument :id, :string, allow_nil?: false, constraints: [max_length: 120]
      argument :label, :string, allow_nil?: false, constraints: [min_length: 1, max_length: 160]

      argument :ops, {:array, :map},
        allow_nil?: false,
        constraints: [min_length: 1, max_length: 500]

      argument :dry_run, :boolean, allow_nil?: false, default: false

      run {Run, step: :apply}
    end

    action :undo, :map do
      description "Takes back one of the caller's own changes to an editor kind's record, by the step_id apply answered, while it is still the newest change in the editor. Answers whether it was saved."

      argument :kind, :string, allow_nil?: false, constraints: [max_length: 120]
      argument :id, :string, allow_nil?: false, constraints: [max_length: 120]
      argument :step_id, :uuid, allow_nil?: false

      run {Run, step: :undo}
    end

    action :check, :map do
      description "Lists what the Audit of an editor kind finds wrong with its record as the editor holds it now: each problem's level, message and the part it is pinned to."

      argument :kind, :string, allow_nil?: false, constraints: [max_length: 120]
      argument :id, :string, allow_nil?: false, constraints: [max_length: 120]

      run {Run, step: :check}
    end
  end

  policies do
    policy action([:read_kind, :apply_ops, :undo, :check]) do
      error_message &OpensEditor.kind_refusal/2
      authorize_if {OpensEditor, kind: :kind}
    end

    policy action([:read_kind, :apply_ops, :undo, :check]) do
      error_message &AssistantAsked.refusal/2
      authorize_if {AssistantAsked, kind: :kind, id: :id}
      authorize_if {AgentsOn, kind: :kind, id: :id}
    end
  end
end
