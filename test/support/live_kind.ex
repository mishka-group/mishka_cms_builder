# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.LiveKind.Document do
  @moduledoc """
  Test document: the graph demo's, with an overlay. It follows `topic/0`; a `{:mark, node_id}`
  heard there marks that node, and the first overlay is the `:opened` it was handed.
  """
  @behaviour MishkaCmsCore.Builder.Kind.Document

  use Phoenix.Component

  alias MishkaCmsBuilder.Dev.GraphDemo

  @doc "The topic the test broadcasts on."
  @spec topic() :: String.t()
  def topic, do: "test:live_kind"

  @impl true
  defdelegate load(ctx), to: GraphDemo.Document

  @impl true
  defdelegate save(document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate check(op, document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate problems(document, ctx), to: GraphDemo.Document

  @impl true
  def new_node(%{key: "name_fetch"}, _document, ctx) do
    id =
      case ctx.selection do
        {:node, chosen} -> chosen
        _none -> "fetch"
      end

    {:ops, [%{"kind" => "rename", "id" => id, "label" => "Named"}], "Named it"}
  end

  def new_node(entry, document, ctx), do: GraphDemo.Document.new_node(entry, document, ctx)

  @doc "The library: two sections, the first drawn as tiles with their own icon."
  def entries(_ctx) do
    [
      %{
        type: "http",
        label: "Fetch",
        section: "a",
        section_label: "Actions",
        tile: "#eee",
        ink: "#333",
        svg: "M4 4h16"
      },
      %{
        type: "mail",
        label: "Mail",
        section: "a",
        section_label: "Actions",
        tile: "#eee",
        ink: "#333",
        svg: "M4 4h16"
      },
      %{type: "log", label: "Log", section: "b", section_label: "Logic", icon: "list"},
      %{
        key: "name_fetch",
        label: "Name it",
        section: "b",
        section_label: "Logic",
        pick: false,
        drag_tip: "Press it to name the fetch."
      }
    ]
  end

  @impl true
  def topics(_ctx), do: [topic()]

  @impl true
  def overlay(:opened, overlay, _ctx), do: {:ok, Map.put(overlay, :opened?, true)}
  def overlay({:mark, id}, overlay, _ctx), do: {:ok, Map.put(overlay, :marked, id)}
  def overlay(_message, _overlay, _ctx), do: :ignore

  @doc """
  The node component: the label, and `marked` on the node the overlay marks while shown. It sets
  no DOM id, as a node component must not: it is drawn on the card and on the node's Layers row.
  """
  def node(assigns) do
    ~H"""
    <span
      data-live={@node.id}
      data-marked={to_string(marked?(@overlay, @node.id))}
      data-face-selected={to_string(@selected?)}
      data-face-tree={to_string(assigns[:tree?] == true)}
    >
      {@node.label}
    </span>
    """
  end

  defp marked?(%{shown?: true, marked: id}, id), do: true
  defp marked?(_overlay, _id), do: false

  @doc "The toolbar label, read from the overlay."
  def toggle_label(%{overlay: %{shown?: true}}), do: "Hide the run"
  def toggle_label(_state), do: "Show the run"

  @doc "A rail tab: who it was handed."
  def rail(assigns) do
    ~H"""
    <p id="live-rail-user">{@current_user && @current_user.id}</p>
    """
  end
end

defmodule MishkaCmsBuilder.Test.LiveKind do
  @moduledoc """
  Test editor kind: the graph demo with an overlay, a node component that draws it, a button that
  hides it, a rail tab, a library whose entries come in sections, as tiles with their own icon, and
  an address that names what is chosen in its own words (`?step=`, `?group=`).
  """
  use MishkaCmsCore.Builder.Kind

  editor do
    key "test.live"
    label "Live graph"
    canvas(:graph)
    views([:canvas, :outline])
    document(MishkaCmsBuilder.Test.LiveKind.Document)
    selection_params(node: "step", container: "group")
  end

  graph do
    node_component({MishkaCmsBuilder.Test.LiveKind.Document, :node})
    edge_colours(loop: "#e0a23a")
  end

  chrome do
    left_width(292)
    window(width: 620, radius: 20)
    narrow_notice("Open it on a wide screen.")
  end

  palette do
    tab(:steps, label: "Steps", entries: {MishkaCmsBuilder.Test.LiveKind.Document, :entries})
  end

  rail do
    tab(:who, label: "Who", render: {MishkaCmsBuilder.Test.LiveKind.Document, :rail})
  end

  topbar do
    action(:open, label: "Open", run: {:window, MishkaCmsBuilder.Test.LiveKind.Window})
  end

  toolbar do
    action(:run,
      label: {MishkaCmsBuilder.Test.LiveKind.Document, :toggle_label},
      run: :toggle_overlay
    )
  end
end

defmodule MishkaCmsBuilder.Test.LiveKind.Window do
  @moduledoc "A kind's window: one line."
  use Phoenix.LiveComponent

  @impl true
  def render(assigns), do: ~H"<p id={@id}>A window</p>"
end

defmodule MishkaCmsBuilder.Test.LiveKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.LiveKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [MishkaCmsBuilder.Test.LiveKind]}}

  def call(payload), do: {:reply, payload}
end
