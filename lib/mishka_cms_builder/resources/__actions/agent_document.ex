# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Resources.Actions.AgentDocument do
  @moduledoc """
  The body of `MishkaCmsBuilder.AgentDocument`'s four generic actions, one `:step` each: `:read`,
  `:apply` (with its dry run), `:undo` and `:template`.

  The outer action is authorized by the resource's policy (the editor page's permission); every
  read and write here runs as the actor, so the document's own policies, the drafts' and the
  history's decide the rest exactly as they do for the editor page.

  A session is found or opened for the document (`session/5`): the one open on the draft, whoever
  opened it; with no draft named, the one the person who turned agents on has open on it
  (`MishkaCmsBuilder.AgentAccess`), so everyone in it watches the change land; else the actor's
  own on the live document's copy; else a new one from the draft or the record. Its node ids are
  the ones `:read` answers and `:apply` takes.

  The site's assistant at work on what the actor asked of it (`MishkaCmsBuilder.Assistant`) works in
  the session of the page that asked, and that page keeps the draft and writes the history.

  Every other call that reaches the document keeps the agent in `MishkaCmsBuilder.Presence` on it
  (`MishkaCmsBuilder.AgentPresence`), named with the person it works as.
  """
  use Ash.Resource.Actions.Implementation
  use Gettext, backend: MishkaCmsCore.Gettext

  alias Ash.Error.Action.InvalidArgument
  alias Ash.Error.Query.NotFound
  alias MishkaCmsBuilder.{AgentAccess, AgentPresence, Assistant, EditorSession, History}
  alias MishkaCmsBuilder.{HistoryEvent, Presence, Snippet}
  alias MishkaCmsBuilder.EditorSession.{Keeper, ReadText}
  alias MishkaCmsBuilder.States.EditorSessionState
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsCore.Localized
  alias MishkaCmsCore.Runtime.Authoring.{Drafts, Section, Tree}
  alias MishkaCmsCore.Runtime.Authoring.Tree.{Node, Serializer}
  alias MishkaCmsCoreWeb.Live.Admin.Dashboard.Runtime.PreviewHelpers

  require Ash.Query

  @marked [:tag, :component, :slot]
  @check &MishkaCmsCore.Runtime.AgentHeex.check/2
  @most_texts 20
  @isolates ~r/[\x{2066}-\x{2069}]/u

  @impl true
  def run(input, opts, context) do
    call = %{
      actor: context.actor,
      tenant: context.tenant,
      agent: agent(input.context),
      via: via(input.context),
      client: client(input.context),
      shared: shared(input.context),
      ask: Assistant.asked_in(input.context)
    }

    arguments = named(input.arguments)

    answer = with {:ok, call} <- standing(call, arguments), do: step(opts[:step], arguments, call)
    unmarked(answer)
  end

  # THE SITE'S ASSISTANT, by the ask the call carries: its session is the one of the page that asked.
  # The policy let the call in; an ask that ended since is refused.
  defp standing(%{ask: ask, actor: actor} = call, %{source: source, id: id})
       when is_binary(ask) do
    with {:ok, asked, session} <- Assistant.standing_on(ask, source, id, actor),
         do: {:ok, Map.merge(call, %{agent: asked.name, asked: session})}
  end

  defp standing(call, _arguments), do: {:ok, call}

  @doc """
  The answer with the bidi isolates taken out of every message its error carries. A refusal is
  worded for a person (a containment rule, a placement, a validation of the core's), with isolates
  around its values; an agent reads the answer as plain text. An answer that is not an error is
  left as it is. `MishkaCmsBuilder.Resources.Actions.AgentKindDocument` answers through it too.
  """
  @spec unmarked(term()) :: term()
  def unmarked({:error, error}), do: {:error, unmarked_error(error)}
  def unmarked(answer), do: answer

  @doc "`message`, or every message of an error, with its bidi isolates taken out."
  @spec unmarked_error(term()) :: term()
  def unmarked_error(message) when is_binary(message), do: String.replace(message, @isolates, "")

  def unmarked_error(%{errors: errors} = error) when is_list(errors),
    do: %{error | errors: Enum.map(errors, &unmarked_error/1)}

  def unmarked_error(%{message: message} = error) when is_binary(message),
    do: %{error | message: unmarked_error(message)}

  def unmarked_error(error), do: error

  defp named(%{source: source} = arguments) when is_atom(source),
    do: %{arguments | source: Section.normalize(source)}

  defp named(arguments), do: arguments

  @doc """
  The agent's name, from a call's context: `shared.hub.client_name`, which the hub sets for the
  client that signed in; "Agent" when there is none.
  """
  @spec agent(map()) :: String.t()
  def agent(%{shared: %{hub: %{client_name: name}}}) when is_binary(name) and name != "",
    do: name

  def agent(_context), do: gettext("Agent")

  @doc """
  The MCP the call came through, from a call's context: `shared.hub.group`, the key of the hub's
  group the client signed in to (`"content"`, a made MCP's own key), which the hub passes beside
  `client_name`. `nil` when there is none, such as a call made in code.
  """
  @spec via(map()) :: String.t() | nil
  def via(%{shared: %{hub: %{group: group}}}) when is_binary(group) and group != "", do: group
  def via(_context), do: nil

  @doc """
  What the hub says of the client beside its name, from a call's context: `app`
  (`shared.hub.client_app`, the app the agent said it is, "Claude Code") and `client_id`
  (`shared.hub.client_id`, its key or sign-in), each nil when the hub gives none.
  """
  @spec client(map()) :: %{app: String.t() | nil, client_id: String.t() | nil}
  def client(%{shared: %{hub: %{} = hub}}),
    do: %{app: text(hub[:client_app]), client_id: text(hub[:client_id])}

  def client(_context), do: %{app: nil, client_id: nil}

  defp text("" <> text) when text != "", do: text
  defp text(_none), do: nil

  # WHAT IT WRITES IS AN AGENT'S, whether the caller set the hub's context or not: a snippet saved
  # here is held to `AgentHeex` as one saved through `builder:snippet:create` is.
  defp shared(%{shared: %{hub: %{} = hub}}), do: %{hub: hub}
  defp shared(_context), do: %{hub: %{}}

  defp step(:read, %{source: source, id: id} = args, call) do
    with {:ok, record} <- document(source, id, call),
         {:ok, draft} <- draft(source, record, args[:draft_id], call),
         {:ok, session} <-
           session(source, record, draft, status(source, record, args, call), call),
         {:ok, tree} <- part(session.tree, args[:node_id]) do
      {:ok,
       %{
         source: source,
         id: record.id,
         draft_id: session.draft_id,
         status: session.status,
         heex: tree |> marked() |> Serializer.serialize(),
         texts: texts(tree)
       }}
    end
  end

  defp step(:apply, %{source: "component", id: id, ops: ops, dry_run: true}, call) do
    with {:ok, record} <- document("component", id, call),
         {:ok, session} <- watched("component", record, call),
         {:ok, tried} <- tried(session.token, ops),
         {:ok, heex} <- stored_heex(tried) do
      {:ok,
       %{
         dry_run: true,
         saved: false,
         heex: heex,
         touched: touched(session.tree.nodes, tried.tree.nodes),
         findings: findings(tried, record)
       }}
    end
  end

  defp step(:apply, %{source: source, id: id, ops: ops, dry_run: true} = args, call) do
    with {:ok, record} <- document(source, id, call),
         {:ok, draft} <- draft(source, record, args[:draft_id], call),
         {:ok, session} <-
           session(source, record, draft, status(source, record, args, call), call),
         {:ok, tried} <- tried(session.token, ops),
         {:ok, heex} <- stored_heex(tried) do
      {:ok,
       %{
         dry_run: true,
         draft_id: session.draft_id,
         heex: heex,
         touched: touched(session.tree.nodes, tried.tree.nodes),
         findings: findings(tried, record)
       }}
    end
  end

  defp step(:apply, %{source: source, id: id, label: label, ops: ops} = args, %{asked: _} = call) do
    with {:ok, record} <- document(source, id, call),
         {:ok, draft} <- draft(source, record, args[:draft_id], call),
         {:ok, session} <-
           session(source, record, draft, status(source, record, args, call), call),
         {:ok, applied} <- applied(session.token, ops, label, call) do
      {:ok,
       %{
         history_id: asked_entry_id(applied, session),
         draft_id: applied.draft_id,
         touched: touched(session.tree.nodes, applied.tree.nodes),
         findings: findings(applied, record),
         note:
           gettext(
             "The change is in the editor the person has open. Nobody sees it on the site until a person publishes it there."
           )
       }}
    end
  end

  defp step(:apply, %{source: "component", id: id, label: label, ops: ops}, call) do
    with {:ok, record} <- document("component", id, call),
         {:ok, session} <- watched("component", record, call),
         {:ok, applied} <- applied(session.token, ops, label, call),
         {:ok, _rows} <- flushed(History.flush(applied.token, call.actor, people: :owner)) do
      history_id = entry_id(applied.past, session.past)
      did(record, "component", %{label: label, entry: history_id}, call)
      unsaved(history_id)
    end
  end

  defp step(:apply, %{source: source, id: id, label: label, ops: ops} = args, call) do
    with {:ok, record} <- document(source, id, call),
         {:ok, draft} <- draft(source, record, args[:draft_id], call),
         {:ok, session} <-
           session(source, record, draft, status(source, record, args, call), call),
         {:ok, applied} <- applied(session.token, ops, label, call),
         {:ok, kept} <- written(applied, source, record, draft, call) do
      history_id = entry_id(applied.past, session.past)
      did(record, source, %{label: label, entry: history_id}, call)

      {:ok,
       %{
         history_id: history_id,
         draft_id: kept.id,
         preview_url: PreviewHelpers.preview_url(kept, call.actor)
       }}
    end
  end

  defp step(:undo, %{source: "component", id: id, history_id: history_id}, call) do
    with {:ok, record} <- document("component", id, call),
         {:ok, row} <- own_row("component", record, history_id, call),
         {:ok, session} <- watched("component", record, call),
         {:ok, reverted} <- reverted(session.token, row, call),
         {:ok, _rows} <- flushed(History.flush(reverted.token, call.actor, people: :owner)) do
      history_id = entry_id(reverted.past, session.past)
      did(record, "component", %{label: undone_label(row), entry: history_id}, call)
      unsaved(history_id)
    end
  end

  defp step(:undo, %{source: source, id: id, history_id: history_id} = args, call) do
    with {:ok, record} <- document(source, id, call),
         {:ok, row} <- own_row(source, record, history_id, call),
         {:ok, draft} <- draft(source, record, row.draft_id, call),
         {:ok, session} <-
           session(source, record, draft, status(source, record, args, call), call),
         {:ok, reverted} <- reverted(session.token, row, call),
         {:ok, kept} <- written(reverted, source, record, draft, call) do
      history_id = entry_id(reverted.past, session.past)
      did(record, source, %{label: undone_label(row), entry: history_id}, call)

      {:ok,
       %{
         history_id: history_id,
         draft_id: kept.id,
         preview_url: PreviewHelpers.preview_url(kept, call.actor)
       }}
    end
  end

  defp step(:template, %{heex: heex, section: section} = args, call) do
    %{
      name: args.name,
      source: heex,
      section: section,
      scope: args[:scope] || :shared,
      document_id: args[:document_id]
    }
    |> template(call)
    |> case do
      {:ok, snippet} -> {:ok, %{id: snippet.id, name: snippet.name, site_id: snippet.site_id}}
      error -> error
    end
  end

  defp tried(token, ops),
    do:
      token
      |> EditorSession.dry_run(ops, check: @check, place: :as_read, refused: refusal(ops))
      |> refused()

  defp applied(token, ops, label, %{asked: _session} = call) do
    token
    |> EditorSession.apply_ops(ops, label,
      asked: call.ask,
      actor: call.actor,
      place: :as_read,
      refused: refusal(ops)
    )
    |> refused()
  end

  defp applied(token, ops, label, call) do
    token
    |> EditorSession.apply_ops(ops, label,
      author_type: :agent,
      backend: call.agent,
      app: call.client.app,
      via: call.via,
      author_id: call.actor.id,
      check: @check,
      place: :as_read,
      refused: refusal(ops)
    )
    |> refused()
  end

  defp template(attrs, %{actor: %{site_id: nil} = actor, tenant: tenant, shared: shared}) do
    Snippet
    |> Ash.Changeset.for_create(:master_create, Map.put(attrs, :site_id, tenant),
      actor: actor,
      context: %{shared: shared}
    )
    |> Ash.create()
  end

  defp template(attrs, %{actor: actor, shared: shared}) do
    Snippet
    |> Ash.Changeset.for_create(:create, attrs,
      actor: actor,
      tenant: actor.site_id,
      context: %{shared: shared}
    )
    |> Ash.create()
  end

  defp document(source, id, %{actor: actor, tenant: tenant}) do
    resource = Section.resource(source)

    with {:ok, opts} <- read_opts(resource, actor, id),
         {:ok, record} <- Ash.get(resource, id, opts) do
      on_site(record, tenant)
    end
  end

  defp read_opts(resource, actor, id) do
    case Section.read_opts(resource, actor) do
      {:ok, opts} -> {:ok, opts}
      :error -> not_found(resource, id)
    end
  end

  defp on_site(record, nil), do: {:ok, record}

  defp on_site(%{site_id: site_id} = record, tenant) when site_id in [nil, tenant],
    do: {:ok, record}

  defp on_site(%resource{id: id}, _tenant), do: not_found(resource, id)

  # WHICH ENTRY OF AN ERROR PAGE, the one the editor opens on when the call names none; nil for
  # every other section, whose session carries no status.
  defp status(source, record, args, call) do
    case {args[:status], call} do
      {nil, %{asked: %{status: open}}} -> open
      {status, _call} -> Section.editing_status(source, record, status: status)
    end
  end

  defp draft(_source, _record, nil, _call), do: {:ok, nil}

  # The page that asked has its own draft open, and a change lands nowhere else.
  defp draft(_source, _record, open, %{asked: %{draft_id: open}}), do: {:ok, nil}

  defp draft(source, _record, draft_id, %{asked: _session}),
    do: not_found(Drafts.resource(source), draft_id)

  defp draft(source, record, draft_id, %{actor: actor}) do
    key = Drafts.source_key(source)

    case Drafts.get(source, draft_id, actor) do
      {:ok, %{status: :draft} = draft} when :erlang.map_get(key, draft) == record.id ->
        {:ok, draft}

      _gone ->
        not_found(Drafts.resource(source), draft_id)
    end
  end

  defp session(_source, _record, _draft, status, %{asked: %{status: status} = session}),
    do: {:ok, session}

  defp session(_source, _record, _draft, _another, %{asked: %{status: open}}) do
    {:error,
     InvalidArgument.exception(
       field: :status,
       message:
         gettext("The person has the entry {$status} open. Ask them to open the other one first.",
           status: to_string(open)
         ),
       value: nil
     )}
  end

  defp session(source, record, draft, status, %{actor: actor} = call) do
    section = Section.to_underscored(source)

    found =
      with :error <- joined(section, record, draft, status, call),
           :error <-
             EditorSessionState.on_draft(section, record.id, draft && draft.id, actor.id, status) do
        open(source, record, draft, status, call)
      end

    seen(found, section, record, call)
  end

  # THE SESSION OF THE PERSON WHO TURNED AGENTS ON, when the agent names no draft of its own: the
  # one that person has open on the document's draft stage, whatever draft it writes. Their editor
  # then shows the change as it lands, and their colleagues on that session with them.
  defp joined(section, record, nil, status, %{actor: actor, tenant: tenant}) do
    with %AgentAccess{turned_on_by_id: person_id} <-
           AgentAccess.on(section, record.id, site(record, actor, tenant)),
         {:ok, %{stage: :draft} = session} <-
           EditorSessionState.find(section, record.id, person_id, status) do
      {:ok, session}
    else
      _none -> :error
    end
  end

  defp joined(_section, _record, _draft, _status, _call), do: :error

  # A COMPONENT KEEPS NO DRAFT, so an agent's change goes only into an editor a person has open on
  # it: the session of the person who turned agents on, else the one of the person the agent works
  # as. Nothing writes it to the component; a person publishes it from that editor.
  defp watched(_source, _record, %{asked: session}), do: {:ok, session}

  defp watched(source, record, %{actor: actor, tenant: tenant} = call) do
    section = Section.to_underscored(source)

    section
    |> AgentAccess.on(record.id, site(record, actor, tenant))
    |> turned_on_by()
    |> Enum.concat([actor.id])
    |> Enum.uniq()
    |> Enum.find_value(&watched_by(section, record.id, &1))
    |> watched_session(section, record, call)
  end

  defp turned_on_by(%AgentAccess{turned_on_by_id: person_id}) when is_binary(person_id),
    do: [person_id]

  defp turned_on_by(_none), do: []

  defp watched_by(section, record_id, person_id) do
    with {:ok, session} <- EditorSessionState.find(section, record_id, person_id, nil),
         [_person | _people] <- session.token |> Presence.editors() |> Presence.people() do
      session
    else
      _nobody -> nil
    end
  end

  defp watched_session(nil, _section, _record, _call) do
    {:error,
     InvalidArgument.exception(
       field: :id,
       message:
         gettext(
           "Nobody has this component open in the editor, so the change has nowhere to go. Ask a person to open the component in the editor, then try again."
         ),
       value: nil
     )}
  end

  defp watched_session(session, section, record, call),
    do: seen({:ok, session}, section, record, call)

  # NOT DONE UNTIL A PERSON PUBLISHES: the answer says so in words, so an agent does not report
  # the change as made on the site.
  defp unsaved(history_id) do
    {:ok,
     %{
       history_id: history_id,
       saved: false,
       note:
         gettext(
           "Not saved yet. The change is in the component's open editor, and nobody sees it on the site until a person presses Publish there."
         )
     }}
  end

  defp seen({:ok, _session} = found, section, record, %{agent: agent, actor: actor} = call) do
    section
    |> Presence.record(record.id)
    |> AgentPresence.seen(agent, actor, call.via, call.client)

    found
  end

  defp seen(refused, _section, _record, _call), do: refused

  # WHAT IT JUST DID, on its presence entry, for everyone with the document open: the editor's
  # activity line reads it (`MishkaCmsBuilderWeb.Live.PageAgents.activity/2`), and `entry` is its
  # History row, which its Recent line opens.
  defp did(record, source, change, %{agent: agent, actor: actor} = call) do
    source
    |> Presence.record(record.id)
    |> AgentPresence.did(agent, actor, call.via, change, call.client)
  end

  defp undone_label(%{label: label}) when is_binary(label),
    do: gettext("Took back {$change}", change: label)

  defp undone_label(_row), do: gettext("Took back a change")

  defp open(source, record, draft, status, %{actor: actor, tenant: tenant}) do
    with {:ok, session} <-
           EditorSession.open(%{
             section: Section.to_underscored(source),
             resource_id: record.id,
             site_id: site(record, actor, tenant),
             site_name: site_name(record),
             language: Map.get(record, :language),
             actor_id: actor.id,
             draft_id: draft && draft.id,
             status: status,
             template: Section.template(source, draft || record, status: status)
           }) do
      named(session, draft)
    end
  end

  defp named(session, nil), do: {:ok, session}

  defp named(session, draft),
    do: EditorSession.mark_saved(session.token, draft_id: draft.id, draft_label: draft.label)

  defp site(record, actor, tenant), do: actor.site_id || tenant || record.site_id

  defp site_name(%{site: %{name: name}}), do: name
  defp site_name(_record), do: nil

  defp part(tree, nil), do: {:ok, tree}

  defp part(tree, node_id) do
    case Tree.get(tree, node_id) do
      nil -> not_found(Node, node_id)
      _node -> {:ok, Tree.subtree(tree, node_id)}
    end
  end

  defp marked(tree),
    do: %{tree | nodes: Map.new(tree.nodes, fn {id, node} -> {id, with_id(node)} end)}

  defp with_id(%Node{kind: kind, id: id, attrs: attrs} = node) when kind in @marked,
    do: %{node | attrs: [{"data-node-id", {:string, id}} | attrs]}

  defp with_id(node), do: node

  # WHAT THE DRAFT WOULD HOLD, written as the keeper writes it (`Keeper.write_draft/6`) and trimmed
  # as a draft's template attribute trims it, so a dry run's HEEx is the HEEx a real apply stores.
  defp stored_heex(session) do
    case session.tree |> Tree.saved(session.components || []) |> Serializer.to_heex() do
      {:ok, heex} -> {:ok, String.trim(heex)}
      _unserializable -> {:error, gettext("The changed document could not be written as HEEx.")}
    end
  end

  @doc """
  What a change did to the parts of a document, each map an id to its part, before and after: the
  ids `added`, `changed` and `removed`, sorted.
  """
  @spec touched(map(), map()) :: %{added: [term()], changed: [term()], removed: [term()]}
  def touched(before, now) do
    ids = before |> Map.keys() |> Enum.concat(Map.keys(now)) |> Enum.uniq()

    Enum.reduce(ids, %{added: [], changed: [], removed: []}, fn id, acc ->
      case {Map.get(before, id), Map.get(now, id)} do
        {nil, _node} -> %{acc | added: [id | acc.added]}
        {_node, nil} -> %{acc | removed: [id | acc.removed]}
        {same, same} -> acc
        _changed -> %{acc | changed: [id | acc.changed]}
      end
    end)
    |> Map.new(fn {key, ids} -> {key, Enum.sort(ids)} end)
  end

  # THE PROBLEMS ONLY: what passed is the Audit's to show a person, not an agent's to act on.
  defp findings(session, record) do
    for finding <- Panels.audit_findings(session.tree, record, session),
        finding[:severity] not in [:ok, nil],
        !finding[:demo?] do
      %{
        node_id: finding[:node_id],
        severity: finding.severity,
        rule: finding[:rule],
        message: finding |> Map.get(:message, "") |> to_string() |> unmarked_error()
      }
    end
  end

  defp texts(tree) do
    for node <- ReadText.seen(tree),
        do: %{node_id: node.id, parent_id: node.parent_id, text: node.text}
  end

  defp refused({:ok, session}), do: {:ok, session}

  defp refused({:error, message}) when is_binary(message),
    do: {:error, InvalidArgument.exception(field: :ops, message: message, value: nil)}

  defp refused({:error, :unchanged}),
    do:
      refused(
        {:error, gettext("The edits together leave the document as it was, so none was made.")}
      )

  defp refused(_refused) do
    {:error,
     InvalidArgument.exception(
       field: :ops,
       message: gettext("The document could not take the edits, so none was made."),
       value: nil
     )}
  end

  # WHICH EDIT, WHICH PART AND WHY, so an agent mends the one edit instead of guessing among them.
  defp refusal(ops) do
    all = length(ops)

    fn at, op, reason ->
      gettext("Edit {$at} of {$all} ({$kind}): {$why} None was made.",
        at: Integer.to_string(at),
        all: Integer.to_string(all),
        kind: word(op["kind"]) || gettext("no kind"),
        why: why(reason, op)
      )
    end
  end

  defp why([%{message: message} | _more], _op), do: sentence(message)
  defp why(message, _op) when is_binary(message), do: sentence(message)

  defp why(%{line: line, message: message}, _op) when is_binary(message),
    do:
      gettext("its template cannot be read, line {$line}: {$why}",
        line: to_string(line),
        why: sentence(message)
      )

  defp why(:unknown_node, op), do: unknown(named_nodes(op))
  defp why({:unknown_neighbour, id}, _op), do: unknown(id)

  defp why(:invalid_parent, op),
    do:
      gettext("{$id} is no element of the document that takes others inside it.",
        id: word(op["parent_id"]) || "parent_id"
      )

  defp why(:cyclic_move, _op),
    do: gettext("an element cannot be moved into itself or into a part of itself.")

  defp why(:not_siblings, _op),
    do: gettext("the elements wrapped together must have the same parent.")

  defp why(:document_root, _op),
    do: gettext("the document's own outermost element cannot be changed this way.")

  defp why(:empty_template, _op), do: gettext("its template holds no element.")

  defp why(:unchanged, _op),
    do: gettext("it changes nothing, the document is like that already.")

  defp why({:no_text, id}, _op),
    do:
      gettext(
        "the element {$id} holds no words to change. Put some in it with an insert whose parent_id is {$id}.",
        id: id
      )

  defp why({:several_texts, id, texts}, _op),
    do:
      gettext("the element {$id} holds {$n} texts. Name the one you mean as node_id: {$texts}.",
        id: id,
        n: texts |> length() |> Integer.to_string(),
        texts: texts |> Enum.take(@most_texts) |> Enum.map_join(", ", &named_text/1)
      )

  defp why(_reason, _op), do: gettext("the document cannot take it.")

  defp unknown(id),
    do:
      gettext(
        "the document has no element {$id}. Read it again and take the data-node-id from there.",
        id: id
      )

  defp named_text(%{id: id, text: text}),
    do: ~s(#{id} "#{text |> String.trim() |> String.slice(0, 40)}")

  defp named_nodes(op) do
    [op["node_id"], op["node_ids"]]
    |> List.flatten()
    |> Enum.filter(&is_binary/1)
    |> Enum.join(", ")
  end

  defp word(value) when is_binary(value), do: value
  defp word(value) when is_atom(value) and not is_nil(value), do: Atom.to_string(value)
  defp word(_other), do: nil

  defp sentence(message), do: String.trim_trailing(String.trim(message), ".") <> "."

  # THE DRAFT TAKES IN THE ROWS WRITTEN BEFORE IT WAS MADE: an editor open on the document writes the
  # history the moment the change lands, so on the document's first draft the agent's own row may be
  # there with no draft, and `:undo` finds a draft's rows only.
  defp written(%{token: token} = session, source, record, draft, %{actor: actor} = call) do
    label = label(draft, call)
    write = &Keeper.write_draft(&1, source, record, actor, label, actor.id)

    with {:ok, kept} <- token |> Keeper.keep(write) |> kept(source, actor),
         {:ok, _rows} <- flushed(History.flush(token, actor, people: :owner)),
         {:ok, _adopted} <- session |> adopted(kept, actor) |> flushed() do
      {:ok, kept}
    end
  end

  defp adopted(%{draft_id: nil, token: token}, kept, actor),
    do: History.adopt_draft(token, kept.id, actor)

  defp adopted(_drafted, _kept, _actor), do: {:ok, 0}

  defp label(%{label: label}, _call) when is_binary(label), do: label

  defp label(_draft, %{agent: agent}),
    do: "#{agent} · #{Localized.datetime(DateTime.utc_now(), :yMMMdHm)}"

  defp flushed({:ok, rows}), do: {:ok, rows}

  defp flushed(_unwritten),
    do: {:error, gettext("The change was made, but its history could not be written.")}

  defp reverted(token, row, %{actor: actor, agent: agent} = call) do
    case History.revert(token, row.id, actor,
           author_type: :agent,
           backend: agent,
           app: call.client.app,
           via: call.via,
           author_id: actor.id
         ) do
      {:ok, session} -> {:ok, session}
      _gone -> not_found(HistoryEvent, row.id)
    end
  end

  defp kept({:ok, draft, _session}, _source, _actor), do: {:ok, draft}

  defp kept({:clean, %{draft_id: id}}, source, actor) when is_binary(id),
    do: Drafts.get(source, id, actor)

  defp kept({:error, message}, _source, _actor) when is_binary(message), do: {:error, message}
  defp kept(_unwritten, _source, _actor), do: {:error, gettext("The draft could not be written.")}

  # One ask's runs are one step, so the newest step is its own whenever the run changed anything.
  defp asked_entry_id(%{revision: same}, %{revision: same}), do: nil
  defp asked_entry_id(%{past: [%{id: id} | _past]}, _before), do: id

  defp entry_id([%{id: id, author_type: :agent} | _past], [%{id: before} | _earlier])
       when id != before,
       do: id

  defp entry_id([%{id: id, author_type: :agent} | _past], []), do: id
  defp entry_id(_past, _before), do: nil

  defp own_row(source, record, history_id, %{actor: %{id: actor_id} = actor, tenant: tenant}) do
    section = Section.to_atom!(source)

    HistoryEvent
    |> Ash.Query.for_read(:read, %{}, actor: actor, tenant: site(record, actor, tenant))
    |> Ash.Query.filter(
      id == ^history_id and source_type == ^section and source_id == ^record.id and
        author_id == ^actor_id
    )
    |> on_branch(source)
    |> Ash.read_one()
    |> case do
      {:ok, %HistoryEvent{} = row} -> {:ok, row}
      _none -> not_found(HistoryEvent, history_id)
    end
  end

  # A component's rows are the live record's own (no draft); every other section's are a draft's.
  defp on_branch(query, "component"), do: Ash.Query.filter(query, is_nil(draft_id))
  defp on_branch(query, _source), do: Ash.Query.filter(query, not is_nil(draft_id))

  defp not_found(resource, id),
    do: {:error, NotFound.exception(resource: resource, primary_key: id)}
end
