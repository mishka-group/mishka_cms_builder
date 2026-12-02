# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.GraphCanvas do
  @moduledoc """
  The builder's `graph` canvas type (`MishkaCmsBuilderWeb.Canvas`): it draws an editor kind's
  `MishkaCmsBuilder.Graph` in the middle of the builder page (`MishkaCmsBuilderWeb.Live.KindHost`),
  and edits it as `MishkaCmsBuilder.Document.Graph`.

  `canvas/1` is a dotted stage in the admin document (no iframe: a graph needs neither the site's
  CSS nor a viewport). It draws from the `MishkaCmsBuilder.Graph.Scene` the host builds with
  `scene/2` when the document changes. Containers sit at inline `left`/`top`, sized by the
  kind's layout (`MishkaCmsBuilder.Graph.Layout` unless the kind names its own); a container
  inside another is drawn in the room its parent keeps for it under its nodes, and is moved with
  its parent; dragged out of its parent it comes out onto the stage, and a container held over
  another for 400 ms goes inside it (`graph_nest`, the kind's `check/3` deciding); every edge is one path of a single `<svg>`, routed on the server by
  the kind's router (`MishkaCmsBuilder.Graph.Route` unless it names its own). Each path carries
  its `data-points` and the sides it leaves and enters by, so `PbGraph` can stretch it while a
  card is dragged. The stage is scaled with CSS `zoom` through `--pb-graph-zoom`, so the scroll
  area shrinks and grows with it.

  Pressing a container's header or a node pushes `select` with its `type` and `id`; pressing the
  bare stage pushes `select` with nothing. Every edge has a wide, unseen line over its drawn one,
  so pressing anywhere along it chooses it, with a label or without; Delete then removes it. Dragging the bare stage pans it, and Ctrl or ⌘ with the
  wheel, a trackpad's pinch or two fingers zoom about the pointer; `PbGraph` draws the zoom at once
  and pushes `graph_zoom` when it rests. A dragged container snaps to guides against the other cards, and to
  a grid, as the kind's `snap` says. A kind draws its own node, container body and edge label
  through the `graph` section's `node_component`, `container_component` and
  `edge_label_component`; each is called with the item and `selected?`, and a node with the
  kind's `overlay` too (`MishkaCmsBuilderWeb.Live.KindHost`), so it can draw a live state on it.
  An edge's line, arrow and label take its tone's colour from the kind's `edge_colours`.
  Without them the builder
  draws its plain ones.

  `outline/1` is the same graph as a nested list: each container and its nodes, in order, and
  where each container's edges go.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  @behaviour MishkaCmsBuilderWeb.Canvas

  alias MishkaCmsBuilder.Document
  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Container
  alias MishkaCmsBuilder.Graph.Layout
  alias MishkaCmsBuilder.Graph.Op
  alias MishkaCmsBuilder.Graph.Scene
  alias MishkaCmsCore.Builder.Kind.Info

  @impl MishkaCmsBuilderWeb.Canvas
  def document_module, do: Document.Graph

  @doc "The `MishkaCmsBuilder.Graph.Scene` of `graph`, built with what `kind` says."
  @impl MishkaCmsBuilderWeb.Canvas
  def scene(%Graph{} = graph, kind), do: Scene.build(graph, Scene.options(kind))

  @doc """
  What the graph canvas's own buttons do: `:tidy` puts every container in its column as one undo
  step and then fits the canvas to the view, `:fit` asks the browser for the zoom that shows the whole stage, `{:op, :add_container}`
  adds an empty container in a free place beside the chosen one (the layout's `land/3` with `near`)
  and asks the browser to scroll it into view (`pb:graph-reveal`),
  and `{:op, kind}` of a remove makes it on what is
  selected. `{:add, node, target}` puts a node a library entry made into the container `target`
  names, or the selected one, or the first; a `target` dropped by `PbGraph`
  (`%{"container" => id, "index" => index}`) puts it at that place among the container's nodes,
  and one let go on the bare stage (`%{"x" => x, "y" => y}`) makes a new container there holding
  it, both as one undo step.
  """
  @impl MishkaCmsBuilderWeb.Canvas
  def run(:tidy, %{document: graph, kind: kind}) do
    opts = Scene.options(kind)
    tidied = opts[:layout].tidy(graph, opts)

    places =
      for %{id: id, x: x, y: y} <- tidied.containers,
          Map.take(Graph.get(graph, id), [:x, :y]) != %{x: x, y: y},
          do: %{kind: :place, id: id, x: x, y: y}

    case places do
      [] -> {:push, "pb:graph-fit", %{}}
      places -> {:all, [{:apply_all, places, gettext("Tidied up")}, {:push, "pb:graph-fit", %{}}]}
    end
  end

  def run(:fit, _session), do: {:push, "pb:graph-fit", %{}}

  def run({:op, :add_container}, %{document: graph, kind: kind, selection: selection}) do
    opts = Keyword.put(Scene.options(kind), :near, selected_container(graph, selection))
    id = "c" <> Phoenix.LiveView.Utils.random_id()
    item = %{id: id, label: new_name(graph)}
    {x, y} = opts[:layout].land(graph, item, opts)

    {:all,
     [
       {:apply, %{kind: :add_container, item: Map.merge(item, %{x: x, y: y})}},
       {:push, "pb:graph-reveal", %{id: id}}
     ]}
  end

  def run({:op, kind}, %{selection: {_type, id}})
      when kind in [:remove_node, :remove_container, :remove_edge],
      do: {:apply, %{kind: kind, id: id}}

  def run({:add, node, %{"x" => x, "y" => y}}, %{document: graph})
      when is_integer(x) and is_integer(y) do
    id = "c" <> Phoenix.LiveView.Utils.random_id()
    group = %{id: id, label: new_name(graph), x: x, y: y}

    {:apply_all,
     [%{kind: :add_container, item: group}, %{kind: :add_node, container: id, item: node}],
     gettext("Added a group with a node")}
  end

  def run({:add, node, %{"container" => container} = at}, _session) when is_binary(container),
    do: {:apply, %{kind: :add_node, container: container, item: node, index: at["index"]}}

  def run({:add, node, target}, %{document: graph, selection: selection}) do
    case target || selected_container(graph, selection) || first_container(graph) do
      nil -> {:error, gettext("Add a group first, then a step into it.")}
      container -> {:apply, %{kind: :add_node, container: container, item: node}}
    end
  end

  def run(_run, _session), do: :none

  # A new container's name, one no other container has: "New group", then "New group 2", …
  defp new_name(graph) do
    taken = MapSet.new(graph.containers, & &1.label)
    first = gettext("New group")

    more =
      2 |> Stream.iterate(&(&1 + 1)) |> Stream.map(&gettext("New group %{number}", number: &1))

    [first]
    |> Stream.concat(more)
    |> Enum.find(&(not MapSet.member?(taken, &1)))
  end

  defp selected_container(_graph, {:container, id}), do: id

  defp selected_container(graph, {:node, id}) do
    case Graph.get(graph, id) do
      %Graph.Node{container: container} -> container
      _none -> nil
    end
  end

  defp selected_container(_graph, _selection), do: nil

  defp first_container(%{containers: [%{id: id} | _rest]}), do: id
  defp first_container(_graph), do: nil

  @doc """
  The events `PbGraph` pushes:

    * `graph_drag` — containers `ids` being dragged by `dx`, `dy` stage pixels: answers the hook
      with the lines of their edges there (`MishkaCmsBuilder.Graph.Scene.around/4`), as
      `%{routes: %{edge_id => %{d, points, label}}, seq}`, and changes nothing;
    * `graph_place` — a container let go at `x`, `y`;
    * `graph_move` — a node let go on a container, at `index` among its nodes (last without one);
    * `graph_connect_start` — a line pressed out of the port of `from`: answers the hook with
      the `targets` the kind would take a line to, each tried as the kind's `new_edge/4` and
      `check/3` say, without changing anything;
    * `graph_connect` — the line let go on the card `to`: the edge the kind's `new_edge/4` makes
      (a plain `%{from, to}` when it has none, never one from a card to itself), its ops, the
      window it opens with `%{from, to}`, or its refusal;
    * `graph_place_many` — several containers let go together, `places` a list of `id`, `x`, `y`:
      one undo step;
    * `graph_remove_many` — Delete on several chosen containers, `ids`: one undo step;
    * `graph_nest` — the container `id` held over the container `container` and let go there:
      it goes inside it; with `container` empty and an `x`, `y`, it comes out onto the stage at
      that place, as one undo step;
    * `graph_nest_targets` — a container dragged and held: answers the hook with the `targets`
      it may go into, each tried through the document and `check/3` without changing anything, so
      only those are lit;
    * `graph_reconnect` — the `end` (`"from"` or `"to"`) of the edge `id` carried to the card
      `to`: one `:set_edge`, through the kind's `check/3` like any change;
    * `remove` — Delete on what is selected.
  """
  @impl MishkaCmsBuilderWeb.Canvas
  def event("graph_drag", %{"ids" => ids, "dx" => dx, "dy" => dy} = params, session, scene, _ctx)
      when is_list(ids) and is_number(dx) and is_number(dy) do
    graph = session.document

    moved =
      for id <- ids,
          %Container{parent: nil, x: x, y: y} <- [Graph.get(graph, id)],
          into: %{},
          do: {id, {x + dx, y + dy}}

    routes = Scene.around(scene, graph, moved, Scene.options(session.kind))

    {:reply,
     %{routes: Map.new(routes, fn {id, route} -> {id, drawn(route)} end), seq: params["seq"]}}
  end

  def event("graph_place", %{"id" => id, "x" => x, "y" => y}, _session, _scene, _ctx)
      when is_integer(x) and is_integer(y),
      do: {:apply, %{kind: :place, id: id, x: x, y: y}}

  def event(
        "graph_move",
        %{"id" => id, "container" => container} = params,
        _session,
        _scene,
        _ctx
      ),
      do: {:apply, %{kind: :move_node, id: id, container: container, index: params["index"]}}

  def event("remove", _params, %{selection: {type, id}}, _scene, _ctx),
    do: {:apply, %{kind: remove(type), id: id}}

  def event("graph_connect_start", %{"from" => from}, session, _scene, ctx)
      when is_binary(from) do
    targets =
      case Info.graph_connect!(session.kind) do
        true ->
          for id <- ends(session.document, session.kind),
              id != from or self?(session, from, ctx),
              do: id

        false ->
          []
      end

    accepted = Enum.filter(targets, &accepted?(session, from, &1, ctx))
    {:reply, %{targets: accepted}}
  end

  def event("graph_connect", %{"from" => from, "to" => to}, session, _scene, ctx)
      when is_binary(from) and is_binary(to) do
    case Info.graph_connect!(session.kind) && new_edge(session, from, to, ctx) do
      false -> {:error, gettext("Lines are not drawn by hand on this canvas.")}
      {:ok, edge} -> {:apply, %{kind: :add_edge, item: Map.merge(%{from: from, to: to}, edge)}}
      {:ops, ops, label} -> {:apply_all, ops, label}
      {:window, module} -> {:window, module, %{from: from, to: to}}
      {:error, sentence} -> {:error, sentence}
    end
  end

  def event("graph_place_many", %{"places" => places}, _session, _scene, _ctx)
      when is_list(places) do
    ops =
      for %{"id" => id, "x" => x, "y" => y} <- places,
          is_integer(x) and is_integer(y),
          do: %{kind: :place, id: id, x: x, y: y}

    many(ops, &ngettext("Moved a container", "Moved %{count} containers", &1))
  end

  def event("graph_remove_many", %{"ids" => ids}, _session, _scene, _ctx) when is_list(ids) do
    ops = for id <- ids, is_binary(id), do: %{kind: :remove_container, id: id}
    many(ops, &ngettext("Removed a container", "Removed %{count} containers", &1))
  end

  def event("graph_nest_targets", %{"id" => id}, session, _scene, ctx) when is_binary(id) do
    targets =
      for %{id: other} <- session.document.containers,
          other != id,
          dry?(session, [%{kind: :nest, id: id, container: other}], ctx),
          do: other

    {:reply, %{targets: targets}}
  end

  def event("graph_nest", %{"id" => id} = params, _session, _scene, _ctx) do
    nest = %{kind: :nest, id: id, container: params["container"] || ""}

    case params do
      %{"x" => x, "y" => y} when is_integer(x) and is_integer(y) ->
        {:apply_all, [nest, %{kind: :place, id: id, x: x, y: y}], Op.label(nest)}

      _inside ->
        {:apply, nest}
    end
  end

  def event("graph_reconnect", %{"id" => id, "end" => side, "to" => to}, _session, _scene, _ctx)
      when side in ["from", "to"] and is_binary(to),
      do: {:apply, %{kind: :set_edge, id: id, item: %{side => to}}}

  def event(_event, _params, _session, _scene, _ctx), do: :unhandled

  # Several ops as one undo step named by how many there are.
  defp many([], _label), do: :none
  defp many([op], _label), do: {:apply, op}
  defp many(ops, label), do: {:apply_all, ops, label.(length(ops))}

  # What a port joins: containers, or nodes when the kind's edges join nodes.
  defp ends(graph, kind) do
    case Info.graph_edges_join!(kind) do
      :nodes -> Enum.map(graph.nodes, & &1.id)
      :containers -> Enum.map(graph.containers, & &1.id)
    end
  end

  # A line back to its own card is tried only when the kind answers `new_edge/4` itself.
  defp self?(session, _from, _ctx),
    do: function_exported?(Info.editor_document!(session.kind), :new_edge, 4)

  # The edge a line dragged from `from` to `to` makes: the kind's `new_edge/4`, or a plain edge
  # between two different cards.
  defp new_edge(session, from, to, ctx) do
    document = Info.editor_document!(session.kind)

    case function_exported?(document, :new_edge, 4) do
      true -> document.new_edge(from, to, session.document_module.dump(session.document), ctx)
      false when from == to -> {:error, gettext("Drag the line to another card.")}
      false -> {:ok, %{from: from, to: to}}
    end
  end

  # Whether the kind would take a line from `from` to `to`: what `new_edge/4` makes, tried on the
  # document and through `check/3`, without storing anything. A window to fill counts as taken.
  defp accepted?(session, from, to, ctx) do
    case new_edge(session, from, to, ctx) do
      {:ok, edge} ->
        dry?(session, [%{kind: :add_edge, item: Map.merge(%{from: from, to: to}, edge)}], ctx)

      {:ops, ops, _label} ->
        dry?(session, ops, ctx)

      {:window, _module} ->
        true

      {:error, _sentence} ->
        false
    end
  end

  defp dry?(session, ops, ctx) do
    %{document_module: module, kind: kind} = session
    document = Info.editor_document!(kind)

    tried =
      Enum.reduce_while(ops, {:ok, session.document}, fn params, {:ok, graph} ->
        with {:ok, op} <- module.op(params),
             :ok <- document.check(op, module.dump(graph), ctx),
             {:ok, next} <- applied(module.apply_op(op, graph)) do
          {:cont, {:ok, next}}
        else
          _refused -> {:halt, :refused}
        end
      end)

    match?({:ok, _graph}, tried)
  end

  defp applied({:ok, graph}), do: {:ok, graph}
  defp applied({:ok, graph, _focus}), do: {:ok, graph}
  defp applied(refused), do: refused

  # A line as the hook reads it: points and the label as `[x, y]` pairs.
  defp drawn(route),
    do: %{
      d: route.d,
      points: Enum.map(route.points, &Tuple.to_list/1),
      label: Tuple.to_list(route.label)
    }

  defp remove(:node), do: :remove_node
  defp remove(:container), do: :remove_container
  defp remove(:edge), do: :remove_edge

  attr(:session, :map, required: true, doc: "the `MishkaCmsBuilder.DocumentSession`")
  attr(:kind, :atom, required: true, doc: "the `MishkaCmsCore.Builder.Kind` module")
  attr(:editable?, :boolean, default: true, doc: "whether this viewer may change the graph")
  attr(:picked, :any, default: nil, doc: "the library entry picked to be placed with a press")
  attr(:problems, :list, default: [], doc: "what is wrong, each pinned to its `node` or `edge`")
  attr(:overlay, :map, default: %{}, doc: "the live state the kind draws over its nodes")
  attr(:scene, Scene, default: nil, doc: "the `MishkaCmsBuilder.Graph.Scene` the host built")

  @doc "The stage: containers, their nodes and the edges between them."
  @impl MishkaCmsBuilderWeb.Canvas
  def canvas(%{session: session} = assigns) do
    scene = assigns.scene || scene(session.document, assigns.kind)

    assigns =
      assign(assigns,
        graph: session.document,
        selection: session.selection,
        zoom: session.zoom,
        bounds: scene.bounds,
        metrics: Layout.metrics(),
        boxes: scene.boxes,
        inner: scene.inner,
        drawn: scene.drawn,
        routes:
          for(edge <- session.document.edges, route = scene.routes[edge.id], do: {edge, route}),
        node_component: assigns.kind |> Info.graph_node_component() |> set(),
        container_component: assigns.kind |> Info.graph_container_component() |> set(),
        edge_label_component: assigns.kind |> Info.graph_edge_label_component() |> set(),
        range: Info.graph_zoom!(assigns.kind),
        flagged: flagged(assigns.problems),
        edge_flags: flagged(assigns.problems, :edge),
        minimap?: Info.graph_minimap!(assigns.kind),
        tones: Map.new(Info.graph_edge_colours!(assigns.kind)),
        snap: Info.graph_snap!(assigns.kind),
        edge_ends: edge_ends(assigns.editable?, session.selection, scene, session.document),
        connect?: assigns.editable? and Info.graph_connect!(assigns.kind),
        join: Info.graph_edges_join!(assigns.kind),
        sides: Info.graph_ports!(assigns.kind)[:sides],
        port_y: port_y(Info.graph_ports!(assigns.kind)[:anchor]),
        joined: joined(scene, session.document)
      )

    ~H"""
    <div
      id="pb-graph"
      phx-hook="PbGraph"
      data-editable={to_string(@editable?)}
      data-snap-guides={@snap[:guides]}
      data-snap-grid={@snap[:grid]}
      data-note-watching={gettext("You are only watching: nothing here can be moved.")}
      data-note-offline={
        gettext("The move was not saved: the page lost its connection. The card went back.")
      }
      class="relative flex min-h-0 flex-1 flex-col"
    >
      <p
        id="pb-graph-note"
        data-graph-note
        role="status"
        aria-live="polite"
        phx-update="ignore"
        class="pointer-events-none absolute left-1/2 top-3 z-40 m-0 hidden -translate-x-1/2 rounded-lg bg-[#17161a] px-3 py-1.5 text-[12px] font-semibold text-white data-[shown]:block"
      >
      </p>
      <div
        id="pb-graph-viewport"
        data-graph-viewport
        class="relative min-h-0 flex-1 touch-none select-none overflow-auto bg-[#f7f6f2] data-[panning]:cursor-grabbing data-[drop-stage]:outline-dashed data-[drop-stage]:outline-2 data-[drop-stage]:-outline-offset-4 data-[drop-stage]:outline-[#8b87ea] [background-image:radial-gradient(#d9d6ce_1px,transparent_1px)] [background-size:18px_18px]"
      >
        <div
          id="pb-graph-stage"
          data-testid="graph-stage"
          data-graph-stage
          data-zoom-root
          data-zoom={@zoom}
          data-w={@bounds.w + 160}
          data-h={@bounds.h + 160}
          data-min={@range[:min]}
          data-max={@range[:max]}
          data-step={@range[:step]}
          phx-click="select"
          class={["relative", @picked && "[&_[data-card]]:cursor-copy"]}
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
                :for={{tone, colour} <- @tones}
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
              data-edge={edge.id}
              data-from={edge.from}
              data-to={edge.to}
              data-shape={route.shape}
              data-points={points(route.points)}
              data-from-side={route.from_side}
              data-to-side={route.to_side}
              d={route.d}
              fill="none"
              stroke={tone(@tones, edge.tone)}
              stroke-width={if selected?(@selection, :edge, edge.id), do: 3, else: 1.75}
              stroke-dasharray={if edge.tone == :loop, do: "5 4"}
              marker-end={"url(#pb-graph-arrow-#{edge.tone})"}
            />
            <path
              :for={{edge, route} <- @routes}
              id={"pb-graph-edge-hit-#{edge.id}"}
              data-testid="graph-edge-hit"
              data-edge-hit={edge.id}
              d={route.d}
              fill="none"
              stroke="transparent"
              stroke-width="12"
              pointer-events="stroke"
              class="cursor-pointer"
              phx-click="select"
              phx-value-type="edge"
              phx-value-id={edge.id}
            />
            <circle
              :for={{edge, side, {x, y}} <- @edge_ends}
              id={"pb-graph-edge-end-hit-#{edge.id}-#{side}"}
              data-edge-end={side}
              data-edge-of={edge.id}
              cx={x}
              cy={y}
              r="14"
              fill="transparent"
              pointer-events="all"
              class="cursor-grab"
              style="touch-action:none"
            />
            <circle
              :for={{edge, side, {x, y}} <- @edge_ends}
              id={"pb-graph-edge-end-#{edge.id}-#{side}"}
              data-testid="graph-edge-end"
              data-edge-end={side}
              data-edge-of={edge.id}
              cx={x}
              cy={y}
              r="6"
              fill="#fff"
              stroke="#4f4bcc"
              stroke-width="2"
              pointer-events="all"
              class="cursor-grab"
              style="touch-action:none"
            />
          </svg>

          <span
            :for={{edge, route} <- @routes}
            :if={@edge_flags[edge.id]}
            id={"pb-graph-edge-problem-#{edge.id}"}
            data-testid="graph-edge-problem"
            data-problem-for={edge.id}
            title={@edge_flags[edge.id].message}
            class={[
              "pointer-events-auto absolute z-10 grid size-4 -translate-x-1/2 -translate-y-[150%] place-items-center rounded-full text-[10px] font-bold text-white",
              (@edge_flags[edge.id].level == :error && "bg-[#c2410c]") || "bg-[#cf8a24]"
            ]}
            style={"left:#{elem(route.label, 0)}px; top:#{elem(route.label, 1)}px"}
          >
            !
          </span>

          <button
            :for={{edge, route} <- @routes}
            :if={edge.label}
            type="button"
            id={"pb-graph-edge-label-#{edge.id}"}
            data-testid="graph-edge-label"
            data-label-for={edge.id}
            phx-click="select"
            phx-value-type="edge"
            phx-value-id={edge.id}
            class={[
              "absolute -translate-x-1/2 -translate-y-1/2 whitespace-nowrap rounded-full border bg-white px-2 py-0.5 text-[10.5px] font-semibold",
              selected?(@selection, :edge, edge.id) && "ring-2 ring-[#4f4bcc]"
            ]}
            style={"left:#{elem(route.label, 0)}px; top:#{elem(route.label, 1)}px; color:#{tone(@tones, edge.tone)}; border-color:#{tone(@tones, edge.tone)}"}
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
            :for={container <- @drawn}
            id={"pb-graph-container-#{container.id}"}
            data-testid="graph-container"
            data-card
            data-id={container.id}
            data-parent={container.parent}
            data-selected={selected?(@selection, :container, container.id)}
            data-x={@boxes[container.id].x}
            data-y={@boxes[container.id].y}
            data-end={@join == :containers && container.id}
            phx-click={@picked && "graph_place_picked"}
            phx-value-container={container.id}
            class={[
              "group/card absolute flex flex-col rounded-[14px] border bg-white shadow-[0_1px_2px_rgba(0,0,0,.05)] transition-opacity data-[dragging]:z-10 data-[dragging]:shadow-[0_14px_34px_rgba(30,28,24,.18)] data-[drop-target]:ring-2 data-[drop-target]:ring-[#8b87ea] data-[connect=dull]:opacity-40 data-[connect=target]:ring-2 data-[connect=target]:ring-[#8b87ea] data-[connect-over]:ring-4 data-[connect-over]:ring-[#4f4bcc] data-[nest-target]:bg-[#f2f1fc] data-[nest-target]:ring-4 data-[nest-target]:ring-[#4f4bcc] data-[chosen]:ring-2 data-[chosen]:ring-[#4f4bcc]/60",
              (selected?(@selection, :container, container.id) &&
                 "border-[#4f4bcc] ring-2 ring-[#4f4bcc]/30") || "border-[#e6e4de]"
            ]}
            style={"left:#{@boxes[container.id].x}px; top:#{@boxes[container.id].y}px; width:#{@boxes[container.id].w}px; height:#{@boxes[container.id].h}px"}
          >
            <button
              type="button"
              id={"pb-graph-container-head-#{container.id}"}
              data-grip
              phx-click={!@picked && "select"}
              phx-value-type="container"
              phx-value-id={container.id}
              class={[
                "flex flex-none items-center gap-2 px-3 text-left",
                @editable? && "cursor-grab active:cursor-grabbing"
              ]}
              style={"height:#{@metrics.header}px#{if @editable?, do: "; touch-action:none"}"}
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
              data-graph-node={node.id}
              data-end={@join == :nodes && node.id}
              data-x={@join == :nodes && @boxes[node.id].x}
              data-y={@join == :nodes && @boxes[node.id].y}
              data-end-w={@join == :nodes && @boxes[node.id].w}
              data-end-h={@join == :nodes && @boxes[node.id].h}
              draggable="false"
              phx-click={!@picked && "select"}
              phx-value-type="node"
              phx-value-id={node.id}
              class={[
                "mx-[10px] mb-[8px] flex flex-none touch-none select-none flex-col justify-center rounded-[10px] border px-3 text-left data-[lifted]:opacity-40 data-[connect=dull]:opacity-40 data-[connect=target]:ring-2 data-[connect=target]:ring-[#8b87ea] data-[connect-over]:ring-4 data-[connect-over]:ring-[#4f4bcc]",
                (selected?(@selection, :node, node.id) && "border-[#4f4bcc] ring-2 ring-[#4f4bcc]/30") ||
                  "border-[#ecebe6] bg-[#faf9f6] hover:border-[#c9c6bd]"
              ]}
              style={"height:#{@metrics.row - @metrics.gap}px"}
            >
              <span
                :if={@flagged[node.id]}
                data-testid="graph-problem"
                title={@flagged[node.id].message}
                class={[
                  "absolute right-[18px] mt-[-14px] size-2 rounded-full",
                  (@flagged[node.id].level == :error && "bg-[#c2410c]") || "bg-[#cf8a24]"
                ]}
              />
              <.part
                component={@node_component}
                node={node}
                selected?={selected?(@selection, :node, node.id)}
                overlay={@overlay}
              >
                <span class="truncate text-[12.5px] font-semibold text-[#23221e]">{node.label}</span>
                <span :if={node.line} class="truncate text-[11px] text-[#7a776f]">{node.line}</span>
              </.part>
            </button>

            <div
              :if={@inner[container.id] > 0}
              data-graph-inner
              class="flex-none"
              style={"height:#{@inner[container.id]}px"}
            />
            <div
              class="mx-[10px] mb-[10px] grid flex-1 place-items-center rounded-[10px] border border-dashed border-[#dedbd3] text-[11px] text-[#9a978f]"
              title={container.note}
            >
              {container.note || gettext("Drop a node here")}
            </div>
            <span
              :for={
                {node, side} <- node_ports(@connect? and @join == :nodes, @graph, container, @sides)
              }
              id={"pb-graph-port-#{node.id}-#{side}"}
              data-testid="graph-port"
              data-port={side}
              data-port-of={node.id}
              data-port-y={div(@boxes[node.id].h, 2)}
              title={gettext("Drag to another node to connect")}
              class={[
                "absolute z-20 size-3 -translate-x-1/2 -translate-y-1/2 cursor-crosshair rounded-full border-2 border-white shadow-[0_0_0_1px_#8b87ea] transition-opacity",
                (side in Map.get(@joined, node.id, []) && "bg-[#8b87ea] opacity-100") ||
                  "bg-[#4f4bcc] opacity-0 group-hover/card:opacity-100 group-focus-within/card:opacity-100"
              ]}
              style={node_port_style(side, @boxes[node.id], @boxes[container.id])}
            />
            <span
              :for={side <- @sides}
              :if={@connect? and @join == :containers}
              id={"pb-graph-port-#{container.id}-#{side}"}
              data-testid="graph-port"
              data-port={side}
              data-port-of={container.id}
              data-port-y={@port_y}
              title={gettext("Drag to another card to connect")}
              class={[
                "absolute z-20 size-3 -translate-x-1/2 -translate-y-1/2 cursor-crosshair rounded-full border-2 border-white shadow-[0_0_0_1px_#8b87ea] transition-opacity",
                (side in Map.get(@joined, container.id, []) && "bg-[#8b87ea] opacity-100") ||
                  "bg-[#4f4bcc] opacity-0 group-hover/card:opacity-100 group-focus-within/card:opacity-100"
              ]}
              style={port_style(side, @port_y)}
            />
          </section>
        </div>
      </div>
      <.minimap
        :if={@minimap?}
        graph={@graph}
        bounds={@bounds}
        boxes={@boxes}
        selection={@selection}
        zoom={@zoom}
        range={@range}
      />
    </div>
    """
  end

  attr(:graph, Graph, required: true)
  attr(:bounds, :map, required: true)
  attr(:boxes, :map, required: true)
  attr(:selection, :any, default: nil)
  attr(:zoom, :integer, required: true)
  attr(:range, :list, required: true)

  # THE MINIMAP AND THE ZOOM ROW, over the canvas's bottom right corner. Every container is a block
  # at its place, scaled into the map; `PbGraph` draws the frame of what is in view and scrolls the
  # canvas where the map is pressed. `zoom: <1/zoom>` keeps it one size whatever the stage's zoom.
  defp minimap(assigns) do
    scale = 134 / max(assigns.bounds.w + 160, 1)
    assigns = assign(assigns, :scale, scale)

    ~H"""
    <div
      id="pb-graph-minimap"
      class="absolute bottom-3.5 right-3.5 z-20 w-[150px] rounded-[12px] border border-[#e6e4de] bg-white p-2 shadow-[0_6px_18px_rgba(30,28,24,0.08)]"
    >
      <div
        data-minimap
        class="relative cursor-pointer overflow-hidden rounded-[8px] bg-[#f6f5f2]"
        style={"height:#{max(round((@bounds.h + 160) * @scale), 40)}px"}
      >
        <span
          :for={container <- Graph.top(@graph)}
          data-testid="graph-minimap-box"
          class={[
            "absolute rounded-[3px]",
            (selected?(@selection, :container, container.id) && "bg-[#8b87ea]") || "bg-[#cfcdc6]"
          ]}
          style={"left:#{round(container.x * @scale)}px; top:#{round(container.y * @scale)}px; width:#{max(round(@boxes[container.id].w * @scale), 4)}px; height:#{max(round(@boxes[container.id].h * @scale), 4)}px"}
        />
        <span
          data-minimap-frame
          class="pointer-events-none absolute rounded-[3px] border border-[#4f4bcc]/60 bg-[#4f4bcc]/5"
        />
      </div>
      <div class="mt-1.5 flex items-center justify-between font-['JetBrains_Mono',monospace] text-[10px] text-[#5c5a54]">
        <button
          type="button"
          id="pb-graph-zoom-out"
          phx-click="graph_zoom"
          phx-value-step="-1"
          disabled={@zoom <= @range[:min]}
          aria-label={gettext("Smaller")}
          class="px-1 disabled:text-[#c3c0b8]"
        >
          −
        </button>
        <span id="pb-graph-zoom-label">{@zoom}%</span>
        <button
          type="button"
          id="pb-graph-zoom-in"
          phx-click="graph_zoom"
          phx-value-step="1"
          disabled={@zoom >= @range[:max]}
          aria-label={gettext("Larger")}
          class="px-1 disabled:text-[#c3c0b8]"
        >
          +
        </button>
        <button type="button" id="pb-graph-fit" phx-click="graph_fit" class="px-1">
          {gettext("fit")}
        </button>
      </div>
    </div>
    """
  end

  # A kind's own component draws the part when it names one, with the item and `selected?`; the
  # builder's plain one, the inner block, otherwise.
  defp part(%{component: {module, function}} = assigns),
    do: apply(module, function, [Map.delete(assigns, :component)])

  defp part(assigns), do: ~H"{render_slot(@inner_block)}"

  # A `graph` option the kind may leave out, read as its value or `nil`.
  defp set({:ok, value}), do: value
  defp set(_unset), do: nil

  attr(:session, :map, required: true, doc: "the `MishkaCmsBuilder.DocumentSession`")
  attr(:kind, :atom, default: nil)

  @doc """
  The graph as a nested list: every container with its nodes under it, then where its edges go
  (each one chosen with a press, as on the canvas).
  """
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
          <ul
            :if={leaving(@graph, container.id) != []}
            class="ml-4 mt-1.5 space-y-1 border-t border-[#f0efe9] pt-1.5"
            aria-label={gettext("Where it goes")}
          >
            <li :for={edge <- leaving(@graph, container.id)} id={"pb-outline-edge-#{edge.id}"}>
              <button
                type="button"
                phx-click="select"
                phx-value-type="edge"
                phx-value-id={edge.id}
                aria-current={to_string(selected?(@selection, :edge, edge.id))}
                class={[
                  "flex w-full items-center gap-1.5 rounded-[8px] px-2 py-1 text-left text-[12px] text-[#5c5a54]",
                  selected?(@selection, :edge, edge.id) && "bg-[#eeedfb] text-[#4f4bcc]"
                ]}
              >
                <span aria-hidden="true">→</span>
                <span class="font-semibold text-[#23221e]">{target_label(@graph, edge.to)}</span>
                <span :if={edge.label} class="truncate">· {edge.label}</span>
              </button>
            </li>
          </ul>
        </li>
      </ul>
    </div>
    """
  end

  # The edges that leave the container `id` or one of its nodes, in the graph's order.
  defp leaving(graph, id) do
    from = MapSet.new([id | Enum.map(Graph.nodes_of(graph, id), & &1.id)])
    Enum.filter(graph.edges, &MapSet.member?(from, &1.from))
  end

  defp target_label(graph, id) do
    case Graph.get(graph, id) do
      %{label: label} when is_binary(label) -> label
      _none -> id
    end
  end

  defp points(points), do: Enum.map_join(points, " ", fn {x, y} -> "#{x},#{y}" end)

  # The two ends of the chosen edge, each a handle an editor carries to another card.
  defp edge_ends(true, {:edge, id}, scene, graph) do
    case {Enum.find(graph.edges, &(&1.id == id)), scene.routes[id]} do
      {nil, _route} -> []
      {_edge, nil} -> []
      {edge, route} -> [{edge, "from", hd(route.points)}, {edge, "to", List.last(route.points)}]
    end
  end

  defp edge_ends(_editable?, _selection, _scene, _graph), do: []

  # Where a side port sits below a card's top: on the header line, or at the middle (`nil`).
  defp port_y(:header), do: div(Layout.metrics().header, 2)
  defp port_y(_middle), do: nil

  defp port_style(:left, y), do: "left:0; top:#{side_top(y)}; touch-action:none"
  defp port_style(:right, y), do: "left:100%; top:#{side_top(y)}; touch-action:none"
  defp port_style(:top, _y), do: "left:50%; top:0; touch-action:none"
  defp port_style(:bottom, _y), do: "left:50%; top:100%; touch-action:none"

  # The ports of a container's nodes, on their left and right sides, when edges join nodes.
  defp node_ports(false, _graph, _container, _sides), do: []

  defp node_ports(true, graph, container, sides) do
    for node <- Graph.nodes_of(graph, container.id),
        side <- sides,
        side in [:left, :right],
        do: {node, side}
  end

  # A node's port, placed on the card from the node's own box.
  defp node_port_style(side, node, card) do
    x = if side == :left, do: node.x - card.x, else: node.x + node.w - card.x
    "left:#{x}px; top:#{node.y - card.y + div(node.h, 2)}px; touch-action:none"
  end

  defp side_top(nil), do: "50%"
  defp side_top(y), do: "#{y}px"

  # The sides of each card an edge is joined at, so its port shows without a hover.
  defp joined(scene, graph) do
    Enum.reduce(graph.edges, %{}, fn edge, acc ->
      case scene.routes[edge.id] do
        nil ->
          acc

        route ->
          acc
          |> Map.update(edge.from, [route.from_side], &[route.from_side | &1])
          |> Map.update(edge.to, [route.to_side], &[route.to_side | &1])
      end
    end)
  end

  # The worst problem pinned to each node (or edge), by its id.
  defp flagged(problems, on \\ :node) do
    problems
    |> Enum.filter(&is_binary(&1[on]))
    |> Enum.sort_by(&(&1[:level] != :error))
    |> Enum.reverse()
    |> Map.new(&{Map.fetch!(&1, on), &1})
  end

  # The colour of an edge's tone, from the kind's `edge_colours`.
  defp tone(tones, tone), do: Map.get(tones, tone, tones.plain)

  defp selected?({type, id}, type, id), do: true
  defp selected?(_selection, _type, _id), do: false
end
