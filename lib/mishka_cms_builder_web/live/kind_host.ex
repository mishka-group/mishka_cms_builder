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
  alias MishkaCmsBuilderWeb.Live.Shell
  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Builder.Kind
  alias MishkaCmsCore.Builder.Kind.Info
  alias MishkaCmsCore.Layouts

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

    socket
    |> assign(:kind_host, %{kind: kind, canvas: canvas, loaded: loaded, path: nil})
    |> assign(:page_title, loaded.title)
    |> assign(:editors, [])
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

  defp put_session(socket, session) do
    socket
    |> assign(:session, session)
    |> assign(:editors, editors(socket, session))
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
      {true, false} -> stored(socket, DocumentSession.select(session.token, selection, :address))
      _same -> socket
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

  def handle_event(_event, _params, socket), do: {:halt, socket}

  defp select(socket, selection) do
    next =
      socket
      |> stored(DocumentSession.select(socket.assigns.session.token, selection, :canvas))
      |> patched()

    {:halt, next}
  end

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

  @doc "The page: the builder's top bar, the kind's document drawn by its canvas type, the views."
  def render(assigns) do
    ~H"""
    <Layouts.flash_group flash={@flash} />
    <div
      id="pb-root"
      data-kind={@session.section}
      class="flex h-screen flex-col overflow-hidden bg-[#f6f5f2] font-[Manrope,ui-sans-serif,system-ui,sans-serif] text-[#1b1a18] antialiased [&_button]:cursor-pointer [&_button:disabled]:cursor-not-allowed [[data-theme=dark]_&]:[filter:invert(0.92)_hue-rotate(180deg)]"
    >
      <Shell.top_bar>
        <Shell.back_link link={%{href: Map.get(@kind_host.loaded, :back, "/admin/dashboard")}} />
        <div class="min-w-0 flex-1">
          <nav
            :if={Map.get(@kind_host.loaded, :crumbs, []) != []}
            id="pb-kind-crumbs"
            class="flex items-center gap-1 truncate text-[11px] font-semibold text-[#7a776f]"
          >
            <span :for={{label, path} <- Map.get(@kind_host.loaded, :crumbs, [])} class="contents">
              <a href={path} class="hover:text-[#4f4bcc]">{label}</a><span>/</span>
            </span>
          </nav>
          <div class="flex items-center gap-2">
            <h1 id="pb-kind-title" class="truncate text-[14px] font-bold">
              {@kind_host.loaded.title}
            </h1>
            <Shell.saved_state
              dirty?={@session.dirty?}
              title={(@session.dirty? && gettext("Unsaved changes")) || gettext("Saved")}
            />
          </div>
        </div>
        <div
          :if={length(Info.editor_views!(@kind_host.kind)) > 1}
          id="pb-kind-views"
          role="tablist"
          class="flex flex-none rounded-[10px] bg-[#f2f1ec] p-0.5"
        >
          <button
            :for={view <- Info.editor_views!(@kind_host.kind)}
            type="button"
            role="tab"
            id={"pb-kind-view-#{view}"}
            data-testid={"kind-view-#{view}"}
            aria-selected={to_string(view == @session.view)}
            phx-click="set_view"
            phx-value-view={view}
            class={[
              "rounded-[8px] px-3 py-1 text-[12px] font-semibold",
              (view == @session.view && "bg-white text-[#23221e] shadow-sm") || "text-[#6d6a63]"
            ]}
          >
            {view_label(view)}
          </button>
        </div>
        <Shell.avatars current_user={@current_user} editors={@editors} />
      </Shell.top_bar>

      <div data-role="pb-body" class="flex min-h-0 flex-1">
        <main id="pb-kind-center" class="flex min-w-0 flex-1 flex-col">
          <.drawn
            :if={@session.view == :canvas}
            part={{@kind_host.canvas, :canvas}}
            session={@session}
            kind={@kind_host.kind}
          />
          <.drawn
            :if={@session.view == :outline}
            part={{@kind_host.canvas, :outline}}
            session={@session}
            kind={@kind_host.kind}
          />
        </main>
      </div>
    </div>
    """
  end

  # The canvas type's component for the view, handed the session and the kind.
  defp drawn(%{part: {module, function}} = assigns),
    do: apply(module, function, [Map.delete(assigns, :part)])

  defp view_label(:canvas), do: gettext("Canvas")
  defp view_label(:outline), do: gettext("Outline")
  defp view_label(:code), do: gettext("Code")
end
