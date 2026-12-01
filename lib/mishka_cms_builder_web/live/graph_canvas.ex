# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.GraphCanvas do
  @moduledoc """
  The builder's `graph` canvas type (`MishkaCmsBuilderWeb.Canvas`): it draws an editor kind's
  `MishkaCmsBuilder.Graph` in the middle of the builder page (`MishkaCmsBuilderWeb.Live.KindHost`),
  and edits it as `MishkaCmsBuilder.Document.Graph`.

  `canvas/1` is a dotted stage in the admin document (no iframe: a graph needs neither the site's
  CSS nor a viewport). Containers sit at inline `left`/`top`, sized by
  `MishkaCmsBuilder.Graph.Layout`; every edge is one path of a single `<svg>`, routed on the server
  by `MishkaCmsBuilder.Graph.Route`. The stage is scaled with CSS `zoom` through
  `--pb-graph-zoom`, so the scroll area shrinks and grows with it.

  Pressing a container's header or a node pushes `select` with its `type` and `id`; pressing the
  bare stage pushes `select` with nothing. A kind draws its own node, container body and edge label
  through the `graph` section's `node_component`, `container_component` and
  `edge_label_component`; each is called with the item and `selected?`. Without them the builder
  draws its plain ones.

  `outline/1` is the same graph as a nested list: each container and its nodes, in order.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  @behaviour MishkaCmsBuilderWeb.Canvas

  alias MishkaCmsBuilder.Document
  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Layout
  alias MishkaCmsBuilder.Graph.Route
  alias MishkaCmsCore.Builder.Kind.Info

  @tones %{
    plain: "#8a877f",
    ok: "#1f9d6b",
    no: "#c2410c",
    loop: "#6d5bd0"
  }

  @impl MishkaCmsBuilderWeb.Canvas
  def document_module, do: Document.Graph

  attr(:session, :map, required: true, doc: "the `MishkaCmsBuilder.DocumentSession`")
  attr(:kind, :atom, required: true, doc: "the `MishkaCmsCore.Builder.Kind` module")

  @doc "The stage: containers, their nodes and the edges between them."
  @impl MishkaCmsBuilderWeb.Canvas
  def canvas(%{session: session} = assigns) do
    width = Info.graph_container_width!(assigns.kind)
    opts = [width: width]
    bounds = Layout.bounds(session.document, opts)

    assigns =
      assign(assigns,
        graph: session.document,
        selection: session.selection,
        zoom: session.zoom,
        width: width,
        bounds: bounds,
        metrics: Layout.metrics(),
        boxes:
          Map.new(session.document.containers, &{&1.id, Layout.box(session.document, &1, opts)}),
        routes: routes(session.document, opts),
        node_component: Info.graph_node_component(assigns.kind),
        container_component: Info.graph_container_component(assigns.kind),
        edge_label_component: Info.graph_edge_label_component(assigns.kind)
      )

    ~H"""
    <div
      id="pb-graph-viewport"
      class="relative min-h-0 flex-1 overflow-auto bg-[#f7f6f2] [background-image:radial-gradient(#d9d6ce_1px,transparent_1px)] [background-size:18px_18px]"
    >
      <div
        id="pb-graph-stage"
        data-testid="graph-stage"
        data-zoom-root
        phx-click="select"
        class="relative"
        style={"--pb-graph-zoom:#{@zoom / 100}; zoom:var(--pb-graph-zoom); width:#{@bounds.w + 160}px; height:#{@bounds.h + 160}px"}
      >
        <svg
          id="pb-graph-edges"
          class="pointer-events-none absolute left-0 top-0"
          width={@bounds.w + 160}
          height={@bounds.h + 160}
          aria-hidden="true"
        >
          <defs>
            <marker
              :for={{tone, colour} <- tones()}
              id={"pb-graph-arrow-#{tone}"}
              viewBox="0 0 8 8"
              refX="7"
              refY="4"
              markerWidth="7"
              markerHeight="7"
              orient="auto"
            >
              <path d="M0 0 L8 4 L0 8 z" fill={colour} />
            </marker>
          </defs>
          <path
            :for={{edge, route} <- @routes}
            id={"pb-graph-edge-#{edge.id}"}
            data-from={edge.from}
            data-to={edge.to}
            data-shape={route.shape}
            d={route.d}
            fill="none"
            stroke={tone(edge.tone)}
            stroke-width={if selected?(@selection, :edge, edge.id), do: 3, else: 1.75}
            stroke-dasharray={if edge.tone == :loop, do: "5 4"}
            marker-end={"url(#pb-graph-arrow-#{edge.tone})"}
          />
        </svg>

        <button
          :for={{edge, route} <- @routes}
          :if={edge.label}
          type="button"
          id={"pb-graph-edge-label-#{edge.id}"}
          data-testid="graph-edge-label"
          phx-click="select"
          phx-value-type="edge"
          phx-value-id={edge.id}
          class={[
            "absolute -translate-x-1/2 -translate-y-1/2 whitespace-nowrap rounded-full border bg-white px-2 py-0.5 text-[10.5px] font-semibold",
            selected?(@selection, :edge, edge.id) && "ring-2 ring-[#4f4bcc]"
          ]}
          style={"left:#{elem(route.label, 0)}px; top:#{elem(route.label, 1)}px; color:#{tone(edge.tone)}; border-color:#{tone(edge.tone)}"}
        >
          <.part
            component={@edge_label_component}
            edge={edge}
            selected?={selected?(@selection, :edge, edge.id)}
          >
            {edge.label}
          </.part>
        </button>

        <section
          :for={container <- @graph.containers}
          id={"pb-graph-container-#{container.id}"}
          data-testid="graph-container"
          data-card
          data-x={container.x}
          data-y={container.y}
          class={[
            "absolute flex flex-col rounded-[14px] border bg-white shadow-[0_1px_2px_rgba(0,0,0,.05)]",
            (selected?(@selection, :container, container.id) &&
               "border-[#4f4bcc] ring-2 ring-[#4f4bcc]/30") || "border-[#e6e4de]"
          ]}
          style={"left:#{container.x}px; top:#{container.y}px; width:#{@width}px; height:#{@boxes[container.id].h}px"}
        >
          <button
            type="button"
            id={"pb-graph-container-head-#{container.id}"}
            data-grip
            phx-click="select"
            phx-value-type="container"
            phx-value-id={container.id}
            class="flex flex-none items-center gap-2 px-3 text-left"
            style={"height:#{@metrics.header}px"}
          >
            <.part
              component={@container_component}
              container={container}
              selected?={selected?(@selection, :container, container.id)}
            >
              <span class="min-w-0 flex-1 truncate text-[13px] font-bold text-[#23221e]">
                {container.label}
              </span>
              <span
                :if={container.badge}
                class="flex-none rounded-full bg-[#f2f1ec] px-2 py-0.5 text-[10px] font-semibold uppercase tracking-[0.06em] text-[#6d6a63]"
              >
                {container.badge}
              </span>
            </.part>
          </button>

          <button
            :for={node <- Graph.nodes_of(@graph, container.id)}
            type="button"
            id={"pb-graph-node-#{node.id}"}
            data-testid="graph-node"
            phx-click="select"
            phx-value-type="node"
            phx-value-id={node.id}
            class={[
              "mx-[10px] mb-[8px] flex flex-none flex-col justify-center rounded-[10px] border px-3 text-left",
              (selected?(@selection, :node, node.id) && "border-[#4f4bcc] ring-2 ring-[#4f4bcc]/30") ||
                "border-[#ecebe6] bg-[#faf9f6] hover:border-[#c9c6bd]"
            ]}
            style={"height:#{@metrics.row - @metrics.gap}px"}
          >
            <.part
              component={@node_component}
              node={node}
              selected?={selected?(@selection, :node, node.id)}
            >
              <span class="truncate text-[12.5px] font-semibold text-[#23221e]">{node.label}</span>
              <span :if={node.line} class="truncate text-[11px] text-[#7a776f]">{node.line}</span>
            </.part>
          </button>

          <div
            class="mx-[10px] mb-[10px] grid flex-1 place-items-center rounded-[10px] border border-dashed border-[#dedbd3] text-[11px] text-[#9a978f]"
            title={container.note}
          >
            {container.note || gettext("Drop a node here")}
          </div>
        </section>
      </div>
    </div>
    """
  end

  # A kind's own component draws the part when it names one, with the item and `selected?`; the
  # builder's plain one, the inner block, otherwise.
  defp part(%{component: {module, function}} = assigns),
    do: apply(module, function, [Map.delete(assigns, :component)])

  defp part(assigns), do: ~H"{render_slot(@inner_block)}"

  attr(:session, :map, required: true, doc: "the `MishkaCmsBuilder.DocumentSession`")
  attr(:kind, :atom, default: nil)

  @doc "The graph as a nested list: every container with its nodes under it."
  @impl MishkaCmsBuilderWeb.Canvas
  def outline(%{session: session} = assigns) do
    assigns = assign(assigns, graph: session.document, selection: session.selection)

    ~H"""
    <div id="pb-graph-outline" class="min-h-0 flex-1 overflow-auto bg-[#f7f6f2] p-6">
      <ul class="mx-auto max-w-xl space-y-3">
        <li
          :for={container <- @graph.containers}
          id={"pb-outline-container-#{container.id}"}
          class="rounded-[12px] border border-[#e6e4de] bg-white p-2"
        >
          <button
            type="button"
            phx-click="select"
            phx-value-type="container"
            phx-value-id={container.id}
            aria-current={to_string(selected?(@selection, :container, container.id))}
            class={[
              "w-full rounded-[8px] px-2 py-1.5 text-left text-[13px] font-bold",
              selected?(@selection, :container, container.id) && "bg-[#eeedfb] text-[#4f4bcc]"
            ]}
          >
            {container.label}
          </button>
          <ul class="ml-4 mt-1 space-y-1">
            <li :for={node <- Graph.nodes_of(@graph, container.id)} id={"pb-outline-node-#{node.id}"}>
              <button
                type="button"
                phx-click="select"
                phx-value-type="node"
                phx-value-id={node.id}
                aria-current={to_string(selected?(@selection, :node, node.id))}
                class={[
                  "w-full rounded-[8px] px-2 py-1 text-left text-[12.5px]",
                  selected?(@selection, :node, node.id) && "bg-[#eeedfb] text-[#4f4bcc]"
                ]}
              >
                {node.label}
              </button>
            </li>
          </ul>
        </li>
      </ul>
    </div>
    """
  end

  defp routes(graph, opts) do
    for edge <- graph.edges,
        from = end_box(graph, edge.from, opts),
        to = end_box(graph, edge.to, opts),
        do: {edge, Route.path(from, to)}
  end

  defp end_box(graph, id, opts) do
    case Graph.get(graph, id) do
      nil -> nil
      item -> Layout.box(graph, item, opts)
    end
  end

  defp tones, do: @tones
  defp tone(tone), do: Map.get(@tones, tone, @tones.plain)

  defp selected?({type, id}, type, id), do: true
  defp selected?(_selection, _type, _id), do: false
end
