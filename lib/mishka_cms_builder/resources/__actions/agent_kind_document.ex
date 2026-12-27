# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Resources.Actions.AgentKindDocument do
  @moduledoc """
  The body of `MishkaCmsBuilder.AgentKindDocument`'s four generic actions, one `:step` each:
  `:read`, `:apply` (with its dry run), `:undo` and `:check`.

  The outer action is authorized by the resource's policy (the kind's editor permission and the
  switch); the record is read by the kind's own `load/1` as the actor, so the kind decides whose
  record it is exactly as it does for its editor page. The session is found as the resource's
  "The editor's own session" says, and every op goes through it.
  """
  use Ash.Resource.Actions.Implementation
  use Gettext, backend: MishkaCmsCore.Gettext

  alias Ash.Error.Action.InvalidArgument
  alias Ash.Error.Query.NotFound
  alias MishkaCmsBuilder.{AgentAccess, AgentPresence, Assistant, DocumentSession, Hold}
  alias MishkaCmsBuilder.EditorSession.Keeper
  alias MishkaCmsBuilder.Resources.Actions.AgentDocument
  alias MishkaCmsBuilderWeb.Canvas
  alias MishkaCmsCore.Builder.Kind
  alias MishkaCmsCore.Builder.Kind.Info

  @impl true
  def run(input, opts, context) do
    with {:ok, call} <- call(input, context) do
      opts[:step]
      |> step(input.arguments, call)
      |> AgentDocument.unmarked()
    end
  end

  # WHO CALLS: an agent, named by its hub, or the site's assistant at work on what the actor asked,
  # named by the ask the call carries. The policy let the call in; an ask that ended since is refused.
  defp call(%{context: given, arguments: %{kind: kind, id: id}}, %{actor: actor, tenant: tenant}) do
    call = %{actor: actor, tenant: tenant, ask: Assistant.asked_in(given)}

    case call.ask do
      nil ->
        {:ok,
         Map.merge(call, %{
           agent: AgentDocument.agent(given),
           assistant: nil,
           via: AgentDocument.via(given),
           client: AgentDocument.client(given)
         })}

      ask ->
        with {:ok, asked, session} <- Assistant.standing_on(ask, kind, id, actor) do
          {:ok,
           Map.merge(call, %{
             agent: asked.name,
             assistant: asked.assistant,
             asked: {session, asked.page}
           })}
        end
    end
  end

  defp step(:read, args, call) do
    with {:ok, open} <- opened(args, call) do
      document = plain(open.session)

      {:ok,
       %{
         kind: args.kind,
         id: args.id,
         document: document,
         problems: problems(open, document),
         stamp: stamp(open.session.stamp),
         held: is_pid(open.page),
         ops: ops(open.session.document_module)
       }}
    end
  end

  defp step(:apply, %{ops: ops, dry_run: true} = args, call) do
    with {:ok, open} <- opened(args, call),
         {:ok, tried} <-
           refused(DocumentSession.dry_run(open.session.token, ops, run_opts(open, call))) do
      document = plain(tried)

      {:ok,
       %{
         dry_run: true,
         document: document,
         touched: AgentDocument.touched(parts(plain(open.session)), parts(document)),
         problems: problems(open, document)
       }}
    end
  end

  defp step(:apply, %{ops: ops, label: label} = args, call) do
    with {:ok, open} <- opened(args, call),
         {:ok, applied} <-
           refused(
             DocumentSession.apply_ops(open.session.token, ops, label, run_opts(open, call))
           ) do
      step_id = step_id(applied, open.session, call)
      answer = open |> kept(applied) |> Map.put(:step_id, step_id)

      did(open, %{label: label, entry: step_id}, call)

      {:ok, answer}
    end
  end

  defp step(:undo, %{step_id: step_id} = args, call) do
    with {:ok, open} <- opened(args, call),
         :ok <- own_step(open.session, step_id, call),
         {:ok, undone} <-
           undone(DocumentSession.undo(open.session.token, only: step_id, page: open.page)) do
      answer =
        open
        |> kept(undone)
        |> Map.put(:undone, step_id)

      did(open, %{label: undone_label(open.session, step_id), entry: step_id}, call)

      {:ok, answer}
    end
  end

  defp step(:check, args, call) do
    with {:ok, open} <- opened(args, call) do
      {:ok, %{problems: problems(open, plain(open.session))}}
    end
  end

  # THE KIND, ITS CANVAS AND THE RECORD AS THE KIND READS IT FOR THE ACTOR, then the session (see the
  # resource's "The editor's own session"), with the agent seen on the record.
  defp opened(%{kind: key, id: id}, %{actor: actor} = call) do
    ctx = %{
      actor: actor,
      site_id: actor.site_id,
      id: id,
      params: %{"id" => id},
      token: nil,
      agent: call.agent
    }

    with {:ok, kind} <- kind(key),
         {:ok, canvas} <- canvas(kind),
         {:ok, loaded} <- loaded(kind, ctx),
         {:ok, session, page} <- session(kind, canvas, loaded, ctx, call) do
      seen(session, call)
      {:ok, %{kind: kind, session: session, page: page, ctx: %{ctx | token: session.token}}}
    end
  end

  # THE SITE'S ASSISTANT IS NO AGENT OF ITS OWN in Presence: the person who asked is there.
  defp seen(_session, %{ask: ask}) when is_binary(ask), do: :ok

  defp seen(session, call) do
    session
    |> DocumentSession.record_key()
    |> AgentPresence.seen(call.agent, call.actor, call.via, call.client)
  end

  # WHAT IT JUST DID, on its presence entry, for everyone with the record open: the editor's
  # activity line reads it (`MishkaCmsBuilderWeb.Live.PageAgents.activity/2`), and `entry` is its
  # step, which its Recent line marks in History.
  defp did(_open, _change, %{ask: ask}) when is_binary(ask), do: :ok

  defp did(%{session: session}, change, call) do
    session
    |> DocumentSession.record_key()
    |> AgentPresence.did(call.agent, call.actor, call.via, change, call.client)
  end

  defp undone_label(%{past: past}, step_id) do
    case Enum.find(past, &(&1.id == step_id)) do
      %{label: label} when is_binary(label) -> gettext("Took back {$change}", change: label)
      _gone -> gettext("Took back a change")
    end
  end

  defp kind(key) do
    case Kind.fetch(key) do
      {:ok, kind} -> {:ok, kind}
      :error -> invalid(:kind, gettext("No editor kind is called {$key}.", key: key), key)
    end
  end

  defp canvas(kind) do
    case Canvas.fetch(Info.editor_canvas!(kind)) do
      {:ok, canvas} -> {:ok, canvas}
      :error -> invalid(:kind, gettext("This editor's canvas is not installed."), nil)
    end
  end

  defp loaded(kind, %{id: id} = ctx) do
    case kind |> Info.editor_document!() |> apply(:load, [ctx]) do
      {:ok, loaded} -> {:ok, loaded}
      {:error, {sentence, _path}} when is_binary(sentence) -> {:error, sentence}
      {:error, sentence} when is_binary(sentence) -> {:error, sentence}
      {:error, _not_found} -> {:error, NotFound.exception(resource: kind, primary_key: id)}
    end
  end

  defp session(_kind, _canvas, _loaded, _ctx, %{asked: {session, page}}),
    do: {:ok, session, page}

  defp session(kind, canvas, loaded, ctx, call) do
    section = Info.editor_key!(kind)

    found =
      with :error <- held(kind, section, ctx.id),
           :error <- turned_on_by(section, ctx.id, call),
           :error <- own(section, ctx.id, call.actor) do
        opened_session(kind, canvas, loaded, ctx)
      end

    current(found, loaded)
  end

  # THE HOLDER'S SESSION of a `:single` kind's record, and the holder's page, whose lock the change
  # keeps. The hold itself stays the holder's.
  defp held(kind, section, id) do
    with :single <- Info.editor_editing!(kind),
         {pid, %{token: token}} <- Hold.holder(section, id),
         {:ok, session} <- DocumentSession.fetch(token) do
      {:ok, session, pid}
    else
      _nobody -> :error
    end
  end

  defp turned_on_by(section, id, %{actor: actor, tenant: tenant}) do
    with %AgentAccess{turned_on_by_id: person_id} <-
           AgentAccess.on({:kind, section}, id, actor.site_id || tenant),
         {:ok, session} <- DocumentSession.resume(section, id, person_id) do
      {:ok, session, nil}
    else
      _none -> :error
    end
  end

  defp own(section, id, actor) do
    case DocumentSession.resume(section, id, actor.id) do
      {:ok, session} -> {:ok, session, nil}
      :error -> :error
    end
  end

  defp opened_session(kind, canvas, loaded, %{actor: actor, id: id}) do
    attrs = %{
      kind: kind,
      document_module: canvas.document_module(),
      resource_id: id,
      site_id: actor.site_id,
      actor_id: actor.id,
      document: loaded.document,
      meta: Map.get(loaded, :meta, %{}),
      saved_at: loaded[:saved_at],
      stamp: loaded[:stamp]
    }

    case DocumentSession.open(attrs) do
      {:ok, session} -> {:ok, session, nil}
      {:error, _reason} -> {:error, gettext("The editor could not open this document.")}
    end
  end

  # A SESSION NO PAGE HOLDS CATCHES UP WITH THE RECORD, as the editor page's does when its admin
  # comes back: with nothing unsaved, a record whose draft stamp moved puts its document in place.
  defp current({:ok, %{dirty?: false, stamp: kept} = session, nil}, %{stamp: written} = loaded)
       when written != nil and written != kept do
    with {:ok, document} <- session.document_module.cast(loaded.document),
         {:ok, adopted} <-
           DocumentSession.adopt(session.token, document,
             saved_at: loaded[:saved_at],
             stamp: written
           ) do
      {:ok, adopted, nil}
    end
  end

  defp current(found, _loaded), do: found

  defp run_opts(%{page: page, ctx: ctx}, call),
    do: [actor: call.actor, params: ctx.params, agent: call.agent, page: page, asked: call.ask]

  # SAVED AS THE EDITOR SAVES IT, on each change, in the Keeper's turn: a page that holds the record
  # saves the same change in the same turn, and whichever comes second finds nothing to write. A
  # `:staged` kind is saved when a person says so. The problems are the kind's Audit on the result,
  # the ones a dry run answers.
  defp kept(%{kind: kind, ctx: ctx} = open, session) do
    written =
      case Info.editor_autosave!(kind) do
        :each_change ->
          session.token
          |> Keeper.keep(&DocumentSession.save(&1, ctx), :infinity, DocumentSession)
          |> saved()

        _staged ->
          %{saved: false}
      end

    Map.put(written, :problems, problems(open, plain(session)))
  end

  defp saved({:ok, _saved, _session}), do: %{saved: true}
  defp saved({:clean, _session}), do: %{saved: true}
  defp saved({:error, sentence}) when is_binary(sentence), do: %{saved: false, refused: sentence}

  defp saved(_unwritten),
    do: %{
      saved: false,
      refused: gettext("The change is in the editor, but it could not be saved.")
    }

  defp step_id(%{revision: same}, %{revision: same}, _call), do: nil
  defp step_id(%{past: [%{id: id, agent: agent} | _older]}, _before, %{agent: agent}), do: id
  defp step_id(_applied, _before, _call), do: nil

  defp own_step(%{past: past}, step_id, %{agent: agent, assistant: assistant}) do
    case Enum.find(past, &(&1.id == step_id)) do
      %{agent: ^agent, assistant: ^assistant} ->
        :ok

      _other ->
        invalid(:step_id, gettext("That is not one of your changes in this editor."), step_id)
    end
  end

  defp undone({:ok, session}), do: {:ok, session}

  defp undone({:error, :not_newest}) do
    invalid(
      :step_id,
      gettext(
        "Someone changed this after that step, so it is no longer the newest one and cannot be taken back alone. Read it again and change it with apply."
      ),
      nil
    )
  end

  defp undone(refused), do: refused(refused)

  defp plain(%{document_module: module, document: document}), do: module.dump(document)

  defp ops(module) do
    case function_exported?(module, :ops, 0) do
      true -> module.ops()
      false -> []
    end
  end

  # Every part of a plain document by its id: the items of each of its lists that carry one.
  defp parts(document) do
    for {_key, items} <- document,
        is_list(items),
        %{} = item <- items,
        id = Map.get(item, :id),
        id != nil,
        into: %{},
        do: {id, item}
  end

  # THE PROBLEMS ONLY, in plain words: what passed is the Audit's to show a person.
  defp problems(%{kind: kind, ctx: ctx}, document) do
    findings(Info.editor_document!(kind).problems(document, ctx))
  end

  defp findings(problems) do
    for %{level: level} = problem <- problems, level != :ok do
      %{
        level: level,
        message:
          problem |> Map.get(:message, "") |> to_string() |> AgentDocument.unmarked_error(),
        rule: problem[:rule],
        node: problem[:node],
        container: problem[:container],
        edge: problem[:edge],
        field: problem[:field]
      }
    end
  end

  defp stamp(stamp) when is_integer(stamp) or is_binary(stamp), do: stamp
  defp stamp(_stamp), do: nil

  defp refused({:ok, session}), do: {:ok, session}

  defp refused({:error, [%{field: field, message: message} | _more]}),
    do: invalid(:ops, "#{field}: #{AgentDocument.unmarked_error(message)}", field)

  defp refused({:error, sentence}) when is_binary(sentence), do: invalid(:ops, sentence, nil)

  defp refused({:error, :unknown_session}),
    do: {:error, gettext("The editor session went away. Read the document again.")}

  defp refused(_refused),
    do: invalid(:ops, gettext("One of the edits is not valid, so none was made."), nil)

  defp invalid(field, message, value),
    do: {:error, InvalidArgument.exception(field: field, message: message, value: value)}
end
