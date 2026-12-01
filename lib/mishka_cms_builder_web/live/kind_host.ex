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
  (`?node=<id>`, `?container=<id>` or `?edge=<id>`): both are read in `handle_params` and patched
  when they change, so a reload or a shared link opens where it was.

  ## Opening

  The kind is read with `MishkaCmsCore.Builder.Kind.fetch/1` and opened only for whom
  `MishkaCmsCore.Builder.Kind.allowed?/2` lets in; `MishkaCmsBuilderWeb.SidebarMenu` declares the
  builder page for every kind's permissions, so `MishkaCmsCore.Sidebar.PageGuard` lets them reach
  this check. Its `canvas` is looked up on `builder:canvases` (`MishkaCmsBuilderWeb.Canvas`); the
  kind's document module `load/1`s the record. The connected mount opens a
  `MishkaCmsBuilder.DocumentSession` over it, or resumes the one this admin already has open on
  the record, joins `MishkaCmsBuilder.Presence` on the record, so everyone who has it open sees
  each other, and announces `builder:session:after_open`.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  import Phoenix.LiveView

  alias MishkaCmsBuilder.DocumentSession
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
    end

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
      goto: Shell.goto_targets(actor)
    })
    |> assign(:page_title, loaded.title)
    |> assign(:editors, [])
    |> assign(:findings, [])
    |> assign(:rail, %{tab: first_tab(rails), hidden?: rails == [], width: 320})
    |> assign(:command_open, false)
    |> assign(:command_query, "")
    |> assign(:window, nil)
    |> assign(:picked, nil)
    |> assign(:palette_tab, nil)
    |> assign(:palette_query, "")
    |> put_session(session)
    |> attach_hook(:kind_host, :handle_params, &handle_params/3)
    |> attach_hook(:kind_host, :handle_event, &handle_event/3)
    |> attach_hook(:kind_host, :handle_info, &handle_info/2)
  end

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
    socket
    |> assign(:session, session)
    |> assign(:editors, editors(socket, session))
    |> assign(:findings, findings(socket, session))
    |> assign(:code, code(socket, session))
  end

  defp code(socket, %{view: :code, kind: kind, document: document} = session),
    do: kind |> Info.editor_document!() |> apply(:code, [document, session_ctx(socket, session)])

  defp code(_socket, _session), do: nil

  defp session_ctx(socket, session),
    do: ctx(socket.assigns[:current_user], %{"id" => session.resource_id}, session.token)

  defp findings(socket, %{kind: kind, document: document} = session) do
    problems =
      kind
      |> Info.editor_document!()
      |> apply(:problems, [document, session_ctx(socket, session)])

    KindParts.findings(kind, problems)
  end

  defp editors(socket, session) do
    case connected?(socket) do
      true -> Presence.others(record(session), socket.assigns[:current_user])
      false -> []
    end
  end

  @doc false
  def handle_params(params, uri, socket) do
    next =
      socket
      |> update(:kind_host, &%{&1 | path: URI.parse(uri).path})
      |> viewed(params)
      |> selected(params)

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

  defp selected(%{assigns: %{session: session}} = socket, params) do
    selection = from_address(params)

    case {connected?(socket), selection == session.selection} do
      {true, false} ->
        stored(socket, DocumentSession.select(session.token, selection, :address))

      {false, false} ->
        assign(socket, :session, %{session | selection: valid(session, selection)})

      _same ->
        socket
    end
  end

  defp valid(_session, nil), do: nil

  defp valid(%{document_module: module, document: document}, {_type, id} = selection) do
    case module.selection(document, id) do
      ^selection -> selection
      _other -> nil
    end
  end

  defp from_address(params) do
    Enum.find_value(@selectable, fn type ->
      case params[type] do
        id when is_binary(id) and id != "" -> {String.to_existing_atom(type), id}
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
    do: {:halt, canvas_event(socket, "remove", %{})}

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

  def handle_event("graph_drop", %{"entry" => key, "container" => container}, socket),
    do: {:halt, add(socket, key, container)}

  def handle_event("add_entry", %{"key" => key}, socket), do: {:halt, add(socket, key, nil)}

  def handle_event("graph_zoom", %{"step" => step}, socket),
    do: {:halt, zoomed(socket, String.to_integer(step))}

  def handle_event("graph_zoom", %{"zoom" => zoom}, socket) when is_integer(zoom),
    do: {:halt, stored(socket, DocumentSession.set_zoom(socket.assigns.session.token, zoom))}

  def handle_event("graph_fit", _params, socket), do: {:halt, press(socket, %{run: :fit})}

  def handle_event(event, params, socket) do
    case Enum.find(socket.assigns.kind_host.commands, &(&1.key == event)) do
      %{run: {module, function}} ->
        apply(module, function, [host_ctx(socket)])
        {:halt, assign(socket, :command_open, false)}

      _none ->
        {:halt, canvas_event(socket, event, params)}
    end
  end

  # An event the canvas type's own markup or hook pushed (`MishkaCmsBuilderWeb.Canvas.handle_event/3`).
  defp canvas_event(%{assigns: %{kind_host: %{canvas: canvas}}} = socket, event, params) do
    case function_exported?(canvas, :event, 3) &&
           canvas.event(event, params, socket.assigns.session) do
      outcome when outcome in [false, :unhandled] -> socket
      outcome -> outcome(socket, outcome)
    end
  end

  # A library entry, made into a node by the kind's `new_node/3`, put where the canvas says.
  defp add(socket, key, target) do
    %{kind_host: %{kind: kind, canvas: canvas, palette: palette}, session: session} =
      socket.assigns

    with %{config: entry} <- find_entry(palette, key),
         {:ok, node} <-
           kind
           |> Info.editor_document!()
           |> apply(:new_node, [entry, session.document, session_ctx(socket, session)]) do
      outcome(socket, canvas.run({:add, node, target}, session))
    else
      {:error, reason} -> put_flash(socket, :error, refused(reason))
      _none -> socket
    end
  end

  defp find_entry(palette, key),
    do:
      Enum.find_value(palette, fn {_tab, _label, entries} ->
        Enum.find(entries, &(&1.key == key))
      end)

  defp step(socket, "undo"),
    do: {:halt, stored(socket, DocumentSession.undo(socket.assigns.session.token))}

  defp step(socket, "redo"),
    do: {:halt, stored(socket, DocumentSession.redo(socket.assigns.session.token))}

  # WHAT A BUTTON DOES. The zoom and the windows are the host's; what touches the document is the
  # canvas type's (`MishkaCmsBuilderWeb.Canvas.run/2`); a button a plugin added to the toolbar
  # announces `builder:canvas:toolbar:invoked`, and the plugin does its work through the token.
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
  defp outcome(socket, {:apply, params}),
    do:
      applied(
        socket,
        DocumentSession.apply_op(socket.assigns.session.token, params, op_opts(socket))
      )

  defp outcome(socket, {:apply_all, list, label}),
    do:
      applied(
        socket,
        DocumentSession.apply_ops(socket.assigns.session.token, list, label, op_opts(socket))
      )

  defp outcome(socket, {:push, event, payload}), do: push_event(socket, event, payload)
  defp outcome(socket, {:error, reason}), do: put_flash(socket, :error, refused(reason))
  defp outcome(socket, :none), do: socket

  @doc false
  def applied(socket, {:ok, session}) do
    before = socket.assigns.session.selection
    next = put_session(socket, session)

    case session.selection == before do
      true -> next
      false -> patched(next)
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

  # Choosing a node, a container or an edge opens the rail tab that names that selection.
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
      |> Map.merge(selection_query(session.selection))

    push_patch(socket, to: path <> "?" <> URI.encode_query(query), replace: true)
  end

  defp selection_query({type, id}), do: %{Atom.to_string(type) => id}
  defp selection_query(nil), do: %{}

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

  def handle_info(%Phoenix.Socket.Broadcast{event: "presence_diff"}, socket),
    do: {:halt, assign(socket, :editors, editors(socket, socket.assigns.session))}

  def handle_info(_message, socket), do: {:halt, socket}

  @doc "Announces `builder:session:after_close` when the page goes."
  @spec terminate(term(), Phoenix.LiveView.Socket.t()) :: :ok
  def terminate(_reason, %{assigns: %{session: session}}) do
    Events.session_closed(session)
    :ok
  end

  @doc "The page: see `MishkaCmsBuilderWeb.Live.KindChrome`."
  def render(assigns), do: KindChrome.page(assigns)

  defp zoomed(%{assigns: %{session: session}} = socket, direction) do
    step = Info.graph_zoom!(session.kind)[:step]
    stored(socket, DocumentSession.set_zoom(session.token, session.zoom + direction * step))
  end
end
