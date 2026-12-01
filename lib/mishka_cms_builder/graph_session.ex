# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.GraphSession do
  @moduledoc """
  One open editing session of a `:graph` editor kind (`MishkaCmsCore.Builder.Kind`): the working
  `MishkaCmsBuilder.Graph`, what is selected, the view and zoom, and the undo history.

  It is `MishkaCmsBuilder.EditorSession`'s twin for a graph and lives on the same machinery: the
  row is in `MishkaCmsBuilder.States.EditorSessionState`, every change is one compare-and-swap
  there, it is announced on the same `builder:session:<token>` topic
  (`MishkaCmsBuilder.EditorSession.topic/1`) that `MishkaCmsBuilder.Presence` rides on, and undo
  walks `MishkaCmsBuilder.States.EditorHistoryState` through
  `MishkaCmsBuilder.EditorSession.Journal.Stack` with `MishkaCmsBuilder.Document.Graph`. The page
  editor's session is untouched; the two meet on the store and nowhere else.

  `section` is the kind's key, so a session is found again (`resume/3`) and announced to plugins
  under it.

  ## One funnel

  `apply_op/3` is the only way a graph changes:

    1. `MishkaCmsBuilder.Graph.Op.build/1` refuses a malformed op;
    2. `builder:node:before_<kind>` (`MishkaCmsCore.Builder.Events.before_node/3`) lets a plugin
       rewrite or refuse it, with `meta.section` the kind's key;
    3. the kind's own `check/3` refuses what the kind does not allow, so a rewritten op is checked
       as it will be applied;
    4. `MishkaCmsBuilder.Graph.Op.apply_to/2` changes the graph or refuses with a sentence;
    5. the change is put on the undo stack, stored, announced as `{:op_applied, kind}`, and
       `builder:node:after_<kind>` is announced once it is stored.

  A refused op stores nothing and announces nothing. `apply_ops/4` folds a run of ops over one
  graph and keeps one undo step for all of them, refusing the whole run at its first refusal.

  A graph kind keeps no durable editor history: undo and redo are the journal alone.

  ## Telemetry

    * `[:mishka_cms, :graph_session, :apply, :start | :stop | :exception]` — a span around
      `apply_op/3` and `apply_ops/4`. Metadata `%{section, op}` (`op` the op's kind, `:run` for a
      run); `:stop` adds `outcome: :applied | :refused` and `reason` when refused.
    * `[:mishka_cms, :graph_session, :stepped]` — an undo or redo that moved the graph. Measurement
      `%{count: 1}`, metadata `%{section, direction}`.
  """
  use GuardedStruct
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Builder.Kind.Info
  alias MishkaCmsBuilder.Document
  alias MishkaCmsBuilder.EditorSession
  alias MishkaCmsBuilder.EditorSession.Journal.Stack
  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Op
  alias MishkaCmsBuilder.States.EditorHistoryState
  alias MishkaCmsBuilder.States.EditorSessionState

  @selectable [:node, :container, :edge]

  guardedstruct do
    field(:token, String.t(), enforce: true, derives: "validate(string, regex=^[a-z0-9]{32}$)")
    field(:section, String.t(), enforce: true, derives: "validate(string, not_empty)")
    field(:kind, atom(), enforce: true, derives: "validate(atom)")
    field(:resource_id, String.t())
    field(:status, any())
    field(:site_id, String.t())
    field(:site_name, String.t())
    field(:actor_id, String.t())
    field(:document, struct(), struct: Graph)
    field(:selection, any())
    field(:view, atom(), default: :canvas)
    field(:zoom, integer(), default: 100)
    field(:overlay, map(), default: %{})
    field(:overlay?, boolean(), default: true)
    field(:past, list(), default: [])
    field(:future, list(), default: [])
    field(:revision, integer(), default: 0)
    field(:last_entry, any())
    field(:step_run, any())
    field(:pending, any(), default: %{})
    field(:dirty?, boolean(), default: false)
    field(:saved_at, any())
    field(:problems, list(), default: [])
    field(:holder, String.t())
    field(:opened_at, any())
    field(:meta, map(), default: %{})
  end

  @typedoc "What is selected on the canvas: `{:node | :container | :edge, id}`, or `nil`."
  @type selection :: {:node | :container | :edge, String.t()} | nil

  @doc "Subscribes the calling process to a session's updates, on the page editor's topic."
  @spec subscribe(String.t()) :: :ok | {:error, term()}
  def subscribe(token), do: EditorSession.subscribe(token)

  @doc """
  A session over `attrs.document`, a `MishkaCmsBuilder.Graph` or the plain map of one, WITHOUT
  storing it: the static render of the editor uses this, and only the connected mount calls
  `open/1`, for the reason `MishkaCmsBuilder.EditorSession.build/1` gives.

  `attrs` carries `:kind` (the kind module), `:resource_id`, `:site_id`, `:site_name`,
  `:actor_id`, and optionally `:token`, `:view` and `:meta`. The view is the kind's first one
  unless `:view` names another of its views.
  """
  @spec build(map()) :: {:ok, t()} | {:error, term()}
  def build(%{kind: kind} = attrs) when is_atom(kind) do
    with {:ok, graph} <- graph(attrs[:document]) do
      builder(%{
        token: attrs[:token] || EditorSession.generate_token(),
        section: Info.editor_key!(kind),
        kind: kind,
        resource_id: attrs[:resource_id],
        site_id: attrs[:site_id],
        site_name: attrs[:site_name],
        actor_id: attrs[:actor_id],
        document: graph,
        view: view(kind, attrs[:view]),
        zoom: 100,
        meta: attrs[:meta] || %{},
        opened_at: DateTime.utc_now()
      })
    end
  end

  defp graph(%Graph{} = graph), do: {:ok, graph}
  defp graph(nil), do: Graph.builder(%{})
  defp graph(%{} = plain), do: Graph.builder(plain)

  @doc "The views `kind` offers; `view` when it is one of them, the first one otherwise."
  @spec view(module(), atom() | String.t() | nil) :: atom()
  def view(kind, view) do
    views = Info.editor_views!(kind)
    Enum.find(views, hd(views), &(Atom.to_string(&1) == to_string(view)))
  end

  @doc "Opens a session and stores it."
  @spec open(map()) :: {:ok, t()} | {:error, term()}
  def open(attrs) do
    with {:ok, session} <- build(attrs) do
      {:ok, EditorSessionState.put(session.token, session)}
    end
  end

  @doc """
  The session `actor_id` already has open on this kind's record, the newest one, so a reload goes
  on where it was instead of starting over from the saved record.
  """
  @spec resume(String.t(), String.t(), String.t() | nil) :: {:ok, t()} | :error
  def resume(section, resource_id, actor_id) do
    case EditorSessionState.find(section, resource_id, actor_id) do
      {:ok, %__MODULE__{} = session} -> {:ok, session}
      _none -> :error
    end
  end

  @doc "Fetches an open session."
  @spec fetch(String.t()) :: {:ok, t()} | :error
  def fetch(token) do
    case EditorSessionState.get(token) do
      {:ok, %__MODULE__{} = session} -> {:ok, session}
      _none -> :error
    end
  end

  @doc "Closes a session and drops its state and its history."
  @spec close(String.t()) :: :ok
  def close(token) do
    EditorHistoryState.delete_all(token)
    EditorSessionState.delete(token)
  end

  @doc """
  The one way the graph changes; see "One funnel" above. `params` is raw event input.

  `opts` may give `:actor` and `:params` for the kind's `check/3` context.

  Returns `{:ok, session}` with the change stored, or `{:error, reason}` with nothing stored:
  a validation list from `Graph.Op.build/1`, or a sentence from a plugin, the kind or the graph.
  """
  @spec apply_op(String.t(), map(), keyword()) :: {:ok, t()} | {:error, term()}
  def apply_op(token, params, opts \\ []) do
    step = make_ref()

    measured(token, :op, params, fn ->
      commit(token, &one_op(&1, params, opts, step), steps: [step])
    end)
  end

  defp one_op(session, params, opts, step) do
    with {:ok, op} <- funnel(session, params, session.document, opts),
         {:ok, graph, focus} <- run(op, session.document) do
      next =
        session
        |> record(graph, entry(op, graph, session, step))
        |> focus_on(focus)

      {:store, next, {:op_applied, op.kind}, &announce_node(&1, op)}
    end
  end

  @doc """
  Applies a run of ops as one change: one write, one broadcast, one undo step named `label`.

  Each op sees the graph the ops before it left. The first one refused refuses the whole run,
  and nothing is stored.
  """
  @spec apply_ops(String.t(), [map()], String.t(), keyword()) :: {:ok, t()} | {:error, term()}
  def apply_ops(token, params_list, label, opts \\ []) when is_list(params_list) do
    step = make_ref()

    measured(token, :run, nil, fn ->
      commit(token, &run_ops(&1, params_list, label, opts, step), steps: [step])
    end)
  end

  defp run_ops(session, params_list, label, opts, step) do
    with {:ok, graph, focus} <- fold(session, params_list, opts) do
      next =
        session
        |> record(graph, run_entry(label, step))
        |> focus_on(focus)

      {:store, next, {:op_applied, :run}}
    end
  end

  defp fold(session, params_list, opts) do
    Enum.reduce_while(params_list, {:ok, session.document, nil}, fn params, {:ok, graph, focus} ->
      with {:ok, op} <- funnel(session, params, graph, opts),
           {:ok, next, landed} <- run(op, graph) do
        {:cont, {:ok, next, landed || focus}}
      else
        refused -> {:halt, refused}
      end
    end)
  end

  defp funnel(session, params, graph, opts) do
    with {:ok, built} <- Op.build(params),
         {:ok, op} <- Events.before_node(built.kind, built, node_meta(session)) do
      checked(session, op, graph, opts)
    end
  end

  defp checked(session, op, graph, opts) do
    case session.kind
         |> Info.editor_document!()
         |> apply(:check, [op, graph, ctx(session, opts)]) do
      :ok -> {:ok, op}
      {:error, reason} -> {:error, reason}
    end
  end

  defp ctx(session, opts) do
    %{
      actor: opts[:actor],
      site_id: session.site_id,
      id: session.resource_id,
      params: opts[:params] || %{},
      token: session.token
    }
  end

  defp run(op, graph) do
    case Op.apply_to(op, graph) do
      {:ok, next} -> {:ok, next, nil}
      {:ok, next, focus} -> {:ok, next, focus}
      {:error, reason} -> {:error, reason}
    end
  end

  defp node_meta(session) do
    %{
      token: session.token,
      section: session.section,
      resource_id: session.resource_id,
      site_id: session.site_id,
      actor_id: session.actor_id
    }
  end

  defp announce_node(session, op) do
    Events.after_node(op.kind, %{
      token: session.token,
      section: session.section,
      resource_id: session.resource_id,
      site_id: session.site_id,
      actor_id: session.actor_id,
      kind: op.kind,
      node_id: op.id
    })

    {:ok, session}
  end

  defp entry(op, graph, session, ref) do
    %{
      id: Ecto.UUID.generate(),
      label: Op.label(op),
      kind: op.kind,
      node_id: op.id,
      field: field(op),
      target: Document.Graph.label(graph, op.id) || Document.Graph.label(session.document, op.id),
      ref: ref,
      at: DateTime.utc_now(),
      monotonic: System.monotonic_time(:millisecond)
    }
  end

  defp field(%{kind: :set_data, path: path}), do: Enum.join(path, ".")
  defp field(%{kind: :rename}), do: "label"
  defp field(_op), do: nil

  defp run_entry(label, ref) do
    %{
      id: Ecto.UUID.generate(),
      label: label,
      kind: :run,
      node_id: nil,
      field: nil,
      target: nil,
      ref: ref,
      at: DateTime.utc_now(),
      monotonic: System.monotonic_time(:millisecond)
    }
  end

  # A change that leaves the graph as it was is not an edit, for the reason
  # `MishkaCmsBuilder.EditorSession.Journal.record/4` gives.
  defp record(%{document: graph} = session, graph, _entry), do: session

  defp record(session, graph, entry) do
    %{
      session
      | document: graph,
        revision: session.revision + 1,
        past: Stack.push(session, session.document, entry, graph, Document.Graph),
        future: [],
        last_entry: entry,
        dirty?: true
    }
  end

  defp focus_on(session, nil),
    do: %{session | selection: valid(session.document, session.selection)}

  defp focus_on(session, id), do: %{session | selection: selected(session.document, id)}

  defp selected(graph, id) do
    case Graph.get(graph, id) do
      %Graph.Container{} -> {:container, id}
      %Graph.Node{} -> {:node, id}
      %Graph.Edge{} -> {:edge, id}
      nil -> nil
    end
  end

  defp valid(graph, {_type, id} = selection),
    do: if(selected(graph, id) == selection, do: selection, else: nil)

  defp valid(_graph, _selection), do: nil

  @doc "Steps one change back. Nothing to undo leaves the session as it is."
  @spec undo(String.t()) :: {:ok, t()} | {:error, term()}
  def undo(token), do: step(token, :undo)

  @doc "Steps one change forward."
  @spec redo(String.t()) :: {:ok, t()} | {:error, term()}
  def redo(token), do: step(token, :redo)

  defp step(token, direction) do
    kept = make_ref()

    commit(
      token,
      fn session ->
        {from, to} = stacks(session, direction)

        case {from, from != [] && entry_document(session, hd(from))} do
          {[], _none} ->
            {:ok, session}

          {[_entry | rest], :error} ->
            {:store, Map.put(session, stack(direction, :from), rest), {:history, direction}}

          {[entry | rest], {:ok, graph}} ->
            moved = %{
              entry
              | ref: EditorHistoryState.put(token, kept, session.document, graph, Document.Graph)
            }

            next =
              session
              |> Map.merge(%{
                stack(direction, :from) => rest,
                stack(direction, :to) => [moved | to]
              })
              |> Map.merge(%{
                document: graph,
                revision: session.revision + 1,
                selection: valid(graph, session.selection),
                last_entry: nil,
                dirty?: true
              })

            {:store, next, {:history, direction}, &stepped(&1, direction)}
        end
      end,
      steps: [kept]
    )
  end

  defp stacks(session, :undo), do: {session.past, session.future}
  defp stacks(session, :redo), do: {session.future, session.past}

  defp stack(:undo, :from), do: :past
  defp stack(:undo, :to), do: :future
  defp stack(:redo, :from), do: :future
  defp stack(:redo, :to), do: :past

  defp stepped(session, direction) do
    :telemetry.execute([:mishka_cms, :graph_session, :stepped], %{count: 1}, %{
      section: session.section,
      direction: direction
    })

    {:ok, session}
  end

  @doc """
  The graph a history entry would restore, or `:error` when that step is gone.
  """
  @spec entry_document(t(), map()) :: {:ok, Graph.t()} | :error
  def entry_document(%__MODULE__{token: token, document: graph} = session, %{ref: ref}) do
    case EditorHistoryState.fetch(token, ref) do
      {:ok, {:document, kept}} ->
        {:ok, kept}

      {:ok, {:patch, _patch}} ->
        Stack.walk_back(token, graph, Stack.steps_to(session, ref), Document.Graph)

      :error ->
        :error
    end
  end

  @doc """
  Selects a node, a container or an edge (`{:node, id}`…), or nothing with `nil`. A selection
  naming something that is not on the canvas selects nothing. `origin` says where it came from
  (`:canvas`, `:outline`, `:address`) and is announced with it.
  """
  @spec select(String.t(), selection(), atom()) :: {:ok, t()} | {:error, term()}
  def select(token, selection, origin \\ :canvas)

  def select(token, nil, origin),
    do: commit(token, &{:store, %{&1 | selection: nil}, {:selection, nil, origin}})

  def select(token, {type, id}, origin) when type in @selectable and is_binary(id) do
    commit(token, fn session ->
      selection = valid(session.document, {type, id})
      {:store, %{session | selection: selection}, {:selection, selection, origin}}
    end)
  end

  @doc "Switches the view (`:canvas`, `:outline`, `:code`) to one the kind offers."
  @spec set_view(String.t(), atom() | String.t()) :: {:ok, t()} | {:error, term()}
  def set_view(token, view) do
    commit(token, fn session ->
      view = view(session.kind, view)
      {:store, %{session | view: view}, {:view, view}}
    end)
  end

  @doc "Sets the zoom, in percent, inside the kind's `zoom` range."
  @spec set_zoom(String.t(), integer()) :: {:ok, t()} | {:error, term()}
  def set_zoom(token, percent) when is_integer(percent) do
    commit(token, fn session ->
      range = Info.graph_zoom!(session.kind)
      zoom = percent |> max(range[:min]) |> min(range[:max])
      {:store, %{session | zoom: zoom}, {:zoom, zoom}}
    end)
  end

  defp measured(token, op, params, change) do
    section =
      case EditorSessionState.get(token) do
        {:ok, %{section: section}} -> section
        :error -> nil
      end

    meta = %{section: section, op: op_kind(op, params)}

    :telemetry.span([:mishka_cms, :graph_session, :apply], meta, fn ->
      outcome = change.()
      {outcome, Map.merge(meta, outcome(outcome))}
    end)
  end

  defp op_kind(:run, _params), do: :run

  defp op_kind(:op, params) do
    kind = params |> Map.new(fn {key, value} -> {to_string(key), value} end) |> Map.get("kind")
    Enum.find(Op.kinds(), :unknown, &(Atom.to_string(&1) == to_string(kind)))
  end

  defp outcome({:ok, _session}), do: %{outcome: :applied}
  defp outcome({:error, reason}), do: %{outcome: :refused, reason: reason}

  # THE PAGE EDITOR'S COMMIT, for a graph: the change is worked out on the session as stored and
  # landed with a compare-and-swap, announced only once it is stored, and a history row is dropped
  # only once no stored session points at it. See `MishkaCmsBuilder.EditorSession`.
  defp commit(token, change, opts \\ []) do
    token
    |> EditorSessionState.update(&attempt(&1, change))
    |> settle(token, Keyword.get(opts, :steps, []))
  end

  defp attempt(%__MODULE__{} = session, change) do
    case change.(session) do
      {:store, next, message} -> {:write, next, {:stored, session, next, message, &{:ok, &1}}}
      {:store, next, message, then} -> {:write, next, {:stored, session, next, message, then}}
      reply -> {:skip, {:unchanged, reply}}
    end
  end

  defp attempt(_other, _change), do: {:skip, {:unchanged, {:error, :unknown_session}}}

  defp settle({:ok, {:stored, read, stored, message, then}}, token, steps) do
    forget(token, dropped(read, stored, steps))
    EditorSession.announce(token, message)
    then.(stored)
  end

  defp settle(outcome, token, steps) do
    forget(token, steps)
    unstored(outcome)
  end

  defp unstored({:ok, {:unchanged, reply}}), do: reply
  defp unstored(:error), do: {:error, :unknown_session}
  defp unstored({:error, :contended} = contended), do: contended

  defp dropped(read, stored, steps) do
    held = MapSet.new(Enum.map(stored.past ++ stored.future, & &1.ref))

    (read.past ++ read.future)
    |> Enum.map(& &1.ref)
    |> Enum.concat(steps)
    |> Enum.reject(&MapSet.member?(held, &1))
  end

  defp forget(token, refs), do: Enum.each(refs, &EditorHistoryState.delete(token, &1))
end
