# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Resources.Actions.AgentDocument do
  @moduledoc """
  The body of `MishkaCmsBuilder.AgentDocument`'s four generic actions, one `:step` each: `:read`,
  `:apply`, `:undo` and `:template`.

  The outer action is authorized by the resource's policy (the editor page's permission); every
  read and write here runs as the actor, so the document's own policies, the drafts' and the
  history's decide the rest exactly as they do for the editor page.

  A session is found or opened for the document (`session/4`): the one open on the draft, whoever
  opened it, else the actor's own on the live document's copy, else a new one from the draft or the
  record. Its node ids are the ones `:read` answers and `:apply` takes.
  """
  use Ash.Resource.Actions.Implementation
  use Gettext, backend: MishkaCmsCore.Gettext

  alias Ash.Error.Action.InvalidArgument
  alias Ash.Error.Query.NotFound
  alias MishkaCmsBuilder.{EditorSession, History, HistoryEvent, Snippet}
  alias MishkaCmsBuilder.EditorSession.Keeper
  alias MishkaCmsBuilder.States.EditorSessionState
  alias MishkaCmsCore.Localized
  alias MishkaCmsCore.Runtime.Authoring.{Drafts, Section, Tree}
  alias MishkaCmsCore.Runtime.Authoring.Tree.{Node, Serializer}

  require Ash.Query

  @marked [:tag, :component, :slot]
  @isolates ~r/[\x{2066}-\x{2069}]/u

  @impl true
  def run(input, opts, context) do
    call = %{
      actor: context.actor,
      tenant: context.tenant,
      agent: agent(input.context)
    }

    opts[:step]
    |> step(named(input.arguments), call)
    |> unmarked()
  end

  # A refusal is worded for a page (a containment rule, a placement, a validation of the core's),
  # with bidi isolates around its values; an agent reads the answer as plain text, so they are taken
  # out of every message the error carries.
  defp unmarked({:error, error}), do: {:error, unmarked_error(error)}
  defp unmarked(answer), do: answer

  defp unmarked_error(message) when is_binary(message), do: String.replace(message, @isolates, "")

  defp unmarked_error(%{errors: errors} = error) when is_list(errors),
    do: %{error | errors: Enum.map(errors, &unmarked_error/1)}

  defp unmarked_error(%{message: message} = error) when is_binary(message),
    do: %{error | message: unmarked_error(message)}

  defp unmarked_error(error), do: error

  defp named(%{source: source} = arguments) when is_atom(source),
    do: %{arguments | source: Atom.to_string(source)}

  defp named(arguments), do: arguments

  defp agent(%{shared: %{hub: %{client_name: name}}}) when is_binary(name) and name != "",
    do: name

  defp agent(_context), do: gettext("Agent")

  defp step(:read, %{source: source, id: id} = args, call) do
    with {:ok, record} <- document(source, id, call),
         {:ok, draft} <- draft(source, record, args[:draft_id], call.actor),
         {:ok, session} <- session(source, record, draft, call),
         {:ok, tree} <- part(session.tree, args[:node_id]) do
      {:ok,
       %{
         source: source,
         id: record.id,
         draft_id: session.draft_id,
         heex: tree |> marked() |> Serializer.serialize(),
         texts: texts(tree)
       }}
    end
  end

  defp step(:apply, %{source: source, id: id, label: label, ops: ops} = args, call) do
    with {:ok, record} <- document(source, id, call),
         :ok <- drafted(source),
         {:ok, draft} <- draft(source, record, args[:draft_id], call.actor),
         {:ok, session} <- session(source, record, draft, call),
         {:ok, applied} <-
           refused(
             EditorSession.apply_ops(session.token, ops, label,
               author_type: :agent,
               backend: call.agent
             )
           ),
         {:ok, draft_id} <- written(applied.token, source, record, draft, call) do
      {:ok, %{history_id: entry_id(applied.past, session.past), draft_id: draft_id}}
    end
  end

  defp step(:undo, %{source: source, id: id, history_id: history_id}, call) do
    with {:ok, record} <- document(source, id, call),
         :ok <- drafted(source),
         {:ok, row} <- own_row(source, record, history_id, call),
         {:ok, draft} <- draft(source, record, row.draft_id, call.actor),
         {:ok, session} <- session(source, record, draft, call),
         {:ok, reverted} <- reverted(session.token, row, call),
         {:ok, draft_id} <- written(reverted.token, source, record, draft, call) do
      {:ok, %{history_id: entry_id(reverted.past, session.past), draft_id: draft_id}}
    end
  end

  defp step(:template, %{heex: heex, section: section} = args, call) do
    with {:ok, _tree} <- parsed(heex) do
      attrs = %{
        name: args.name,
        source: heex,
        section: section,
        scope: args[:scope] || :shared,
        document_id: args[:document_id]
      }

      case template(attrs, call) do
        {:ok, snippet} -> {:ok, %{id: snippet.id, name: snippet.name, site_id: snippet.site_id}}
        error -> error
      end
    end
  end

  defp template(attrs, %{actor: %{site_id: nil} = actor, tenant: tenant}) do
    Snippet
    |> Ash.Changeset.for_create(:master_create, Map.put(attrs, :site_id, tenant), actor: actor)
    |> Ash.create()
  end

  defp template(attrs, %{actor: actor}) do
    Snippet
    |> Ash.Changeset.for_create(:create, attrs, actor: actor, tenant: actor.site_id)
    |> Ash.create()
  end

  defp parsed(heex) do
    case Tree.parse(heex) do
      {:ok, tree} ->
        {:ok, tree}

      {:error, %{message: message}} ->
        {:error, InvalidArgument.exception(field: :heex, message: message, value: nil)}

      {:error, _reason} ->
        {:error,
         InvalidArgument.exception(
           field: :heex,
           message: gettext("This markup cannot be read."),
           value: nil
         )}
    end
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

  defp drafted(source) do
    case Drafts.supported?(source) do
      true ->
        :ok

      false ->
        {:error,
         InvalidArgument.exception(
           field: :source,
           message:
             Localized.plain(
               "default",
               gettext_noop("A {$source} keeps no draft, so it is changed in the editor."),
               source: source
             ),
           value: source
         )}
    end
  end

  defp draft(_source, _record, nil, _actor), do: {:ok, nil}

  defp draft(source, record, draft_id, actor) do
    key = Drafts.source_key(source)

    case Drafts.get(source, draft_id, actor) do
      {:ok, %{status: :draft} = draft} when :erlang.map_get(key, draft) == record.id ->
        {:ok, draft}

      _gone ->
        not_found(Drafts.resource(source), draft_id)
    end
  end

  defp session(source, record, draft, %{actor: actor} = call) do
    case EditorSessionState.on_draft(source, record.id, draft && draft.id, actor.id) do
      {:ok, session} -> {:ok, session}
      :error -> open(source, record, draft, call)
    end
  end

  defp open(source, record, draft, %{actor: actor, tenant: tenant}) do
    with {:ok, session} <-
           EditorSession.open(%{
             section: source,
             resource_id: record.id,
             site_id: site(record, actor, tenant),
             site_name: site_name(record),
             language: Map.get(record, :language),
             actor_id: actor.id,
             draft_id: draft && draft.id,
             template: Section.template(source, draft || record, [])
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

  defp texts(tree) do
    for %Node{kind: :text, meta: meta} = node <- Tree.walk(tree),
        meta[:whitespace?] != true,
        do: %{node_id: node.id, parent_id: node.parent_id, text: node.text}
  end

  defp refused({:ok, session}), do: {:ok, session}

  defp refused({:error, message}) when is_binary(message),
    do: {:error, InvalidArgument.exception(field: :ops, message: message, value: nil)}

  defp refused(_refused) do
    {:error,
     InvalidArgument.exception(
       field: :ops,
       message: gettext("One of the edits is not valid, so none was made."),
       value: nil
     )}
  end

  defp written(token, source, record, draft, %{actor: actor} = call) do
    label = label(draft, call)
    write = &Keeper.write_draft(&1, source, record, actor, label, actor.id)

    with {:ok, draft_id} <- kept(Keeper.keep(token, write)),
         {:ok, _rows} <- flushed(History.flush(token, actor)) do
      {:ok, draft_id}
    end
  end

  defp label(%{label: label}, _call) when is_binary(label), do: label

  defp label(_draft, %{agent: agent}),
    do: "#{agent} · #{Localized.datetime(DateTime.utc_now(), :yMMMdHm)}"

  defp flushed({:ok, rows}), do: {:ok, rows}

  defp flushed(_unwritten),
    do: {:error, gettext("The change was made, but its history could not be written.")}

  defp reverted(token, row, %{actor: actor, agent: agent}) do
    case History.revert(token, row.id, actor, author_type: :agent, backend: agent) do
      {:ok, session} -> {:ok, session}
      _gone -> not_found(HistoryEvent, row.id)
    end
  end

  defp kept({:ok, draft, _session}), do: {:ok, draft.id}
  defp kept({:clean, session}), do: {:ok, session.draft_id}
  defp kept({:error, message}) when is_binary(message), do: {:error, message}
  defp kept(_unwritten), do: {:error, gettext("The draft could not be written.")}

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
        author_id == ^actor_id and not is_nil(draft_id)
    )
    |> Ash.read_one()
    |> case do
      {:ok, %HistoryEvent{} = row} -> {:ok, row}
      _none -> not_found(HistoryEvent, history_id)
    end
  end

  defp not_found(resource, id),
    do: {:error, NotFound.exception(resource: resource, primary_key: id)}
end
