# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindHost do
  @moduledoc """
  The builder page (`MishkaCmsBuilderWeb.Live.BuilderLive`) opened on an editor kind
  (`MishkaCmsCore.Builder.Kind`) rather than a page section: one host, one chrome, the kind's
  document in the middle.

  `BuilderLive` hands a mount over here when its address names no page section, and this module
  attaches its own `handle_params`, `handle_event` and `handle_info` hooks with
  `Phoenix.LiveView.attach_hook/4`. Each one halts, so the page editor's handlers never see a kind's
  socket and a kind's events never reach them. `BuilderLive` draws `render/1` for such a socket and
  calls `terminate/2` when it closes.

  ## Addresses

  A kind opens at the builder's own address, `/runtime/builder/<key>/<id>`, or at an address its
  extension routes to `BuilderLive` with the kind's key as the action
  (`{:live, "/my_extension/workflows/:id/edit", BuilderLive, :"my_extension.workflow"}`). Both
  are the same page. The address also carries the view (`?view=outline`) and what is selected
  (`?node=<id>`, `?container=<id>` or `?edge=<id>`, or the names the kind's `selection_params`
  gives them, such as `?step=<id>` and `?group=<id>`): both are read in `handle_params` and
  patched when they change, so a reload or a shared link opens where it was.

  ## Opening

  The kind is read with `MishkaCmsCore.Builder.Kind.fetch/1` and opened only for whom
  `MishkaCmsCore.Builder.Kind.allowed?/2` lets in; `MishkaCmsBuilderWeb.SidebarMenu` declares the
  builder page for every kind's permissions, so `MishkaCmsCore.Sidebar.PageGuard` lets them reach
  this check. Its `canvas` is looked up on `builder:canvases` (`MishkaCmsBuilderWeb.Canvas`); the
  kind's document module `load/1`s the record. The connected mount opens a
  `MishkaCmsBuilder.DocumentSession` over it, or resumes the one this admin already has open on
  the record, joins `MishkaCmsBuilder.Presence` on the record, so everyone who has it open sees
  each other, and announces `builder:session:after_open`.

  ## The overlay

  A kind may draw a live state over its document, such as the dots of a running run: its document
  module answers `topics/1` (`MishkaCmsCore.Builder.Kind.Document`), and the connected page follows
  those PubSub topics. Every message heard there goes to the kind's `overlay/3` with the overlay as
  it stands, and the one it answers is drawn; the first message is `:opened`, once the page is
  connected, so the kind can draw what was already going. The overlay is a map the kind owns, with
  one key of the host's, `shown?`, which a `:toggle_overlay` button flips; it is handed to the
  canvas, to the node component, to every rail tab and window and to a `{module, function}` button
  label.

  ## The sheet, the tree, the code drawer and the right-press menu

  `open_sheet` `{tab}` and `close_sheet` open and close the History sheet (`@sheet`, the open
  tab's key or `nil`; its tabs are `kind_host.sheet_tabs`, `KindParts.sheet_tabs/2`).
  `toggle_code` opens and closes the code drawer under the canvas (`@code_drawer?`).
  `tree_select` `{type, id}` chooses a part from the Layers tab as a press on the canvas does;
  `tree_filter` `{value}` and `tree_toggle` `{id}` keep the tab's filter and folded rows in
  `@tree`. `tree_rename` and `tree_drop`, like every `graph_*` event, go to the canvas
  (`MishkaCmsBuilderWeb.Canvas.event/5`). `ctx` `{action, type, id}` runs a right-press menu item
  (`kind_host.context_actions`, `KindParts.context_actions/2`): a plugin's `run` is called with
  `%{target, document, ctx}` and its answer made, `{:ops, ops, label}` as one undo step; a
  builder's own item goes to the canvas as a `ctx` event.

  `history_go`, `draft_save_as`, `snapshot_look`, `snapshot_use`, `snapshot_leave`,
  `stage_publish`, `preview_toggle`, `code_apply`, `code_discard` and `part_code_apply` are
  named and answered with nothing changed until the editor builds them; `@looking` (the snapshot
  drawn read-only) and `@preview` (the preview under way) are `nil` until then.

  ## Toasts

  A kind's rail tab, window or form runs in the builder page's process but cannot reach its flash:
  a LiveComponent's `put_flash/3` reaches the page only from the component's own `handle_event/3`,
  not from `update/2` or from a form's hook. Any of them calls `flash/2` instead, and the page shows
  the sentence as a toast:

      MishkaCmsBuilderWeb.Live.KindHost.flash(:info, gettext("The step is called %{name} now.", name: name))

  A window a `{:window, module}` or `{:drawer, module}` button opened closes itself once its work
  is done with `close_window/0`.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  import Phoenix.LiveView

  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Scene
  alias MishkaCmsBuilder.EditorSession.Keeper
  alias MishkaCmsBuilder.Hold
  alias MishkaCmsBuilder.EditorSession
  alias MishkaCmsBuilder.Presence
  alias MishkaCmsBuilderWeb.Canvas
  alias MishkaCmsBuilderWeb.Live.KindChrome
  alias MishkaCmsBuilderWeb.Live.KindParts
  alias MishkaCmsBuilderWeb.Live.Shell
  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Builder.Kind
  alias MishkaCmsCore.Builder.Kind.Info

  @selectable ~w(node container edge)

  # The workflow editor's second pass names these events now; the tracks that build them give
  # each its handler here, and until then each is answered with nothing changed.
  @later ~w(history_go draft_save_as snapshot_look snapshot_use snapshot_leave stage_publish
            preview_toggle code_apply code_discard part_code_apply)

  # How long the page waits, on its way out, for the last change to be written.
  @keep_patience 2_000

  @doc """
  Shows `message` as a toast of `kind` (`:info` or `:error`) on the builder page this process
  draws. Called from a kind's rail tab, window or form; outside a builder page it does nothing.
  """
  @spec flash(:info | :error, String.t()) :: :ok
  def flash(kind, message) when kind in [:info, :error] and is_binary(message) do
    send(self(), {:kind_flash, kind, message})
    :ok
  end

  @doc "Closes the kind's window or drawer on the builder page this process draws."
  @spec close_window() :: :ok
  def close_window do
    send(self(), :kind_close_window)
    :ok
  end

  @doc """
  Opens the kind whose key is `key` on the record `params["id"]` names, or sends the viewer back
  to the dashboard with a sentence: a kind nobody added, one they may not open, one whose canvas no
  plugin brings, a record that is not there.
  """
  @spec mount(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:ok, Phoenix.LiveView.Socket.t()} | {:ok, Phoenix.LiveView.Socket.t(), keyword()}
  def mount(key, params, socket) do
    actor = socket.assigns[:current_user]

    with {:ok, kind} <- found(Kind.fetch(key)),
         :ok <- allowed(kind, actor),
         {:ok, canvas} <- canvas(kind),
         {:ok, loaded} <- load(kind, actor, params),
         {:ok, session} <- session(socket, kind, canvas, actor, params, loaded) do
      {:ok, mounted(socket, kind, canvas, actor, loaded, session), layout: false}
    else
      {:error, reason} -> {:ok, refuse(socket, reason)}
    end
  end

  defp found({:ok, kind}), do: {:ok, kind}
  defp found(:error), do: {:error, :unknown}

  defp allowed(kind, actor) do
    case Kind.allowed?(kind, actor) do
      true -> :ok
      false -> {:error, :forbidden}
    end
  end

  defp canvas(kind) do
    case Canvas.fetch(Info.editor_canvas!(kind)) do
      {:ok, canvas} -> {:ok, canvas}
      :error -> {:error, :no_canvas}
    end
  end

  defp load(kind, actor, params),
    do: kind |> Info.editor_document!() |> apply(:load, [ctx(actor, params, nil)])

  @doc "What a kind's document callbacks are handed: the actor, the site, the id, the address, the token."
  @spec ctx(map() | nil, map(), String.t() | nil) :: map()
  def ctx(actor, params, token) do
    %{
      actor: actor,
      site_id: actor && actor.site_id,
      id: params["id"],
      params: params,
      token: token
    }
  end

  defp session(socket, kind, canvas, actor, params, loaded) do
    attrs = %{
      kind: kind,
      document_module: canvas.document_module(),
      resource_id: params["id"],
      site_id: actor.site_id,
      actor_id: actor.id,
      document: loaded.document,
      view: params["view"],
      meta: Map.get(loaded, :meta, %{})
    }

    case connected?(socket) do
      false -> DocumentSession.build(attrs)
      true -> resumed(Info.editor_key!(kind), attrs)
    end
  end

  defp resumed(section, attrs) do
    case DocumentSession.resume(section, attrs.resource_id, attrs.actor_id) do
      {:ok, session} -> {:ok, session}
      :error -> DocumentSession.open(attrs)
    end
  end

  defp mounted(socket, kind, canvas, actor, loaded, session) do
    if connected?(socket) do
      DocumentSession.subscribe(session.token)
      EditorSession.subscribe(record(session))
      Presence.join(record(session), actor)
      Events.session_opened(session)
      follow(kind, ctx(actor, %{"id" => session.resource_id}, session.token))
    end

    single? = Info.editor_editing!(kind) == :single

    rails = KindParts.rails(kind, actor)

    socket
    |> assign(:kind_host, %{
      kind: kind,
      canvas: canvas,
      loaded: loaded,
      path: nil,
      rails: rails,
      commands: KindParts.commands(kind, actor),
      toolbar: KindParts.toolbar(kind, actor),
      topbar: KindParts.topbar(kind),
      palette: KindParts.palette(kind, ctx(actor, %{"id" => session.resource_id}, nil)),
      views: KindParts.views(kind, actor),
      sheet_tabs: KindParts.sheet_tabs(kind, actor),
      context_actions: KindParts.context_actions(kind, actor),
      goto: Shell.goto_targets(actor)
    })
    |> assign(:page_title, loaded.title)
    |> assign(:editors, [])
    |> assign(:findings, [])
    |> assign(:rail, %{tab: first_tab(rails), hidden?: rails == [], width: 320})
    |> assign(:command_open, false)
    |> assign(:command_query, "")
    |> assign(:window, nil)
    |> assign(:keeping?, false)
    |> assign(:save_error, nil)
    |> assign(:hold, %{
      single?: single?,
      holder: nil,
      mine?: not single? or not connected?(socket),
      idle: nil,
      yielded?: false
    })
    |> assign(:picked, nil)
    |> assign(:overlay, %{shown?: true})
    |> assign(:palette_tab, nil)
    |> assign(:palette_query, "")
    |> assign(:sheet, nil)
    |> assign(:tree, %{filter: "", collapsed: []})
    |> assign(:code_drawer?, false)
    |> assign(:looking, nil)
    |> assign(:preview, nil)
    |> put_session(session)
    |> attach_hook(:kind_host, :handle_params, &handle_params/3)
    |> attach_hook(:kind_host, :handle_event, &handle_event/3)
    |> attach_hook(:kind_host, :handle_info, &handle_info/2)
    |> attach_hook(:kind_host, :handle_async, &handle_async/3)
    |> held()
  end

  # The kind's own topics, and the first overlay message once the page is connected.
  defp follow(kind, ctx) do
    document = Info.editor_document!(kind)

    if function_exported?(document, :topics, 1),
      do: Enum.each(document.topics(ctx), &Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, &1))

    if function_exported?(document, :overlay, 3), do: send(self(), {:kind_overlay, :opened})
  end

  # A `:single` kind: the first editor to arrive holds the record, the rest watch the holder's
  # session and take it over when the holder leaves or goes idle.
  defp held(%{assigns: %{hold: %{single?: false}}} = socket), do: socket

  defp held(socket) do
    case connected?(socket) do
      true ->
        session = socket.assigns.session

        Phoenix.PubSub.subscribe(
          MishkaCmsCore.PubSub,
          Hold.topic(session.section, session.resource_id)
        )

        claim(socket)

      false ->
        socket
    end
  end

  defp claim(%{assigns: %{session: session}} = socket) do
    actor = socket.assigns[:current_user]

    case Hold.claim(
           session.section,
           session.resource_id,
           %{actor_id: actor.id, token: session.token},
           session.site_id
         ) do
      :ok ->
        socket
        |> adopt_from(socket.assigns.hold.holder)
        |> update(:hold, &%{&1 | holder: nil, mine?: true, yielded?: false})
        |> idle_soon()

      {:held, pid, holder} ->
        Process.monitor(pid)
        DocumentSession.subscribe(holder.token)
        take_back(pid, holder, actor, socket.assigns.hold)

        socket
        |> update(:hold, &%{&1 | holder: holder, mine?: false})
        |> adopt_from(holder)
    end
  end

  # THE SAME ADMIN TAKES THEIR OWN HOLD BACK, SILENTLY: a reload, or a page that came back after the
  # server restarted, finds the record held by this admin's own older page. That page is asked to
  # let go (`:kind_hold_yield`) and answers `:kind_hold_yielded` once it has; this page then claims
  # it and edits on from the older page's document. A page that let go stays watching until its
  # admin presses "Edit here", so two tabs never pass the hold back and forth.
  defp take_back(pid, %{actor_id: id}, %{id: id}, %{yielded?: false}),
    do: send(pid, {:kind_hold_yield, self()})

  defp take_back(_pid, _holder, _actor, _hold), do: :ok

  # TAKING OVER STARTS FROM WHAT THE HOLDER LEFT: its session's document becomes this one's.
  defp adopt_from(socket, %{token: token}) do
    with {:ok, %{document: document}} <- DocumentSession.fetch(token),
         {:ok, session} <- DocumentSession.adopt(socket.assigns.session.token, document) do
      put_session(socket, session)
    else
      _gone -> socket
    end
  end

  defp adopt_from(socket, nil), do: socket

  # THE HOLDER GOES IDLE AFTER THE KIND'S `hold_idle`: each change starts the clock again.
  defp idle_soon(%{assigns: %{hold: %{single?: true, mine?: true}, session: session}} = socket) do
    ref = make_ref()
    Process.send_after(self(), {:kind_hold_idle, ref}, Info.editor_hold_idle!(session.kind))
    update(socket, :hold, &%{&1 | idle: ref})
  end

  defp idle_soon(socket), do: socket

  # Everyone with the record open meets on one presence topic, whichever session each one has.
  defp record(session), do: "#{session.section}:#{session.resource_id}"

  defp refuse(socket, :forbidden) do
    socket
    |> put_flash(:error, gettext("You do not have permission to open this editor."))
    |> redirect(to: "/admin/dashboard")
  end

  defp refuse(socket, reason) do
    socket
    |> put_flash(:error, refusal(reason))
    |> redirect(to: "/admin/dashboard")
  end

  defp refusal(:unknown), do: gettext("There is no editor at that address.")
  defp refusal(:no_canvas), do: gettext("This editor's canvas is not installed.")
  defp refusal(:not_found), do: gettext("That could not be opened — it may have been deleted.")
  defp refusal(reason) when is_binary(reason), do: reason
  defp refusal(_reason), do: gettext("That could not be opened.")

  defp first_tab([%{key: key} | _rest]), do: key
  defp first_tab([]), do: nil

  defp put_session(socket, session) do
    scene = scene(socket, session)

    socket
    |> assign(:scene, scene)
    |> assign(:session, session)
    |> assign(:editors, editors(socket, session))
    |> assign(:findings, findings(socket, session, scene))
    |> keep()
    |> assign(:code, code(socket, session))
  end

  # What the canvas draws from, worked out again only when the document changed.
  defp scene(%{assigns: %{session: %{document: document}, scene: scene}}, %{document: document}),
    do: scene

  defp scene(%{assigns: %{kind_host: %{canvas: canvas}}}, session) do
    case function_exported?(canvas, :scene, 2) do
      true -> canvas.scene(session.document, session.kind)
      false -> nil
    end
  end

  defp code(socket, %{view: :code, kind: kind} = session),
    do:
      kind
      |> Info.editor_document!()
      |> apply(:code, [plain(session), session_ctx(socket, session)])

  defp code(_socket, _session), do: nil

  defp session_ctx(socket, session),
    do: ctx(socket.assigns[:current_user], %{"id" => session.resource_id}, session.token)

  # What is wrong: the kind's own problems, then what the canvas could not draw (an edge with an
  # end that has no box, `MishkaCmsBuilder.Graph.Scene.problems/2`).
  defp findings(socket, %{kind: kind} = session, scene) do
    problems =
      kind
      |> Info.editor_document!()
      |> apply(:problems, [plain(session), session_ctx(socket, session)])

    KindParts.findings(kind, problems ++ drawn_problems(scene, session.document))
  end

  defp drawn_problems(%Scene{} = scene, %Graph{} = graph), do: Scene.problems(scene, graph)
  defp drawn_problems(_scene, _document), do: []

  defp editors(socket, session) do
    case connected?(socket) do
      true -> Presence.others(record(session), socket.assigns[:current_user])
      false -> []
    end
  end

  @doc false
  def handle_params(params, uri, socket) do
    first? = is_nil(socket.assigns.kind_host.path)

    next =
      socket
      |> update(:kind_host, &%{&1 | path: URI.parse(uri).path})
      |> viewed(params)
      |> selected(params, first?)

    {:halt, next}
  end

  defp viewed(%{assigns: %{session: session}} = socket, params) do
    view = DocumentSession.view(session.kind, params["view"])

    case {connected?(socket), view == session.view} do
      {true, false} -> stored(socket, DocumentSession.set_view(session.token, view))
      {false, false} -> assign(socket, :session, %{session | view: view})
      _same -> socket
    end
  end

  # An address that names what is chosen opens the rail tab for it, on the page's first load as
  # when the address changes.
  defp selected(%{assigns: %{session: session}} = socket, params, first?) do
    selection = from_address(session.kind, params)

    chosen =
      case {connected?(socket), selection == session.selection} do
        {true, false} ->
          stored(socket, DocumentSession.select(session.token, selection, :address))

        {false, false} ->
          assign(socket, :session, %{session | selection: valid(session, selection)})

        _same ->
          socket
      end

    case first? or selection != session.selection do
      true -> rail_for(chosen, chosen.assigns.session.selection)
      false -> chosen
    end
  end

  defp valid(_session, nil), do: nil

  defp valid(%{document_module: module, document: document}, {_type, id} = selection) do
    case module.selection(document, id) do
      ^selection -> selection
      _other -> nil
    end
  end

  # What is chosen, read from the address under the kind's own names for it.
  defp from_address(kind, params) do
    names = Info.editor_selection_params!(kind)

    Enum.find_value([:node, :container, :edge], fn type ->
      case params[names[type]] do
        id when is_binary(id) and id != "" -> {type, id}
        _none -> nil
      end
    end)
  end

  @doc false
  def handle_event("select", %{"type" => type, "id" => id}, socket) when type in @selectable,
    do: select(socket, {String.to_existing_atom(type), id})

  def handle_event("select", _params, socket), do: select(socket, nil)

  def handle_event("set_view", %{"view" => view}, socket) do
    next =
      socket
      |> stored(DocumentSession.set_view(socket.assigns.session.token, view))
      |> patched()

    {:halt, next}
  end

  def handle_event("set_rail_tab", %{"tab" => tab}, socket),
    do: {:halt, update(socket, :rail, &%{&1 | tab: tab, hidden?: false})}

  def handle_event("toggle_rail", _params, socket),
    do: {:halt, update(socket, :rail, &%{&1 | hidden?: not &1.hidden?})}

  def handle_event("resize", %{"value" => value}, socket) when is_integer(value),
    do: {:halt, update(socket, :rail, &%{&1 | width: value |> max(260) |> min(560)})}

  def handle_event("toggle_command", _params, socket),
    do: {:halt, update(socket, :command_open, &(not &1))}

  def handle_event("command_query", %{"value" => value}, socket),
    do: {:halt, assign(socket, :command_query, value)}

  def handle_event("shortcut", %{"key" => "command"}, socket),
    do: {:halt, assign(socket, :command_open, true)}

  def handle_event("shortcut", %{"key" => "escape"}, socket),
    do: {:halt, assign(socket, command_open: false, window: nil)}

  def handle_event("shortcut", %{"key" => key}, socket) when key in ~w(undo redo),
    do: step(socket, key)

  def handle_event("shortcut", %{"key" => "delete"}, socket),
    do: canvas_event(socket, "remove", %{})

  def handle_event("shortcut", %{"key" => "fit"}, socket),
    do: {:halt, press(socket, %{run: :fit})}

  def handle_event("shortcut", _params, socket), do: {:halt, socket}

  def handle_event(direction, _params, socket) when direction in ~w(undo redo),
    do: step(assign(socket, :command_open, false), direction)

  def handle_event("view_" <> view, _params, socket),
    do: handle_event("set_view", %{"view" => view}, assign(socket, :command_open, false))

  def handle_event("kind_action", %{"key" => key}, socket) do
    %{toolbar: toolbar, topbar: topbar} = socket.assigns.kind_host

    case Enum.find(toolbar ++ topbar, &(&1.key == key)) do
      nil -> {:halt, socket}
      action -> {:halt, press(socket, action)}
    end
  end

  def handle_event("close_window", _params, socket), do: {:halt, assign(socket, :window, nil)}

  def handle_event("claim_hold", _params, socket),
    do: {:halt, socket |> update(:hold, &%{&1 | yielded?: false}) |> claim()}

  def handle_event("palette_tab", %{"tab" => tab}, socket),
    do: {:halt, assign(socket, :palette_tab, tab)}

  def handle_event("palette_query", %{"value" => value}, socket),
    do: {:halt, assign(socket, :palette_query, value)}

  # PICK AND DROP: a press on a library entry picks it, a press on a container puts it there, and
  # a second press on the entry puts it down again. Dragging it onto a container does both at once.
  def handle_event("pick_entry", %{"key" => key}, socket),
    do: {:halt, update(socket, :picked, &if(&1 == key, do: nil, else: key))}

  def handle_event("graph_place_picked", %{"container" => container}, socket),
    do: {:halt, socket |> add(socket.assigns.picked, container) |> assign(:picked, nil)}

  def handle_event("graph_drop", %{"entry" => key} = params, socket),
    do: {:halt, add(socket, key, Map.delete(params, "entry"))}

  def handle_event("add_entry", %{"key" => key}, socket), do: {:halt, add(socket, key, nil)}

  def handle_event("graph_zoom", %{"step" => step}, socket),
    do: {:halt, zoomed(socket, String.to_integer(step))}

  def handle_event("graph_zoom", %{"zoom" => zoom}, socket) when is_integer(zoom),
    do: {:halt, stored(socket, DocumentSession.set_zoom(socket.assigns.session.token, zoom))}

  def handle_event("graph_fit", _params, socket), do: {:halt, press(socket, %{run: :fit})}

  def handle_event("open_sheet", %{"tab" => tab}, socket),
    do: {:halt, assign(socket, :sheet, tab)}

  def handle_event("close_sheet", _params, socket), do: {:halt, assign(socket, :sheet, nil)}

  def handle_event("toggle_code", _params, socket),
    do: {:halt, update(socket, :code_drawer?, &(not &1))}

  def handle_event("tree_select", %{"type" => type, "id" => id}, socket)
      when type in @selectable,
      do: select(socket, {String.to_existing_atom(type), id})

  def handle_event("tree_filter", %{"value" => value}, socket),
    do: {:halt, update(socket, :tree, &%{&1 | filter: value})}

  def handle_event("tree_toggle", %{"id" => id}, socket),
    do: {:halt, update(socket, :tree, &%{&1 | collapsed: toggled(&1.collapsed, id)})}

  def handle_event("ctx", %{"action" => action} = params, socket) do
    case Enum.find(socket.assigns.kind_host.context_actions, &(&1.key == action)) do
      %{run: {module, function}} -> {:halt, context_run(socket, module, function, params)}
      %{} -> canvas_event(socket, "ctx", params)
      nil -> {:halt, socket}
    end
  end

  def handle_event(event, _params, socket) when event in @later, do: {:halt, socket}

  def handle_event(event, params, socket) do
    case Enum.find(socket.assigns.kind_host.commands, &(&1.key == event)) do
      %{run: {module, function}} ->
        apply(module, function, [host_ctx(socket)])
        {:halt, assign(socket, :command_open, false)}

      _none ->
        canvas_event(socket, event, params)
    end
  end

  # An event the canvas type's own markup or hook pushed (`MishkaCmsBuilderWeb.Canvas.event/5`),
  # answered: the canvas's own reply, or whether its change was made.
  defp canvas_event(%{assigns: %{kind_host: %{canvas: canvas}}} = socket, event, params) do
    %{session: session, scene: scene} = socket.assigns

    case function_exported?(canvas, :event, 5) &&
           canvas.event(event, params, session, scene, session_ctx(socket, session)) do
      outcome when outcome in [false, :unhandled] ->
        {:halt, socket}

      {:reply, reply} ->
        {:halt, reply, socket}

      outcome ->
        {made?, next} = made(socket, outcome)
        {:halt, %{ok: made?}, next}
    end
  end

  # A plugin's context action, called with what was pressed: `{type, id}`, or `nil` on the bare
  # canvas, the document as plain maps and the kind's ctx.
  defp context_run(socket, module, function, params) do
    session = socket.assigns.session

    answer =
      apply(module, function, [
        %{
          target: target(params),
          document: plain(session),
          ctx: session_ctx(socket, session)
        }
      ])

    outcome(socket, context_outcome(answer))
  end

  defp target(%{"type" => type, "id" => id}) when type in @selectable,
    do: {String.to_existing_atom(type), id}

  defp target(_params), do: nil

  defp context_outcome({:ops, ops, label}) when is_list(ops), do: {:apply_all, ops, label}
  defp context_outcome({:window, module}), do: {:window, module}
  defp context_outcome({:error, reason}), do: {:error, reason}
  defp context_outcome(_ok), do: :none

  defp toggled(ids, id) do
    case id in ids do
      true -> List.delete(ids, id)
      false -> [id | ids]
    end
  end

  # A library entry, made into a node by the kind's `new_node/3`, put where the canvas says; or
  # the ops it answers instead, for an entry that sets something the document holds.
  defp add(socket, key, target) do
    %{kind_host: %{kind: kind, canvas: canvas, palette: palette}, session: session} =
      socket.assigns

    with %{config: entry} <- find_entry(palette, key),
         {:ok, node} <-
           kind
           |> Info.editor_document!()
           |> apply(:new_node, [entry, plain(session), session_ctx(socket, session)]) do
      outcome(socket, canvas.run({:add, node, target}, session))
    else
      {:ops, ops, label} -> outcome(socket, {:apply_all, ops, label})
      {:error, reason} -> put_flash(socket, :error, refused(reason))
      _none -> socket
    end
  end

  defp find_entry(palette, key),
    do:
      Enum.find_value(palette, fn {_tab, _label, entries} ->
        Enum.find(entries, &(&1.key == key))
      end)

  defp step(%{assigns: %{hold: %{mine?: false}}} = socket, _direction),
    do: {:halt, watching(socket)}

  defp step(socket, "undo"),
    do: {:halt, stored(socket, DocumentSession.undo(socket.assigns.session.token))}

  defp step(socket, "redo"),
    do: {:halt, stored(socket, DocumentSession.redo(socket.assigns.session.token))}

  # WHAT A BUTTON DOES. The zoom and the windows are the host's; what touches the document is the
  # canvas type's (`MishkaCmsBuilderWeb.Canvas.run/2`); a button a plugin added to the toolbar
  # announces `builder:canvas:toolbar:invoked`, and the plugin does its work through the token.
  defp press(socket, %{run: :toggle_overlay}),
    do: update(socket, :overlay, &Map.put(&1, :shown?, not Map.get(&1, :shown?, true)))

  defp press(socket, %{run: :zoom_in}), do: zoomed(socket, 1)
  defp press(socket, %{run: :zoom_out}), do: zoomed(socket, -1)

  defp press(socket, %{run: {kind, module}}) when kind in [:window, :drawer],
    do: assign(socket, :window, %{module: module, as: kind})

  defp press(socket, %{run: nil} = action) do
    Events.toolbar_invoked(%{
      action: action.key,
      node_id: selected_id(socket.assigns.session.selection),
      token: socket.assigns.session.token
    })

    socket
  end

  defp press(socket, %{run: run}) do
    %{kind_host: %{canvas: canvas}, session: session} = socket.assigns

    case function_exported?(canvas, :run, 2) && canvas.run(run, session) do
      false -> socket
      outcome -> outcome(socket, outcome)
    end
  end

  # WHAT A CANVAS TYPE ANSWERS, made: one op or a run of them through the session's funnel, an
  # event for its hook, a refusal said in a flash, or nothing.
  defp outcome(socket, outcome) do
    {_made?, next} = made(socket, outcome)
    next
  end

  # The outcome made, and whether it was: an op refused, an error or a page that only watches is not.
  defp made(%{assigns: %{hold: %{mine?: false}}} = socket, {:apply, _params}),
    do: {false, watching(socket)}

  defp made(%{assigns: %{hold: %{mine?: false}}} = socket, {:apply_all, _list, _label}),
    do: {false, watching(socket)}

  defp made(socket, {:apply, params}),
    do:
      funnelled(
        socket,
        DocumentSession.apply_op(socket.assigns.session.token, params, op_opts(socket))
      )

  defp made(socket, {:apply_all, list, label}),
    do:
      funnelled(
        socket,
        DocumentSession.apply_ops(socket.assigns.session.token, list, label, op_opts(socket))
      )

  defp made(socket, {:push, event, payload}), do: {true, push_event(socket, event, payload)}

  defp made(socket, {:window, module}), do: made(socket, {:window, module, %{}})

  defp made(socket, {:all, outcomes}) do
    Enum.reduce_while(outcomes, {true, socket}, fn outcome, {true, acc} ->
      case made(acc, outcome) do
        {true, next} -> {:cont, {true, next}}
        {false, next} -> {:halt, {false, next}}
      end
    end)
  end

  defp made(socket, {:window, module, params}),
    do: {true, assign(socket, :window, %{module: module, as: :window, params: params})}

  defp made(socket, {:error, reason}), do: {false, put_flash(socket, :error, refused(reason))}
  defp made(socket, :none), do: {true, socket}

  defp funnelled(socket, result), do: {match?({:ok, _session}, result), applied(socket, result)}

  defp watching(
         %{assigns: %{hold: %{holder: %{actor_id: id}}, current_user: %{id: id}}} = socket
       ),
       do:
         put_flash(
           socket,
           :error,
           gettext("You are editing this in another tab. Press Edit here to edit it in this one.")
         )

  defp watching(socket),
    do: put_flash(socket, :error, gettext("Someone else is editing this. You are watching."))

  @doc false
  def applied(socket, {:ok, session}) do
    before = socket.assigns.session.selection
    next = socket |> put_session(session) |> idle_soon()

    case session.selection == before do
      true -> next
      false -> next |> rail_for(session.selection) |> patched()
    end
  end

  def applied(socket, {:error, reason}), do: put_flash(socket, :error, refused(reason))

  defp refused(reason) when is_binary(reason), do: reason
  defp refused(_reason), do: gettext("That change could not be made.")

  defp op_opts(socket),
    do: [
      actor: socket.assigns[:current_user],
      params: %{"id" => socket.assigns.session.resource_id}
    ]

  defp selected_id({_type, id}), do: id
  defp selected_id(nil), do: nil

  # What a plugin's command is called with: who pressed it, and the session it acts through.
  defp host_ctx(socket) do
    session = socket.assigns.session

    %{
      actor: socket.assigns[:current_user],
      site_id: session.site_id,
      id: session.resource_id,
      section: session.section,
      token: session.token,
      selection: session.selection
    }
  end

  defp select(socket, selection) do
    next =
      socket
      |> stored(DocumentSession.select(socket.assigns.session.token, selection, :canvas))
      |> rail_for(selection)
      |> patched()

    {:halt, next}
  end

  # Choosing a node, a container or an edge opens the rail tab that names that selection, as a
  # change that chooses one does (a node a library entry added).
  defp rail_for(socket, {type, _id}) do
    case Enum.find(socket.assigns.kind_host.rails, &(&1.config[:selection] == type)) do
      nil -> socket
      tab -> update(socket, :rail, &%{&1 | tab: tab.key, hidden?: false})
    end
  end

  defp rail_for(socket, nil), do: socket

  defp stored(socket, {:ok, session}), do: put_session(socket, session)
  defp stored(socket, _gone), do: socket

  # The address follows the session: the view, and what is selected.
  defp patched(%{assigns: %{session: session, kind_host: %{path: path}}} = socket) do
    query =
      %{"view" => Atom.to_string(session.view)}
      |> Map.merge(selection_query(session.kind, session.selection))

    socket
    |> kept_notices()
    |> push_patch(to: path <> "?" <> URI.encode_query(query), replace: true)
  end

  # A patch from the server keeps only the notices said in the same event, so every notice on
  # the page is said again: a refusal still shows after the card it was about is chosen.
  defp kept_notices(%{assigns: %{flash: flash}} = socket),
    do: Enum.reduce(flash, socket, fn {kind, message}, acc -> put_flash(acc, kind, message) end)

  defp selection_query(kind, {type, id}),
    do: %{Info.editor_selection_params!(kind)[type] => id}

  defp selection_query(_kind, nil), do: %{}

  @doc false
  def handle_info(
        {:builder_session, token, _message},
        %{assigns: %{session: %{token: token}}} = socket
      ) do
    case DocumentSession.fetch(token) do
      {:ok, session} -> {:halt, put_session(socket, session)}
      :error -> {:halt, socket}
    end
  end

  # A WATCHER SEES THE HOLDER'S CHANGES AS THEY ARE MADE: its own session takes the holder's
  # document, so taking over later starts from it.
  def handle_info(
        {:builder_session, token, _message},
        %{assigns: %{hold: %{holder: %{token: token}}}} = socket
      ),
      do: {:halt, adopt_from(socket, socket.assigns.hold.holder)}

  def handle_info(
        {:builder_hold, %{holder_id: nil}},
        %{assigns: %{hold: %{mine?: false}}} = socket
      ),
      do: {:halt, claim(socket)}

  # Someone claimed it: a watcher follows the new holder, whose page and session may be new.
  def handle_info(
        {:builder_hold, %{reason: :claimed}},
        %{assigns: %{hold: %{mine?: false}}} = socket
      ),
      do: {:halt, claim(socket)}

  def handle_info({:builder_hold, _summary}, socket), do: {:halt, socket}

  # This admin's newer page asks for the hold: the last change is written, the hold let go without
  # a word to the others, and the newer page told, which claims it and says so to everyone.
  def handle_info({:kind_hold_yield, to}, %{assigns: %{hold: %{mine?: true}}} = socket) do
    %{session: session} = socket.assigns

    if session.dirty?,
      do: Keeper.keep(session.token, writer(socket), @keep_patience, DocumentSession)

    Hold.yield(session.section, session.resource_id)
    send(to, :kind_hold_yielded)

    {:halt, update(socket, :hold, &%{&1 | mine?: false, idle: nil, yielded?: true})}
  end

  def handle_info({:kind_hold_yield, _to}, socket), do: {:halt, socket}

  def handle_info(:kind_hold_yielded, %{assigns: %{hold: %{mine?: false}}} = socket),
    do: {:halt, claim(socket)}

  def handle_info(:kind_hold_yielded, socket), do: {:halt, socket}

  def handle_info(
        {:DOWN, _ref, :process, _pid, _reason},
        %{assigns: %{hold: %{mine?: false}}} = socket
      ),
      do: {:halt, claim(socket)}

  def handle_info({:kind_hold_idle, ref}, %{assigns: %{hold: %{idle: ref, mine?: true}}} = socket) do
    %{session: session} = socket.assigns

    Hold.release(
      session.section,
      session.resource_id,
      session.actor_id,
      :expired,
      session.site_id
    )

    {:halt, update(socket, :hold, &%{&1 | mine?: false, idle: nil})}
  end

  def handle_info(%Phoenix.Socket.Broadcast{event: "presence_diff"}, socket),
    do: {:halt, assign(socket, :editors, editors(socket, socket.assigns.session))}

  def handle_info({:kind_flash, kind, message}, socket),
    do: {:halt, put_flash(socket, kind, message)}

  def handle_info(:kind_close_window, socket), do: {:halt, assign(socket, :window, nil)}

  def handle_info({:kind_overlay, :opened}, socket), do: {:halt, overlaid(socket, :opened)}

  def handle_info(message, socket), do: {:halt, overlaid(socket, message)}

  # A message the host does not know, handed to the kind's `overlay/3`.
  defp overlaid(
         %{assigns: %{session: %{kind: kind} = session, overlay: overlay}} = socket,
         message
       ) do
    document = Info.editor_document!(kind)

    with true <- function_exported?(document, :overlay, 3),
         {:ok, next} <- document.overlay(message, overlay, session_ctx(socket, session)) do
      assign(socket, :overlay, Map.put(next, :shown?, Map.get(overlay, :shown?, true)))
    else
      _ignored -> socket
    end
  end

  @doc "Announces `builder:session:after_close` when the page goes."
  @spec terminate(term(), Phoenix.LiveView.Socket.t()) :: :ok
  def terminate(_reason, %{assigns: %{session: session}} = socket) do
    if session.dirty? and mine?(socket),
      do: Keeper.keep(session.token, writer(socket), @keep_patience, DocumentSession)

    Hold.release(
      session.section,
      session.resource_id,
      session.actor_id,
      :released,
      session.site_id
    )

    Events.session_closed(session)
    :ok
  end

  defp mine?(%{assigns: %{hold: %{mine?: mine?}}}), do: mine?

  # AUTOSAVE, ONE WRITE AT A TIME. Each change the session stores starts a save through
  # `MishkaCmsBuilder.EditorSession.Keeper` when none is running; Keeper writes only what the last
  # write did not carry, and `handle_async` starts the next one when changes came in meanwhile.
  # A watcher never writes, and a `:staged` kind saves when its own button says so.
  defp keep(%{assigns: %{keeping?: true}} = socket), do: socket
  defp keep(%{assigns: %{session: %{dirty?: false}}} = socket), do: socket
  defp keep(%{assigns: %{hold: %{mine?: false}}} = socket), do: socket

  defp keep(%{assigns: %{session: session}} = socket) do
    case connected?(socket) and Info.editor_autosave!(session.kind) == :each_change do
      true ->
        write = writer(socket)
        token = session.token

        socket
        |> assign(:keeping?, true)
        |> start_async(:kind_keep, fn -> Keeper.keep(token, write, :infinity, DocumentSession) end)

      false ->
        socket
    end
  end

  # What a save writes: the kind's `save/2` with the document as plain data.
  defp writer(socket) do
    %{session: %{kind: kind} = session} = socket.assigns
    ctx = session_ctx(socket, session)
    document = Info.editor_document!(kind)

    fn stored -> document.save(plain(stored), %{ctx | token: stored.token}) end
  end

  # EVERY KIND CALLBACK GETS THE DOCUMENT AS PLAIN DATA, the shape its `load/1` answered, never the
  # canvas type's own structs (`MishkaCmsCore.Builder.Kind.Document`).
  defp plain(%{document_module: module, document: document}), do: module.dump(document)

  @doc false
  def handle_async(:kind_keep, {:ok, {:ok, _saved, session}}, socket),
    do: {:halt, socket |> assign(keeping?: false, save_error: nil) |> put_session(session)}

  def handle_async(:kind_keep, {:ok, {:clean, _session}}, socket),
    do: {:halt, assign(socket, :keeping?, false)}

  def handle_async(:kind_keep, {:ok, {:error, reason}}, socket) when is_binary(reason),
    do: {:halt, assign(socket, keeping?: false, save_error: reason)}

  def handle_async(:kind_keep, _failed, socket),
    do:
      {:halt,
       assign(socket, keeping?: false, save_error: gettext("The last change could not be saved."))}

  def handle_async(_name, _result, socket), do: {:cont, socket}

  @doc "The page: see `MishkaCmsBuilderWeb.Live.KindChrome`."
  def render(assigns), do: KindChrome.page(assigns)

  defp zoomed(%{assigns: %{session: session}} = socket, direction) do
    step = Info.graph_zoom!(session.kind)[:step]
    stored(socket, DocumentSession.set_zoom(session.token, session.zoom + direction * step))
  end
end
