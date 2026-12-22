# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.LibraryKind.Document do
  @moduledoc """
  Test document: the graph demo's, with a second library tab, Triggers, whose entries are a
  form, a timer and "Mark it urgent", which is made at once when pressed (`pick: false`), and an
  Inspector tab for nothing chosen. A third library tab, Notes, draws its own body.
  """
  @behaviour MishkaCmsCore.Builder.Kind.Document

  use Phoenix.Component

  alias MishkaCmsBuilder.Dev.GraphDemo

  @impl true
  defdelegate load(ctx), to: GraphDemo.Document

  @impl true
  defdelegate save(document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate check(op, document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate problems(document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate new_node(entry, document, ctx), to: GraphDemo.Document

  @doc "The Inspector's tab while nothing is chosen."
  def empty(assigns) do
    ~H"""
    <p id="library-kind-body">the open tab</p>
    """
  end

  @doc "What the Inspector's head says of a chosen node; the tab's own head for anything else."
  @spec head(map()) :: map() | nil
  def head(%{session: %{selection: {:node, id}}}),
    do: %{svg: "M4 12h16", tile: "rgb(1,2,3)", ink: "rgb(4,5,6)", line: "Fetches · #{id}"}

  def head(_nothing_chosen), do: nil

  @doc "The Notes tab's one entry, which draws the tab's body."
  @spec notes(map()) :: [map()]
  def notes(_ctx), do: [%{key: "body", render: MishkaCmsBuilder.Test.LibraryKind.Notes}]

  @doc "The Triggers tab's entries."
  @spec triggers(map()) :: [map()]
  def triggers(_ctx) do
    [
      %{type: "form", label: "A form is sent", icon: "form", line: "Form"},
      %{type: "timer", label: "On a timer", icon: "history", line: "Timer"},
      %{type: "urgent", label: "Mark it urgent", icon: "bolt", pick: false, drag_tip: "Press it."}
    ]
  end
end

defmodule MishkaCmsBuilder.Test.LibraryKind.Notes do
  @moduledoc """
  The body of the Notes tab: the chosen node's id, a button that names it in one undo step,
  off while the page may not change the document, and the library's search box under an id of its
  own, whose words it shows.
  """
  use Phoenix.LiveComponent

  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilderWeb.UIAdapters.Library

  @impl true
  def mount(socket), do: {:ok, assign(socket, :query, "")}

  @impl true
  def render(assigns) do
    ~H"""
    <div id="library-kind-notes">
      <Library.library_search id="library-kind-notes-search" query={@query} target={@myself} />
      <output>{@query}</output>
      <p>{inspect(@session.selection)}</p>
      <button type="button" phx-click="name" phx-target={@myself} disabled={not @editable?}>
        Name it
      </button>
    </div>
    """
  end

  @impl true
  def handle_event("filter", %{"search" => words}, socket),
    do: {:noreply, assign(socket, :query, words)}

  def handle_event("name", _params, %{assigns: %{session: session}} = socket) do
    {:node, id} = session.selection

    ops = [%{"kind" => "rename", "id" => id, "label" => "Noted"}]
    {:ok, _session} = DocumentSession.apply_ops(session.token, ops, "Named it")

    {:noreply, socket}
  end
end

defmodule MishkaCmsBuilder.Test.LibraryKind do
  @moduledoc """
  Test editor kind for the Library: the graph demo's steps in a Steps tab, and a Triggers tab
  (`MishkaCmsBuilder.Test.LibraryKind.Document.triggers/1`), a Notes tab that draws its own body
  (`MishkaCmsBuilder.Test.LibraryKind.Notes`), and the Inspector beside it.
  """
  use MishkaCmsCore.Builder.Kind

  alias MishkaCmsBuilder.Test.LibraryKind.Document

  editor do
    key "test.library"
    label "Library graph"
    canvas(:graph)
    persists(false)
    views([:canvas])
    document(Document)
  end

  palette do
    tab(:steps, label: "Steps", entries: {MishkaCmsBuilder.Dev.GraphDemo.Document, :entries})
    tab(:triggers, label: "Triggers", entries: {Document, :triggers})
    tab(:notes, label: "Notes", entries: {Document, :notes})
  end

  rail do
    tab(:record, label: "Workflow", icon: "sliders", render: {Document, :empty})
    tab(:step, label: "Step", icon: "box", selection: :node, render: {Document, :empty})
  end
end

defmodule MishkaCmsBuilder.Test.LibraryKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.LibraryKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [MishkaCmsBuilder.Test.LibraryKind]}}
end
