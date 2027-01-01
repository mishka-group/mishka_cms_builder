# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.DocumentSession do
  @moduledoc """
  One open editing session of an editor kind (`MishkaCmsCore.Builder.Kind`): the working document,
  what is selected, the view and zoom, and the undo history.

  It knows nothing of the document's shape. Its `document_module` (a `MishkaCmsBuilder.Document`,
  the one the kind's canvas type edits, such as `MishkaCmsBuilder.Document.Graph`) casts the
  document, builds and makes each change, names it for the history and says what an id selects.

  It is `MishkaCmsBuilder.EditorSession`'s twin for every kind and lives on the same machinery:
  the row is in `MishkaCmsBuilder.States.EditorSessionState`, every change is one compare-and-swap
  there, it is announced on the same `builder:session:<token>` topic
  (`MishkaCmsBuilder.EditorSession.topic/1`) that `MishkaCmsBuilder.Presence` rides on, and undo
  walks `MishkaCmsBuilder.States.EditorHistoryState` through
  `MishkaCmsBuilder.EditorSession.Journal.Stack` with the document module. The page editor's
  session is untouched; the two meet on the store and nowhere else.

  `section` is the kind's key, so a session is found again (`resume/3`) and announced to plugins
  under it.

  ## One funnel

  `apply_op/3` is the only way a document changes:

    0. a page that may not change the document refuses: the editor page that calls (or
       `opts[:page]`) said with `lock/2` why it may not (it only watches, looks at a version or
       runs a preview), and that sentence is the answer, whoever made the op (the page itself, a
       kind's rail form, a plugin's menu item);
    1. the document module's `op/1` refuses a malformed op;
    2. `builder:node:before_<kind>` (`MishkaCmsCore.Builder.Events.before_node/3`) lets a plugin
       rewrite or refuse it, with `meta.section` the kind's key;
    3. the kind's own `check/3` refuses what the kind does not allow, so a rewritten op is checked
       as it will be applied;
    4. its `apply_op/2` changes the document or refuses with a sentence;
    5. the change is put on the undo stack, stored, announced as `{:op_applied, kind}`, and
       `builder:node:after_<kind>` is announced once it is stored, with the op itself under `op`.
       A run from `apply_ops/4` announces each of its ops the same way once the run is stored,
       in order, each carrying `run: %{ref, label}` (one `ref` for the whole run, `label` its
       History row), so a plugin hears a kind change, a fix, a splice or a paste as it hears a
       single change.

  On a graph (`MishkaCmsBuilder.Graph`) the change carries the room its kind's layout makes after
  it (`MishkaCmsBuilder.Graph.Layout.settled/3` with `MishkaCmsBuilder.Graph.Scene.options/1`): a
  group let go on another settles beside it, a group that grew pushes the ones under it down, a new
  label widens its gap, in the same undo step and through the same funnel, whether the change came
  from the canvas or from a kind's own form.

  A refused op stores nothing and announces nothing. Undo, redo and `go_to/2` keep the same
  lock. `apply_ops/4` folds a run of ops over one
  document and keeps one undo step for all of them, refusing the whole run at its first refusal.

  A kind keeps no durable editor history: undo and redo are the journal alone.

  ## Typing is one step

  Edits of one field of one item that follow each other, each within two seconds of the one
  before, merge into one undo step and one History row: typing a pipe's condition is one change,
  not one per pause. An op names its field through the document module's `entry/2`; a run from
  `apply_ops/4` names one when every op in it touches the same item's same field. Another item,
  another field, an undo or a pause longer than the window starts a new step.

  ## Telemetry

    * `[:mishka_cms, :document_session, :apply, :start | :stop | :exception]` — a span around
      `apply_op/3` and `apply_ops/4`. Metadata `%{section, op}` (`op` the op's kind, `:run` for a
      run); `:stop` adds `outcome: :applied | :refused` and `reason` when refused.
    * `[:mishka_cms, :document_session, :stepped]` — an `undo/1` or `redo/1` that moved the
      document. Measurement `%{count: 1}`, metadata `%{section, direction}`.
    * `[:mishka_cms, :document_session, :noted]` — `note/3` added a row. Measurement
      `%{count: 1}`, metadata `%{section}`.
    * `[:mishka_cms, :builder, :history, :go]` — `go_to/2` moved the document to another step of
      the history, in one change. Measurement `%{steps: n}` (how many undo or redo steps it
      crossed), metadata `%{section, from, to}` (the two indexes).

  ## The history list

  `entries/1` is the session's undo steps as a list, newest first, numbered from the oldest (`1`):
  the steps that can be undone, the current one marked, and above them the ones undone that a
  redo brings back. `go_to/2` moves the document to the step an index names, as that many undo or
  redo steps, so a later redo still works; `0` is the document before the first step.

  A change made outside the document, such as a rename written to the record at once, is told
  with `note/3`: a row among the others by its time, with no index, which undo, redo and
  `go_to/2` pass over. A session keeps its newest 50 notes.
  """
  use GuardedStruct
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Builder.Kind.Info
  alias MishkaCmsBuilder.Assistant
  alias MishkaCmsBuilder.EditorSession
  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Layout
  alias MishkaCmsBuilder.Graph.Scene
  alias MishkaCmsBuilder.EditorSession.Journal
  alias MishkaCmsBuilder.EditorSession.Journal.Stack
  alias MishkaCmsBuilder.KindReading
  alias MishkaCmsBuilder.States.EditorHistoryState
  alias MishkaCmsBuilder.States.EditorSessionState
  alias MishkaCmsCore.Runtime.AgentHeex

  @typing_ms 2_000
  @notes 50
  @whole "document"
  @locks MishkaCmsBuilder.DocumentSession.Locks

  guardedstruct do
    field(:token, String.t(), enforce: true, derives: "validate(string, regex=^[a-z0-9]{32}$)")
    field(:section, String.t(), enforce: true, derives: "validate(string, not_empty)")
    field(:kind, atom(), enforce: true, derives: "validate(atom)")
    field(:document_module, atom(), enforce: true, derives: "validate(atom)")
    field(:resource_id, String.t())
    field(:status, any())
    field(:site_id, String.t())
    field(:site_name, String.t())
    field(:actor_id, String.t())
    field(:document, any())
    field(:selection, any())
    field(:chosen, map())
    field(:view, atom() | String.t(), default: :canvas)
    field(:zoom, integer(), default: 100)
    field(:past, list(), default: [])
    field(:future, list(), default: [])
    field(:notes, list(), default: [])
    field(:revision, integer(), default: 0)
    field(:last_entry, any())
    field(:step_run, any())
    field(:pending, any(), default: %{})
    field(:dirty?, boolean(), default: false)
    field(:saved_at, any())
    field(:stamp, any())
    field(:problems, list(), default: [])
    field(:opened_at, any())
    field(:meta, map(), default: %{})
  end

  @typedoc "What is selected: `{type, id}` as the document module's `selection/2` names it, or `nil`."
  @type selection :: {atom(), String.t()} | nil

  @doc "Subscribes the calling process to a session's updates, on the page editor's topic."
  @spec subscribe(String.t()) :: :ok | {:error, term()}
  def subscribe(token), do: EditorSession.subscribe(token)

  @doc """
  A session over `attrs.document`, cast by `attrs.document_module`, WITHOUT storing it: the static
  render of the editor uses this, and only the connected mount calls `open/1`, for the reason
  `MishkaCmsBuilder.EditorSession.build/1` gives.

  `attrs` carries `:kind` (the kind module), `:document_module` (a `MishkaCmsBuilder.Document`),
  `:resource_id`, `:site_id`, `:site_name`, `:actor_id`, and optionally `:token`, `:view`,
  `:meta`, `:saved_at` (when the record was last written, as the kind's `load/1` said) and
  `:stamp` (the record's draft stamp, `MishkaCmsCore.Builder.Kind.Document`'s "The draft stamp").
  The view is the kind's first one unless `:view` names another of its views.
  """
  @spec build(map()) :: {:ok, t()} | {:error, term()}
  def build(%{kind: kind, document_module: module} = attrs) when is_atom(kind) do
    with {:ok, document} <- module.cast(attrs[:document]) do
      builder(%{
        token: attrs[:token] || EditorSession.generate_token(),
        section: Info.editor_key!(kind),
        kind: kind,
        document_module: module,
        resource_id: attrs[:resource_id],
        site_id: attrs[:site_id],
        site_name: attrs[:site_name],
        actor_id: attrs[:actor_id],
        document: document,
        view: view(kind, attrs[:view], attrs[:views] || []),
        zoom: 100,
        meta: attrs[:meta] || %{},
        saved_at: attrs[:saved_at],
        stamp: attrs[:stamp],
        opened_at: DateTime.utc_now()
      })
    end
  end

  @doc """
  The view to open: `view` when it is one of `kind`'s own (an atom) or one of `more`, the keys of
  the views a plugin adds on `builder:views` (kept as the key, text); `kind`'s first view otherwise.
  """
  @spec view(module(), atom() | String.t() | nil, [String.t()]) :: atom() | String.t()
  def view(kind, view, more \\ []) do
    views = Info.editor_views!(kind)
    wanted = to_string(view)

    case Enum.find(views, &(Atom.to_string(&1) == wanted)) do
      nil when wanted != "" -> if(wanted in more, do: wanted, else: hd(views))
      nil -> hd(views)
      own -> own
    end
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
  The one way the document changes; see "One funnel" above. `params` is raw event input.

  `opts` may give `:actor` and `:params` for the kind's `check/3` context, `:page`, the editor
  page the change is made for when it is not the calling process (see `lock/2`), and `:now`, the
  monotonic milliseconds the two-second typing window reads instead of the clock.

  `catch_up: true` says the change puts in place a document the record already holds (a session
  taking the newer draft another admin saved). The kind's `check/3` finds it as `ctx.catch_up`, so
  a rule of who may write a part does not refuse content that is already saved; every other rule
  still applies. It is `false` for every other change.

  Returns `{:ok, session}` with the change stored, or `{:error, reason}` with nothing stored:
  what the document module's `op/1` refused, or a sentence from a plugin, the kind or the document.
  """
  @spec apply_op(String.t(), map(), keyword()) :: {:ok, t()} | {:error, term()}
  def apply_op(token, params, opts \\ []) do
    step = make_ref()

    measured(token, :op, params, fn ->
      with :ok <- unlocked(token, opts) do
        commit(token, &one_op(&1, params, opts, step), steps: [step])
      end
    end)
  end

  defp one_op(session, params, opts, step) do
    with {:ok, op} <- funnel(session, params, session.document, opts),
         {:ok, changed, focus} <- run(session, op, session.document) do
      document = settled(session, [params], changed, opts)

      next =
        session
        |> record(document, entry(op, document, session, step, now(opts)))
        |> focus_on(focus, Keyword.get(opts, :page, self()))

      {:store, next, {:op_applied, op.kind}, &announce_node(&1, op)}
    end
  end

  @doc """
  Applies a run of ops as one change: one write, one broadcast, one undo step named `label`.

  Each op sees the document the ops before it left. The first one refused refuses the whole run,
  and nothing is stored.

  A run whose ops all touch one field of one part merges into the History row before it when
  both come within two seconds, as typing does. A run that is one field to the person but several
  ops to the document (a pipe's condition saved with its kind, tone and words) says so with
  `field: "condition"`: when every op names the same part, the run is that part's `field` edit and
  merges with the next one of the same. So does a run of ops that name no part, such as the whole
  document put in place for one setting kept beside its parts: it is the document's `field` edit.

  `agent: name` says an agent made the run: its History row names it (`entries/1`'s `agent`), it
  never merges with a step before or after it, so it is one undo step of its own, and it chooses
  nothing on anyone's page. The kind's `check/3` finds the name as `ctx.agent`, so a kind holds
  what an agent may write to its own rule. What the kind stores as HEEx
  (`MishkaCmsCore.Builder.Kind.Info.heex_fields/1`) is held to the core's
  `MishkaCmsCore.Runtime.AgentHeex` inside the change: every such value the document did not hold
  before, or the run is refused and the session left untouched.

  `asked: ask` says the site's assistant made the run because `opts[:actor]`, the person on the
  page, asked it to (`MishkaCmsBuilder.Assistant.ask/3`). Whether that still holds is asked before
  anything else (`MishkaCmsBuilder.Assistant.standing/3`), and an ask that is over, another
  person's or another assistant's refuses the run. It is an agent's run in every other way, named
  after the assistant, on the page that asked, and its History row says who asked (`entries/1`'s
  `assistant` and `asked_by`). `agent:` and `page:` are then the ask's, whatever the caller gave.
  Runs of one ask with nothing made in between are one undo step, its label theirs joined.

  `read: true` stores nothing the kind itself cannot read (`MishkaCmsBuilder.KindReading`): the run
  is refused with a sentence and the session stays as it was. The page asks it for a document a
  person wrote as code; an agent's whole document is always asked.
  """
  @spec apply_ops(String.t(), [map()], String.t(), keyword()) :: {:ok, t()} | {:error, term()}
  def apply_ops(token, params_list, label, opts \\ []) when is_list(params_list) do
    step = make_ref()

    measured(token, :run, nil, fn ->
      with {:ok, opts} <- asked(token, opts),
           :ok <- unlocked(token, opts) do
        commit(token, &run_ops(&1, params_list, label, opts, step), steps: [step])
      end
    end)
  end

  @doc """
  The session as `apply_ops/4` would leave it, worked out on a copy: every op through the same
  funnel (the document module's `op/1`, `builder:node:before_<kind>`, the kind's `check/3`), in
  order, all or nothing, with `agent:` and `asked:` as `apply_ops/4` takes them. Nothing is stored,
  nothing is announced and no undo step is kept, so the answer is what an agent reads before it
  decides to write.
  """
  @spec dry_run(String.t(), [map()], keyword()) :: {:ok, t()} | {:error, term()}
  def dry_run(token, params_list, opts \\ []) when is_list(params_list) do
    with {:ok, session} <- fetch_or_gone(token),
         {:ok, opts} <- asked(token, opts),
         {:ok, document, _focus, _ops} <- fold(session, params_list, opts),
         :ok <- held_heex(session, document, opts),
         :ok <- read_by_kind(session, params_list, document, opts) do
      {:ok, %{session | document: document}}
    end
  end

  @doc """
  Writes `session`'s document with its kind's `save/2`, past `builder:save:before` (a plugin
  refuses with a sentence) and announcing `builder:save:after` once it is written. `ctx` is the
  kind's ctx of whoever saves; the session's token and draft stamp are put in it. Answers what
  `save/2` answered. The editor page and an agent save through it, each in
  `MishkaCmsBuilder.EditorSession.Keeper.keep/4`'s turn.
  """
  @spec save(t(), map()) :: {:ok, map()} | {:error, term()}
  def save(%__MODULE__{kind: kind} = session, ctx) do
    data = session.document_module.dump(session.document)
    stamped = Map.merge(ctx, %{token: session.token, stamp: session.stamp})

    with :ok <- Events.before_save(Map.put(meta(session), :document, data)),
         {:ok, _saved} = saved <- Info.editor_document!(kind).save(data, stamped) do
      Events.after_save(%{
        record_id: session.resource_id,
        section: session.section,
        stage: :draft
      })

      saved
    end
  end

  defp meta(session) do
    %{
      section: session.section,
      resource_id: session.resource_id,
      site_id: session.site_id,
      actor_id: session.actor_id
    }
  end

  @doc """
  The key of `MishkaCmsBuilder.Presence` everyone with the session's record open meets on,
  whichever session each one has: the kind's key and the record's id.
  """
  @spec record_key(t()) :: String.t()
  def record_key(%__MODULE__{section: section, resource_id: id}), do: "#{section}:#{id}"

  @doc """
  The site the session's record is on: the one its kind's `load/1` named (`meta.site_id`, a
  master's on another site), else the session's own; `nil` for a record of no site.
  """
  @spec record_site(t()) :: String.t() | nil
  def record_site(%__MODULE__{meta: meta, site_id: site_id}), do: meta[:site_id] || site_id

  @doc """
  Says why the calling page may not change `token`'s document (`sentence`), or that it may again
  (`nil`). The page editor of a kind keeps it current: it only watches while another holds the
  record, it looks at a version or a named draft, or a preview runs.

  The lock is the page's own: an admin's other page of the same session keeps its own, and the
  lock goes with the page's process. While it stands, `apply_op/3`, `apply_ops/4`, `undo/1`,
  `redo/1` and `go_to/2` called from that page (or naming it in `opts[:page]`) answer
  `{:error, sentence}` and change nothing.
  """
  @spec lock(String.t(), String.t() | nil) :: :ok
  def lock(token, sentence) when is_binary(token) and (is_binary(sentence) or is_nil(sentence)) do
    key = {token, self()}

    case {locked(token), sentence} do
      {same, same} -> :ok
      {nil, why} -> registered(Registry.register(@locks, key, why))
      {_was, nil} -> Registry.unregister(@locks, key)
      {_was, why} -> registered(Registry.update_value(@locks, key, fn _was -> why end))
    end
  end

  defp registered({:ok, _owner}), do: :ok
  defp registered({_new, _old}), do: :ok

  @doc "Why `page` (the calling process by default) may not change `token`'s document, or `nil`."
  @spec locked(String.t(), pid()) :: String.t() | nil
  def locked(token, page \\ self()) do
    case Registry.lookup(@locks, {token, page}) do
      [{_page, why}] -> why
      [] -> nil
    end
  end

  defp unlocked(token, opts) do
    case locked(token, Keyword.get(opts, :page, self())) do
      nil -> :ok
      why -> {:error, why}
    end
  end

  # A RUN SOMEONE ASKED THE SITE'S ASSISTANT FOR is an agent's run in the assistant's name, on the
  # page that asked.
  defp asked(token, opts) do
    case Keyword.pop(opts, :asked) do
      {nil, opts} ->
        {:ok, opts}

      {ask, opts} ->
        with {:ok, session} <- fetch_or_gone(token),
             {:ok, asked} <- Assistant.standing(ask, session, opts[:actor]) do
          by = Map.put(asked, :ask, ask)
          {:ok, Keyword.merge(opts, agent: asked.name, page: asked.page, by: by)}
        end
    end
  end

  defp run_ops(session, params_list, label, opts, step) do
    with {:ok, document, focus, ops} <- fold(session, params_list, opts),
         :ok <- held_heex(session, document, opts),
         :ok <- read_by_kind(session, params_list, document, opts) do
      next =
        session
        |> record(document, run_entry(session, params_list, label, step, opts))
        |> focus_on(chosen_by(focus, opts), Keyword.get(opts, :page, self()))

      run = %{ref: step, label: label}
      {:store, next, {:op_applied, :run}, &announce_run(&1, ops, run)}
    end
  end

  # WHAT THE KIND NAMES AS HEEX is held to the core's rule in an agent's run: every value under one
  # of those keys that the document did not hold before.
  defp held_heex(session, document, opts) do
    case {opts[:agent], Info.heex_fields(session.kind)} do
      {nil, _fields} -> :ok
      {_agent, []} -> :ok
      {_agent, fields} -> new_heex(session, document, fields)
    end
  end

  defp new_heex(%{document_module: module} = session, document, fields) do
    was = session.document |> module.dump() |> heex(fields)

    document
    |> module.dump()
    |> heex(fields)
    |> Enum.reject(&(&1 in was))
    |> Enum.find_value(:ok, fn source ->
      case AgentHeex.check(source, was) do
        :ok -> nil
        refused -> refused
      end
    end)
  end

  defp read_by_kind(session, params_list, document, opts) do
    whole? = Enum.any?(params_list, &(&1["kind"] == "replace"))

    case opts[:read] || (opts[:agent] && whole?) do
      true ->
        KindReading.readable(
          session.kind,
          session.document_module.dump(document),
          ctx(session, opts)
        )

      _no ->
        :ok
    end
  end

  defp heex(%{} = data, fields) when not is_struct(data) do
    Enum.flat_map(data, fn
      {key, value} when is_binary(value) ->
        (to_string(key) in fields && [value]) || []

      {_key, value} ->
        heex(value, fields)
    end)
  end

  defp heex(items, fields) when is_list(items), do: Enum.flat_map(items, &heex(&1, fields))
  defp heex(_value, _fields), do: []

  # AN AGENT CHOOSES NOTHING: its run lands on the pages of the people watching it, and what each
  # of them has chosen stays theirs.
  defp chosen_by(focus, opts) do
    case opts[:agent] do
      nil -> focus
      _agent -> nil
    end
  end

  defp fold(session, params_list, opts) do
    session
    |> room(params_list)
    |> Enum.reduce_while({:ok, session.document, nil, []}, fn params,
                                                              {:ok, document, focus, ops} ->
      with {:ok, op} <- funnel(session, params, document, opts),
           {:ok, next, landed} <- run(session, op, document) do
        {:cont, {:ok, next, landed || focus, [op | ops]}}
      else
        refused -> {:halt, refused}
      end
    end)
    |> case do
      {:ok, document, focus, ops} -> {:ok, document, focus, Enum.reverse(ops)}
      refused -> refused
    end
  end

  # A graph's change with the `place` ops its kind's layout makes room with after it
  # (`MishkaCmsBuilder.Graph.Layout.settled/3`): a group let go on another settles beside it, a
  # group that grew pushes the ones under it down, a new label widens its gap. Any other document
  # is changed as it is.
  defp room(%{document: %Graph{} = graph, kind: kind}, params_list),
    do: Layout.settled(graph, params_list, Scene.options(kind))

  defp room(_session, params_list), do: params_list

  # The document one op left, with the room its kind's layout makes after it, through the funnel
  # like any change; a place the funnel refuses leaves the op's own document.
  defp settled(session, params_list, document, opts) do
    extra = session |> room(params_list) |> Enum.drop(length(params_list))

    tried =
      Enum.reduce_while(extra, {:ok, document}, fn params, {:ok, acc} ->
        with {:ok, op} <- funnel(session, params, acc, opts),
             {:ok, next, _landed} <- run(session, op, acc) do
          {:cont, {:ok, next}}
        else
          _refused -> {:halt, :refused}
        end
      end)

    case tried do
      {:ok, next} -> next
      :refused -> document
    end
  end

  defp funnel(session, params, document, opts) do
    with {:ok, built} <- session.document_module.op(params),
         {:ok, op} <- Events.before_node(built.kind, built, node_meta(session)) do
      checked(session, op, document, opts)
    end
  end

  defp checked(session, op, document, opts) do
    case session.kind
         |> Info.editor_document!()
         |> apply(:check, [op, session.document_module.dump(document), ctx(session, opts)]) do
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
      token: session.token,
      catch_up: Keyword.get(opts, :catch_up, false),
      agent: opts[:agent]
    }
  end

  defp run(session, op, document) do
    case session.document_module.apply_op(op, document) do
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
    Events.after_node(op.kind, node_summary(session, op))
    {:ok, session}
  end

  defp announce_run(session, ops, run) do
    Enum.each(ops, &Events.after_node(&1.kind, Map.put(node_summary(session, &1), :run, run)))
    {:ok, session}
  end

  defp node_summary(session, op) do
    %{
      token: session.token,
      section: session.section,
      resource_id: session.resource_id,
      site_id: session.site_id,
      actor_id: session.actor_id,
      kind: op.kind,
      node_id: Map.get(op, :id),
      op: op
    }
  end

  # The clock the typing window reads: `opts[:now]` (milliseconds, any monotonic origin) when the
  # caller gives one, so a test can stand on either side of the window.
  defp now(opts), do: Keyword.get_lazy(opts, :now, fn -> System.monotonic_time(:millisecond) end)

  defp entry(op, document, %{document_module: module} = session, ref, now) do
    %{label: label, field: field} = module.entry(op, session.kind)

    %{
      id: Ecto.UUID.generate(),
      label: label,
      kind: op.kind,
      node_id: op.id,
      field: field,
      target: entry_target(op, document, session),
      actor_id: session.actor_id,
      ref: ref,
      at: DateTime.utc_now(),
      monotonic: now
    }
  end

  # A rename's own sentence says the new name.
  defp entry_target(%{kind: :rename}, _document, _session), do: nil

  defp entry_target(%{id: id}, document, %{document_module: module} = session),
    do: module.label(document, id) || module.label(session.document, id)

  defp run_entry(session, params_list, label, ref, opts) do
    {node_id, field} = run_field(session, params_list, opts)
    ask = opts[:by][:ask]

    %{
      id: Ecto.UUID.generate(),
      label: Journal.joined(session.last_entry, label, ask),
      kind: :run,
      node_id: node_id,
      field: field,
      target: nil,
      actor_id: opts[:by][:person_id] || session.actor_id,
      agent: opts[:agent],
      assistant: opts[:by][:assistant],
      asked_by: opts[:by][:person],
      ask: ask,
      ref: ref,
      at: DateTime.utc_now(),
      monotonic: now(opts)
    }
  end

  # An agent's run names no field, so it merges with no other step but one of its own ask.
  defp run_field(session, params_list, opts) do
    case opts[:agent] do
      nil -> one_field(session, params_list, opts[:field])
      _agent -> {nil, nil}
    end
  end

  defp one_field(%{document_module: module}, params_list, field) when is_binary(field) do
    ids =
      params_list
      |> Enum.map(fn params ->
        case module.op(params) do
          {:ok, op} -> Map.get(op, :id) || :document
          _refused -> nil
        end
      end)
      |> Enum.uniq()

    case ids do
      [id] when is_binary(id) -> {id, field}
      [:document] -> {@whole, field}
      _many -> {nil, nil}
    end
  end

  defp one_field(%{document_module: module, kind: kind}, params_list, nil) do
    touched =
      params_list
      |> Enum.map(fn params ->
        case module.op(params) do
          {:ok, op} -> {Map.get(op, :id), module.entry(op, kind).field}
          _refused -> {nil, nil}
        end
      end)
      |> Enum.uniq()

    case touched do
      [{id, field}] when is_binary(id) and is_binary(field) -> {id, field}
      _many -> {nil, nil}
    end
  end

  # A change that leaves the document as it was is not an edit, for the reason
  # `MishkaCmsBuilder.EditorSession.Journal.record/4` gives.
  defp record(%{document: document} = session, document, _entry), do: session

  defp record(session, document, entry) do
    %{
      session
      | document: document,
        revision: session.revision + 1,
        past:
          Stack.push(
            session,
            session.document,
            entry,
            document,
            session.document_module,
            @typing_ms
          ),
        future: [],
        last_entry: entry,
        dirty?: true
    }
  end

  defp focus_on(session, nil, _page),
    do: %{session | selection: valid(session, session.document, session.selection)}

  defp focus_on(session, id, page),
    do: chose(session, session.document_module.selection(session.document, id), page)

  defp chose(session, selection, page),
    do: %{
      session
      | selection: selection,
        chosen: %{page: page, selection: selection, at: System.unique_integer([:monotonic])}
    }

  defp valid(session, document, {_type, id} = selection) when is_binary(id) do
    case session.document_module.selection(document, id) do
      ^selection -> selection
      _other -> nil
    end
  end

  defp valid(_session, _document, _selection), do: nil

  @doc """
  Steps one change back. Nothing to undo leaves the session as it is.

  `opts[:only]` names the step to take back, by its id in `entries/1`'s rows: when another step
  was made after it, nothing moves and the answer is `{:error, :not_newest}`. `opts[:page]` is the
  editor page the step is made for, as `apply_op/3` takes it (see `lock/2`).
  """
  @spec undo(String.t(), keyword()) :: {:ok, t()} | {:error, term()}
  def undo(token, opts \\ []), do: locked_step(token, :undo, opts)

  @doc "Steps one change forward."
  @spec redo(String.t()) :: {:ok, t()} | {:error, term()}
  def redo(token), do: locked_step(token, :redo, [])

  defp locked_step(token, direction, opts) do
    with :ok <- unlocked(token, opts), do: step(token, direction, opts[:only])
  end

  defp step(token, direction, only) do
    kept = make_ref()

    commit(
      token,
      fn session ->
        with true <- newest?(session, only), do: one_step(session, direction, kept)
      end,
      steps: [kept]
    )
  end

  defp one_step(session, direction, kept) do
    case moved(session, direction, kept) do
      :none -> {:ok, session}
      {:dropped, next} -> {:store, next, {:history, direction}}
      {:moved, next} -> {:store, next, {:history, direction}, &stepped(&1, direction)}
    end
  end

  defp newest?(_session, nil), do: true
  defp newest?(%{past: [%{id: id} | _older]}, id), do: true
  defp newest?(_session, _only), do: {:error, :not_newest}

  # ONE UNDO OR REDO STEP worked out on `session` in memory: the step's document is put in place and
  # the step moves to the other stack under `kept`, the reference its patch is remembered by. A step
  # whose document is gone is dropped without moving the document; `:none` when the stack is empty.
  defp moved(session, direction, kept) do
    {from, to} = stacks(session, direction)

    case {from, from != [] && entry_document(session, hd(from))} do
      {[], _none} ->
        :none

      {[_entry | rest], :error} ->
        {:dropped, Map.put(session, stack(direction, :from), rest)}

      {[entry | rest], {:ok, document}} ->
        remembered =
          EditorHistoryState.put(
            session.token,
            kept,
            session.document,
            document,
            session.document_module
          )

        next =
          session
          |> Map.merge(%{
            stack(direction, :from) => rest,
            stack(direction, :to) => [%{entry | ref: remembered} | to]
          })
          |> Map.merge(%{
            document: document,
            revision: session.revision + 1,
            selection: valid(session, document, session.selection),
            last_entry: nil,
            dirty?: true
          })

        {:moved, next}
    end
  end

  @doc """
  Adds a row to the history list for a change that is not a step of the document, such as a
  rename the record took at once: `label` is its sentence, `opts[:target]` the part it names and
  `opts[:actor_id]` who made it (the session's actor when left out). Undo and redo never reach
  it. Announced as `{:noted, :history}`.
  """
  @spec note(String.t(), String.t(), keyword()) :: {:ok, t()} | {:error, term()}
  def note(token, label, opts \\ []) when is_binary(label) do
    commit(token, fn session ->
      note = %{
        id: Ecto.UUID.generate(),
        label: label,
        target: opts[:target],
        at: DateTime.utc_now(),
        actor_id: Keyword.get(opts, :actor_id, session.actor_id)
      }

      notes = Enum.take([note | session.notes], @notes)
      {:store, %{session | notes: notes}, {:noted, :history}, &note_told/1}
    end)
  end

  @typedoc """
  One row of the history list: its `index` (the oldest step is `1`; `nil` for a `note/3`), its `id`,
  which stays its own while `index` counts from the oldest step kept, the sentence that names it
  (`label`, and `target` the name of the part it changed, when it has one), when it was made, who
  made it (`actor_id`, and `agent` the agent's name when an agent made it as that person;
  `assistant`, its key, and `asked_by`, the person who asked, when it is the site's assistant,
  named to a reader with `MishkaCmsBuilder.Presence.name/2`), whether it is the step the document
  stands at now (`current?`) and whether it was undone (`undone?`, a redo brings it back).
  """
  @type entry :: %{
          index: pos_integer() | nil,
          id: String.t() | nil,
          label: String.t(),
          target: String.t() | nil,
          at: DateTime.t(),
          actor_id: String.t() | nil,
          agent: String.t() | nil,
          assistant: String.t() | nil,
          asked_by: map() | nil,
          current?: boolean(),
          undone?: boolean()
        }

  defp note_told(session) do
    :telemetry.execute([:mishka_cms, :document_session, :noted], %{count: 1}, %{
      section: session.section
    })

    {:ok, session}
  end

  @doc "The session's history, newest first: see \"The history list\" above."
  @spec entries(t()) :: [entry()]
  def entries(%__MODULE__{past: past, future: future, notes: notes}) do
    done = length(past)

    undone =
      future
      |> Enum.with_index(done + 1)
      |> Enum.map(fn {entry, index} -> row(entry, index, done) end)
      |> Enum.reverse()

    kept =
      past
      |> Enum.with_index()
      |> Enum.map(fn {entry, offset} -> row(entry, done - offset, done) end)

    noted(undone ++ kept, notes)
  end

  # A note goes above the first step made before it; rows are newest first.
  defp noted(rows, notes) do
    notes
    |> Enum.reverse()
    |> Enum.reduce(rows, fn note, acc ->
      row = %{
        index: nil,
        id: note.id,
        label: note.label,
        target: note.target,
        at: note.at,
        actor_id: note.actor_id,
        agent: nil,
        assistant: nil,
        asked_by: nil,
        current?: false,
        undone?: false
      }

      {newer, older} = Enum.split_while(acc, &(DateTime.compare(&1.at, note.at) == :gt))
      newer ++ [row | older]
    end)
  end

  defp row(entry, index, done) do
    %{
      index: index,
      id: entry[:id],
      label: entry.label,
      target: entry[:target],
      at: entry.at,
      actor_id: entry[:actor_id],
      agent: entry[:agent],
      assistant: entry[:assistant],
      asked_by: entry[:asked_by],
      current?: index == done,
      undone?: index > done
    }
  end

  @doc """
  Moves the document to the step `index` names in `entries/1`, as undo or redo steps: `0` undoes
  every step, an index above the current one redoes up to it. An index past either end stops at
  that end. Answers the session as it was when it is already there.

  The steps are worked out together and land as one change: one write, one broadcast (as the
  undo or redo it is) and one new revision, so the page and the autosave hear it once however many
  rows it crosses. A later undo or redo goes on from there step by step.
  """
  @spec go_to(String.t(), non_neg_integer()) :: {:ok, t()} | {:error, term()}
  def go_to(token, index) when is_integer(index) and index >= 0 do
    with :ok <- unlocked(token, []),
         {:ok, session} <- fetch_or_gone(token) do
      went(token, index, refs(length(session.past) + length(session.future)))
    end
  end

  # The steps are counted again on the session as stored; when another page added steps since it
  # was read, there are too few references and the move is worked out again with enough.
  defp went(token, index, kept) do
    token
    |> commit(&walked(&1, index, kept), steps: kept)
    |> case do
      {:more, steps} -> went(token, index, refs(steps))
      result -> result
    end
  end

  defp walked(session, index, kept) do
    done = length(session.past)
    target = min(index, done + length(session.future))
    steps = abs(target - done)
    direction = if target < done, do: :undo, else: :redo

    case {steps, steps <= length(kept)} do
      {0, _enough} ->
        {:ok, session}

      {_steps, true} ->
        next =
          kept
          |> Enum.take(steps)
          |> Enum.reduce(session, &walked_once(&2, direction, &1))
          |> Map.put(:revision, session.revision + 1)

        {:store, next, {:history, direction}, &gone(&1, steps, done, target)}

      {_steps, false} ->
        {:more, steps}
    end
  end

  defp walked_once(session, direction, kept) do
    case moved(session, direction, kept) do
      :none -> session
      {_moved, next} -> next
    end
  end

  defp refs(count), do: Enum.map(1..count//1, fn _n -> make_ref() end)

  defp gone(session, steps, from, to) do
    :telemetry.execute([:mishka_cms, :builder, :history, :go], %{steps: steps}, %{
      section: session.section,
      from: from,
      to: to
    })

    {:ok, session}
  end

  defp fetch_or_gone(token) do
    case fetch(token) do
      {:ok, session} -> {:ok, session}
      :error -> {:error, :unknown_session}
    end
  end

  defp stacks(session, :undo), do: {session.past, session.future}
  defp stacks(session, :redo), do: {session.future, session.past}

  defp stack(:undo, :from), do: :past
  defp stack(:undo, :to), do: :future
  defp stack(:redo, :from), do: :future
  defp stack(:redo, :to), do: :past

  defp stepped(session, direction) do
    :telemetry.execute([:mishka_cms, :document_session, :stepped], %{count: 1}, %{
      section: session.section,
      direction: direction
    })

    {:ok, session}
  end

  @doc """
  The document a history entry would restore, or `:error` when that step is gone.
  """
  @spec entry_document(t(), map()) :: {:ok, term()} | :error
  def entry_document(%__MODULE__{token: token, document: document} = session, %{ref: ref}) do
    case EditorHistoryState.fetch(token, ref) do
      {:ok, {:document, kept}} ->
        {:ok, kept}

      {:ok, {:patch, _patch}} ->
        Stack.walk_back(token, document, Stack.steps_to(session, ref), session.document_module)

      :error ->
        :error
    end
  end

  @doc """
  Selects a node, a container or an edge (`{:node, id}`…), or nothing with `nil`. A selection
  naming something that is not in the document selects nothing. `origin` says where it came from
  (`:canvas`, `:outline`, `:address`) and is announced with it.

  The choice is the calling page's (`chosen`): an editor page keeps what is chosen, the view and
  the zoom as its own, and takes a choice from the session only when it made it (a part a change
  of its own chose, or this call from its process). Another page of the same session keeps its
  own.
  """
  @spec select(String.t(), selection(), atom()) :: {:ok, t()} | {:error, term()}
  def select(token, selection, origin \\ :canvas)

  def select(token, nil, origin),
    do: commit(token, &{:store, chose(&1, nil, self()), {:selection, nil, origin}})

  def select(token, {type, id}, origin) when is_atom(type) and is_binary(id) do
    page = self()

    commit(token, fn session ->
      selection = valid(session, session.document, {type, id})
      {:store, chose(session, selection, page), {:selection, selection, origin}}
    end)
  end

  @doc """
  Records a save: when it was saved, the problems the saved document has and the record's new
  draft stamp (the session's own when the answer has none), as the kind's `save/2` answered them
  (`opts[:saved]`). The session stays dirty when it changed after the
  revision the save carried (`opts[:as_of]`), so a change made while the save ran is saved next.
  Announced as `{:saved, :each_change}`. `MishkaCmsBuilder.EditorSession.Keeper` calls it.
  """
  @spec mark_saved(String.t(), keyword()) :: {:ok, t()} | {:error, term()}
  def mark_saved(token, opts) do
    saved = Keyword.get(opts, :saved, %{})

    commit(token, fn session ->
      next = %{
        session
        | dirty?: session.revision != Keyword.get(opts, :as_of, session.revision),
          saved_at: Map.get(saved, :saved_at, DateTime.utc_now()),
          stamp: Map.get(saved, :stamp, session.stamp),
          problems: Map.get(saved, :problems, [])
      }

      {:store, next, {:saved, :each_change}}
    end)
  end

  @doc """
  Puts `document` in place as it is, with no step to undo: a watcher of a `:single` kind follows
  the holder's document this way, and takes over from it. The history starts again from here, and
  the selection is kept when it still names something. Announced as `{:adopted, :document}`.
  `opts[:saved_at]` and `opts[:stamp]` record when the document was written and its draft stamp,
  for a session that takes the record's newer document on its admin's return or takes over
  another session's document, so its next save descends from what it took. Either one given
  alone, over the same document, is recorded without touching the history.
  """
  @spec adopt(String.t(), term(), keyword()) :: {:ok, t()} | {:error, term()}
  def adopt(token, document, opts \\ []) do
    written =
      for {key, value} <- Keyword.take(opts, [:saved_at, :stamp]),
          value != nil,
          into: %{},
          do: {key, value}

    commit(token, fn
      %{document: ^document} = session ->
        case Map.take(session, Map.keys(written)) do
          ^written -> {:ok, session}
          _older -> {:store, Map.merge(session, written), {:adopted, :document}}
        end

      session ->
        next =
          Map.merge(
            %{
              session
              | document: document,
                revision: session.revision + 1,
                past: [],
                future: [],
                notes: [],
                last_entry: nil,
                dirty?: false,
                selection: valid(session, document, session.selection)
            },
            written
          )

        {:store, next, {:adopted, :document}}
    end)
  end

  @doc "Switches the view (`:canvas`, `:outline`, `:code`) to one the kind offers."
  @spec set_view(String.t(), atom() | String.t(), [String.t()]) :: {:ok, t()} | {:error, term()}
  def set_view(token, view, more \\ []) do
    commit(token, fn session ->
      view = view(session.kind, view, more)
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
    meta =
      case EditorSessionState.get(token) do
        {:ok, %__MODULE__{} = session} ->
          %{section: session.section, op: op_kind(session, op, params)}

        _none ->
          %{section: nil, op: op_kind(nil, op, params)}
      end

    :telemetry.span([:mishka_cms, :document_session, :apply], meta, fn ->
      outcome = change.()
      {outcome, Map.merge(meta, outcome(outcome))}
    end)
  end

  defp op_kind(_session, :run, _params), do: :run

  defp op_kind(%{document_module: module}, :op, params) do
    case module.op(params) do
      {:ok, %{kind: kind}} -> kind
      _refused -> :unknown
    end
  end

  defp op_kind(nil, :op, _params), do: :unknown

  defp outcome({:ok, _session}), do: %{outcome: :applied}
  defp outcome({:error, reason}), do: %{outcome: :refused, reason: reason}

  # THE PAGE EDITOR'S COMMIT, for any document: the change is worked out on the session as stored and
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
