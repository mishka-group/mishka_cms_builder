# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.AgentDocument do
  @moduledoc """
  The editor's tools for an agent: read a page, a layout, an error page or a component as HEEx with
  node ids, try a change on a copy, change a draft of it, go back to one of the agent's own changes, and save a template. Four generic
  actions, declared on the core's `"agent:operations"` event (`MishkaCmsBuilder.Plugins.AgentOperations`),
  so a tool caller such as an MCP hub finds them with no dependency of the builder on it. The record
  of an editor kind (a workflow, any kind on `builder:kinds`) is `MishkaCmsBuilder.AgentKindDocument`'s.

  | Action | Operation |
  |---|---|
  | `:read_document` | `builder:document:read` |
  | `:apply_ops` | `builder:document:apply` |
  | `:undo` | `builder:document:undo` |
  | `:create_template` | `builder:template:create` |

  ## The editor's own path

  An edit takes the path a person's takes. Each op is built with
  `MishkaCmsCore.Runtime.Authoring.Op.build/1`, so a tampered one is refused before it reaches the
  document, and the list is applied as one change through `MishkaCmsBuilder.EditorSession.apply_ops/4`
  (containment, the `builder:node:*` plugins, one undo step), written into the draft by
  `MishkaCmsBuilder.EditorSession.Keeper` and recorded by `MishkaCmsBuilder.History` as an `:agent`
  row: the person the agent signed in as is its author, and the agent's name is its `backend`.

  The edit goes into the editing session open on that draft, whoever opened it, so an editor open
  on it sees the change arrive on the session's topic. With none open the agent gets a session of
  its own, kept like any other (`MishkaCmsBuilder.States.EditorSessionState`), so the node ids
  `:read_document` answered are the ones `:apply_ops` finds. A session that went is opened again
  from the draft, with new ids: the agent reads again.

  An `insert` and a `move` say their place as the agent read the document: beside a node (`after` or
  `before`), or by an index that leaves out the blank text between two elements
  (`MishkaCmsBuilder.EditorSession.ReadPlace`). A `set_text` names a text node, or the element that
  holds exactly one text (`MishkaCmsBuilder.EditorSession.ReadText`). An op that changes nothing is
  refused by its place in the list, and so is a list that leaves the document as it was: an answer
  that is not a refusal always means a change.

  ## Drafts only

  Without `draft_id` the agent works on the live document's copy: its first change makes a draft,
  named after the agent, and the answer carries its `draft_id` and the draft's `preview_url` for the
  next call. Nothing here writes the published document or publishes a draft; publishing stays a
  person's, or a tool that asks one first.

  ## A component

  A component keeps no draft: its editor's only save is Publish, which visitors see at once. So an
  agent's change to one, its dry run and its undo go only into an editor a person has open on it:
  the session of the person who turned agents on, else the one of the person the agent works as,
  with a person in it (`MishkaCmsBuilder.Presence`). Everyone in that editor sees the change land,
  it is one undo step there, and it is never written to the component. The answer says
  `saved: false` with a `note` that nothing changed on the site until a person presses Publish, and
  carries no `draft_id` or `preview_url`. With nobody in such an editor the call is refused with a
  sentence that asks for a person to open it. The change lives in that session until a person
  publishes it; the session's end takes it with it.

  An error page holds one template per status: `status` names the entry (404, 500, `default`,
  `offline`), the one the editor opens when it is left out.

  ## Dry run

  `apply_ops` with `dry_run: true` runs the same ops, checked the same way, on a copy of the tree:
  nothing is stored, no history row is written and nobody is told. The answer holds the HEEx the
  draft would then hold (the same HEEx a real apply stores), the nodes the ops `touched` (added,
  changed and removed ids) and the page audit's `findings` on the result
  (`MishkaCmsBuilderWeb.Live.Panels.audit_findings/3`).

  ## The Elixir an agent may write

  None of its own. Every apply, its dry run, and every template it saves is held to
  `MishkaCmsCore.Runtime.AgentHeex`: an expression the change brings may read assigns, branch and
  loop, and call the helpers the runtime imports into every template, and anything else, such as
  `System.cmd/2` or `apply/3`, refuses the whole change with a sentence that names it. An
  expression the document already held may be moved or copied. The check runs inside the change
  (`MishkaCmsBuilder.EditorSession.apply_ops/4`'s `check:`), so a refused one leaves the session
  as it was.

  ## The site's assistant

  A call of the site's assistant at work on what the actor asked of it
  (`MishkaCmsBuilder.Assistant.run/4`) reads and applies with the agents' switch off
  (`MishkaCmsBuilder.Resources.Checks.AssistantAsked`): only on the document that person's page has
  open, in that page's own session, and only until the ask is over. The page keeps the draft, so
  the answer holds the history row's id, the nodes `touched` and what the page's Audit says of the
  result, and no `preview_url`. A `draft_id` is refused, and so is a `status` other than the open one.

  ## Who may

  A person has turned agents on for the document (`MishkaCmsBuilder.AgentAccess`, the switch in
  the editor's Assistant tab); while it is off, read, apply and undo are refused with a sentence
  that says so (`MishkaCmsBuilder.Resources.Checks.AgentsOn`). It is off for every document until a
  person turns it on, and it is read again on every call.

  The editor page's permission for the section (`MishkaCmsCore.Runtime.Authoring.Section.allowed?/2`),
  and the document read as the actor the editor reads it as: a site user finds only its own site's
  (and the shared ones a section has), a master any site's. A call made for a site (a tenant) finds
  only that site's documents and the shared ones, for a master too. Anything else is not found.

  ## The agent's name

  Read from the call's context, `context.shared.hub.client_name`, which the hub sets for the client
  that signed in; "Agent" when there is none.
  """
  use Ash.Resource,
    otp_app: :mishka_cms_builder,
    domain: MishkaCmsBuilder,
    authorizers: [Ash.Policy.Authorizer]

  alias MishkaCmsBuilder.Resources.Actions.AgentDocument, as: Run
  alias MishkaCmsBuilder.Resources.Checks.{AgentsOn, AssistantAsked, OpensEditor}
  alias MishkaCmsCore.Runtime.Authoring.Section

  @sources [:page, :layout, :error_page, :component]

  actions do
    action :read_document, :map do
      description "Reads a page, layout, error page or component as HEEx. Each element carries data-node-id, the id an op names it by, and `texts` lists the text nodes with their ids (set_text names a text node, or an element that holds exactly one). Pass draft_id to read a draft, node_id to read one element and what it holds, status to read one entry of an error page."

      argument :source, :atom, allow_nil?: false, constraints: [one_of: @sources]
      argument :id, :uuid, allow_nil?: false
      argument :draft_id, :uuid
      argument :node_id, :string, constraints: [max_length: 40]
      argument :status, MishkaCmsCore.Runtime.ErrorStatus

      run {Run, step: :read}
    end

    action :apply_ops, :map do
      description "Changes a draft of a page, layout or error page, or a component's open editor, with a list of editor ops (insert, move, delete, duplicate, set_attr, delete_attr, set_text, set_style, reset_styles, wrap, wrap_many, unwrap), as one undoable step named by label. Node ids come from the last read. An insert and a move say their place with after or before, the node id of an element or of words they go beside, or with parent_id and index, which counts the elements, words, expressions and comments in that parent from 0 and not the blank text between them. A set_text names a text node of the last read's texts, or the element that holds exactly one. An op that changes nothing refuses the whole list. Without draft_id the change goes into the draft of the person who turned agents on, or makes a new one. Answers the history row's id, the draft's id and its preview_url; never changes what visitors see. A component keeps no draft: the change goes into the editor a person has open on it, the answer says saved false, and it is not done until that person presses Publish; with nobody in its editor the call is refused. With dry_run true nothing is written: it answers the HEEx the draft would hold, the nodes touched and the audit's findings. Expressions may read assigns, use :if and :for, and call t, site_path and component; any other call (System, File, apply, send) refuses the change."

      argument :source, :atom, allow_nil?: false, constraints: [one_of: @sources]
      argument :id, :uuid, allow_nil?: false
      argument :draft_id, :uuid
      argument :status, MishkaCmsCore.Runtime.ErrorStatus
      argument :label, :string, allow_nil?: false, constraints: [min_length: 1, max_length: 160]

      argument :ops, {:array, :map},
        allow_nil?: false,
        constraints: [max_length: 500]

      argument :dry_run, :boolean, allow_nil?: false, default: false

      run {Run, step: :apply}
    end

    action :undo, :map do
      description "Takes the draft back to how it was before one of the caller's own changes, by the history row's id that apply answered. Answers the new history row's id and the draft's id; for a component, the step taken back in its open editor, still unsaved until a person presses Publish."

      argument :source, :atom, allow_nil?: false, constraints: [one_of: @sources]
      argument :id, :uuid, allow_nil?: false
      argument :status, MishkaCmsCore.Runtime.ErrorStatus
      argument :history_id, :uuid, allow_nil?: false

      run {Run, step: :undo}
    end

    action :create_template, :map do
      description "Saves a template, a named piece of HEEx the editor offers to place again, for the editor of section. scope :shared offers it on every document of the site, :page beside document_id only (required then). The name is plain text of 2 to 120 characters, one per document per editor; the HEEx is at most 100000 characters, must hold at least one element or text, compile as HEEx and nest only what the editor allows (no block inside a <p>), and its expressions may read assigns, use :if and :for, and call t, site_path and component, nothing else; a refusal names the template's source and says what to fix."

      argument :name, :string, allow_nil?: false, constraints: [min_length: 2, max_length: 120]
      argument :heex, :string, allow_nil?: false
      argument :section, :atom, allow_nil?: false, constraints: [one_of: Section.atoms()]
      argument :scope, :atom, default: :shared, constraints: [one_of: [:page, :shared]]
      argument :document_id, :uuid

      run {Run, step: :template}
    end
  end

  policies do
    policy action([:read_document, :apply_ops, :undo]) do
      authorize_if {OpensEditor, argument: :source}
    end

    policy action([:read_document, :apply_ops]) do
      error_message &AssistantAsked.refusal/2
      authorize_if {AssistantAsked, section: :source, id: :id}
      authorize_if {AgentsOn, section: :source, id: :id}
    end

    policy action(:undo) do
      error_message &AgentsOn.refusal/2
      authorize_if {AgentsOn, section: :source, id: :id}
    end

    policy action(:create_template) do
      authorize_if {OpensEditor, argument: :section}
    end
  end
end
