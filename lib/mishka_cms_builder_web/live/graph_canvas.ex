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

  Pressing a node pushes `select` with its `type` and `id`, and so does a press anywhere else in a
  container's card (its header, its padding, its "Drop a node here" area): the card itself carries
  the container's `select`. While a library entry is picked the card pushes `graph_place_picked`
  instead. Pressing the bare stage, or the air around it, pushes `select` with `on: "canvas"` and
  nothing chosen. Every edge has a wide, unseen line over its drawn one,
  so pressing anywhere along it chooses it, with a label or without; Delete then removes it. Dragging the bare stage pans it, and Ctrl or ⌘ with the
  wheel, a trackpad's pinch or two fingers zoom about the pointer; `PbGraph` draws the zoom at once
  and pushes `graph_zoom` when it rests. A dragged container snaps to guides against the other cards, and to
  a grid, as the kind's `snap` says. A kind draws its own node, container body and edge label
  through the `graph` section's `node_component`, `container_component` and
  `edge_label_component`; each is called with the item and `selected?`, an edge label with
  `siblings` too (the edges that leave the same container, in their list order, itself among
  them, so a label such as "Otherwise" or "2." is worked out as it is drawn and never goes
  stale), and a node with the kind's `overlay` too (`MishkaCmsBuilderWeb.Live.KindHost`), so it can draw a live state on it.
  A container is also handed `inside`, the label of the container it sits in (`nil` on the
  stage), so its body can say whose step it is. The words the kind's `marks/2` answers for a node or a
  container are drawn by the builder alone, never by the kind's components, so they keep one look
  and one place: one chip half over the top edge of the node's card (of the container's card, for
  a container), in the padding round its text, so it never covers a name, the header or the drop
  box and the layout's heights stay true. Several marks on one part are one chip, the first words
  and "+N", whose list opens on hover, on focus or pinned by a press (`data-testid="node-mark"`,
  `"container-mark"`); in the outline the chip ends the row, the list in its title. A mark is its
  words, or `%{text:, target:}` when it is about another part: then the chip (one mark) or its row
  in the list (several) is a button that chooses that part and scrolls it into view
  (`graph_goto`), by keyboard too; a mark with no target is only words.

  A container may stand to every side of the others. The stage reaches left of and above its zero
  point by its `margin` (`data-left`, `data-top`, from the scene's bounds), so a card at a negative
  place has stage under it and every place is still counted from the same point; `PbGraph` keeps
  the view still when that reach changes. While a card is held over or right against another, a
  dashed outline shows where the release puts it (`graph_drag`'s `lands`).

  While nothing may be changed (`watching`: another person edits, a try runs, an old version is
  looked at) a press, a drag and an arrow key move nothing, and the canvas's note says that
  sentence, with the button out of it when `way_out` names one.

  A drawing may choose three things of its own. `canvas/1`'s `ends` (`:arrow` or `:dots`) takes
  the place of the kind's `ends` for that drawing, so a map that is only read can draw arrowheads
  while the editor keeps its ports. The overlay's `walked` map marks each line `data-walked`:
  `true` is `"yes"` (a little thicker), `:now` is `"now"` (a line into the step that runs, drawn as
  dashes that move along it) and anything else, or no entry, is `"no"` (dulled). The dashes move
  by a `<style>` of the canvas's own under the page's `csp_nonce`, which the page hands in as
  `csp_nonce`; with `prefers-reduced-motion`, or without the nonce, they stand still. `pan_event`
  names an event the `PbGraph` hook pushes once each time the person moves the view by hand, by
  dragging the stage or the minimap, so a page that follows the running step can let go; with no
  name, nothing is pushed. A wheel scroll and a zoom push no such event (a zoom has `graph_zoom`).

  An edge is drawn as the kind's `graph edge` says: its `width` (one more when chosen), and its
  `ends` — `:arrow`, an arrowhead where it enters, or `:dots`, no arrowhead and an 11 px ringed
  port at each end, always shown, above the cards. Its line, ends and badge take its tone's
  colours (`MishkaCmsCore.Builder.Kind.Info.edge_tones/1`: `line`, and the badge's `fill`,
  `border` and `ink`); without `edge_colours` the builder draws its plain ones. The badge is a
  24 px pill; the chosen edge's badge has a violet ring and a caret, and a press on it opens the
  edge's right-press menu under it. An editor's chosen edge with no label shows a ghost badge
  (dashed), worded by the kind's `edge_label_component`, so there is always something to press. An
  edge with no label of its own shows its badge unchosen too, for a reader as well, when the module
  of that component answers words for it among its siblings with `label_text/2` (the edge and its
  `siblings`), such as "Otherwise" beside a condition.
  A port is a 24 px press area round its dot; a free port shows on hover and on the chosen card. A
  drag from the port a line starts at draws one more line, so the kind says whether there may be
  two; on a line the person chose it carries that line's end.
  Delete on several chosen containers asks in the canvas's own window (`#pb-graph-ask`), and a
  Layers row the kind keeps where it is says why when it is dragged (`tree_fixed`).

  The keyboard does what the pointer does: every container is a named `group`, and every port,
  line and chosen line's end is a focusable button named for what it joins. Enter on a port draws a
  line: the arrow keys go through the cards the kind would take it to and Enter joins, through the
  same `graph_connect_start` and `graph_connect` a drag pushes; Enter or Space on a line chooses it
  and opens its menu, as a press, a right press or a long press on a phone does, and Enter on one
  of its ends carries that end (`graph_reconnect`). The canvas's note (`aria-live`)
  says each step, in the words of its `data-note-wire-*` attributes.

  `outline/1` is the same graph as a tree: each container on the stage, then what it holds in the
  canvas's order, a container inside it indented one step under it with what it holds in turn, and
  where each container's edges go.

  The right-press menu's own items (rename, duplicate, remove, tidy, fit, add a container) are made
  into their change here; the items the hook does itself (copy, cut, paste, add a step on an
  arrow) never reach the server as menu items. A clipboard event acts on the `ids` the hook sends
  (the containers chosen together), or on what is selected when a shortcut came without them. A
  pasted node is added only when its type is one of the library's entries as this person sees it
  (`MishkaCmsBuilderWeb.Live.KindParts.palette/2`), so a paste never adds a step they could not
  have added by hand. A node put on an edge goes through the kind's `splice/4`, or the builder's
  rule (`MishkaCmsBuilder.Graph.Splice`), as one undo step. An edge's "+" sits at its label's
  place, or halfway between the start of the label's leg and the label when the edge shows one,
  so the two never cover each other. An edge from a container to itself is an arc round its top
  right corner (`MishkaCmsBuilder.Graph.Route.SelfLoop`): its label sits on the arc above the
  box, its "+" on the arc's outer leg, its ends' handles where the arc meets the box, and it has
  no bend handle. On a canvas narrower than 720 px (a container query on
  `#pb-graph`) the minimap hides and only the zoom row stays, so the map never covers the cards.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  @behaviour MishkaCmsBuilderWeb.Canvas

  alias MishkaCmsBuilder.Document
  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Clipboard
  alias MishkaCmsBuilder.Graph.Container
  alias MishkaCmsBuilder.Graph.Edge
  alias MishkaCmsBuilder.Graph.Layout
  alias MishkaCmsBuilder.Graph.Op
  alias MishkaCmsBuilder.Graph.Route
  alias MishkaCmsBuilder.Graph.Scene
  alias MishkaCmsBuilder.Graph.Splice
  alias MishkaCmsBuilderWeb.Live.KindHost
  alias MishkaCmsBuilderWeb.Live.KindParts
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsBuilderWeb.Live.Shell
  alias MishkaCmsCore.Builder.Kind.Info
  alias MishkaCmsCore.Localized
  alias Phoenix.LiveView.JS

  @node_keys ~w(id type label line tone icon data)

  # A marks chip (14 px high) sits this far in from its card's left side and this far over its
  # top edge, so it rests in the padding round the card's text (`marks/1`).
  @mark_in 10
  @mark_up 11

  # How far from an arc's far leg (its label's line) the arc's "+" sits, along its outer leg.
  @plus_under 24

  # The least distance from a line's "+" to either end of the line, in stage px: the "Add the next
  # group" button sits 24 px out of a card's side and is 20 px round, the "+" is 18 px round, so
  # closer than this they overlap and a press takes the button.
  @plus_clear 48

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
  names, or the selected one, or the first (a new container on the stage holding it when there is
  none); a `target` dropped by `PbGraph`
  (`%{"container" => id, "index" => index}`) puts it at that place among what the container holds,
  its nodes and the containers inside it as drawn (`MishkaCmsBuilder.Graph.Op`),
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

  def run(:fit, _session), do: {:push, "pb:graph-fit", %{say: true}}

  def run({:op, :add_container}, %{document: graph, kind: kind, selection: selection}) do
    opts = Keyword.put(Scene.options(kind), :near, selected_container(graph, selection))
    id = Op.new_id("c")
    item = %{id: id, label: new_name(graph)}
    {x, y} = opts[:layout].land(graph, item, opts)

    {:all,
     [
       {:apply, %{kind: :add_container, id: id, item: Map.merge(item, %{x: x, y: y})}},
       {:push, "pb:graph-reveal", %{id: id}}
     ]}
  end

  def run({:op, kind}, %{selection: {_type, id}})
      when kind in [:remove_node, :remove_container, :remove_edge],
      do: {:apply, %{kind: kind, id: id}}

  def run({:add, node, %{"x" => x, "y" => y}}, %{document: graph, kind: kind})
      when is_integer(x) and is_integer(y),
      do: on_stage(node, graph, kind, Keyword.put(Scene.options(kind), :at, {x, y}))

  def run({:add, node, %{"container" => container} = at}, _session) when is_binary(container),
    do:
      shown(
        {:apply, %{kind: :add_node, container: container, item: node, index: at["index"]}},
        container
      )

  def run({:add, node, target}, %{document: graph, selection: selection, kind: kind}) do
    case target || selected_container(graph, selection) || first_container(graph) do
      nil ->
        on_stage(node, graph, kind, Scene.options(kind))

      container ->
        shown({:apply, %{kind: :add_node, container: container, item: node}}, container)
    end
  end

  def run(_run, _session), do: :none

  # A new container on the stage holding `node`, where the layout lands it (`opts[:at]` when given).
  defp on_stage(node, graph, kind, opts) do
    id = Op.new_id("c")
    group = %{id: id, label: new_name(graph)}
    {x, y} = opts[:layout].land(graph, group, opts)
    group = Map.merge(group, %{x: x, y: y})

    w = Op.words(kind)

    shown(
      {:apply_all,
       [%{kind: :add_container, item: group}, %{kind: :add_node, container: id, item: node}],
       Localized.plain("default", gettext_noop("Added a {$container} with a {$node}"),
         container: w.container,
         node: w.node
       )},
      id
    )
  end

  # A change that adds to the container `id`, then that container brought into view, the least
  # scroll it takes (`pb:graph-reveal`).
  defp shown(change, id), do: {:all, [change, {:push, "pb:graph-reveal", %{id: id}}]}

  # A new container's name, one no other container has: "New group", then "New group 2", …
  defp new_name(graph) do
    taken = MapSet.new(graph.containers, & &1.label)
    first = gettext("New group")

    more =
      2
      |> Stream.iterate(&(&1 + 1))
      |> Stream.map(&Localized.plain("default", gettext_noop("New group {$number}"), number: &1))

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
      with the lines of their edges there (`MishkaCmsBuilder.Graph.Scene.around/4`)
      and with where the release would put the containers that come too near another
      (`lands`, the `place` ops of `MishkaCmsBuilder.Graph.Layout.settled/3`), as
      `%{routes: %{edge_id => %{d, points, label}}, lands: %{id => [x, y]}, seq}`, and changes
      nothing;
    * `graph_place` — a container let go at `x`, `y`, from the stage's zero point;
    * `graph_move` — a node let go on a container, at `index` among what it holds, its nodes and
      the containers inside it as drawn (last without one);
    * `graph_connect_start` — a line pressed out of the port of `from`: answers the hook with
      the `targets` the kind would take a line to, each tried as the kind's `new_edge/4` and
      `check/3` say, without changing anything, and the `refused` ones by id with the kind's
      reason, for the drop pill;
    * `graph_connect` — the line let go on the card `to`: the edge the kind's `new_edge/4` makes
      (a plain `%{from, to}` when it has none, never one from a card to itself), chosen and its
      menu opened at once (`pb:graph-line-menu`, `id`, `fresh`: the focus starts in a text
      field item there, to name the line), its ops, the window it opens with
      `%{from, to}`, or its refusal;
    * `graph_place_many` — several containers let go together, `places` a list of `id`, `x`, `y`:
      one undo step; an id that is no container is left out;
    * `graph_remove_many` — Delete on several chosen parts, `ids` (containers and nodes): the
      nodes first, then each container after those inside it, one undo step;
    * `graph_nest` — the container `id` held over the container `container` and let go there:
      it goes inside it, at `index` among what that one holds when given (last when not); with
      `container` empty and an `x`, `y`, it comes out onto the stage at that place, as one undo
      step;
    * `graph_nest_targets` — a container dragged and held: answers the hook with the `targets`
      it may go into, each tried through the document and `check/3` without changing anything, so
      only those are lit;
    * `graph_reconnect` — the `end` (`"from"` or `"to"`) of the edge `id` carried to the card
      `to`: one `:set_edge`, through the kind's `check/3` like any change;
    * `remove` — Delete on what is selected (`removal/3`); a node or container with one edge
      coming in and one going out leaves them joined, the incoming one carried on to where the
      outgoing one went, as one undo step, when the kind's `check/3` takes the joined edge; a
      node that is the last thing its container holds takes the container with it when the
      kind's document module says so (`remove_emptied?/3`), and a toast says what went, with
      Undo;
    * `graph_insert` (`edge`, `entry`) and `graph_splice` (`edge`, `node`) — a library entry, or
      a node already on the canvas, put on an edge: the kind's `splice/4`, or the builder's rule
      (`MishkaCmsBuilder.Graph.Splice`), one undo step, the new card chosen and brought into view;
    * `graph_quick_add` (`entry`, `x`, `y`) — a new container at the nearest free place to the
      point, holding the step; `graph_add_after` (`container`, `entry`) — a new container beside
      `container`, joined from it by a plain edge; `graph_quick_entries` — answers the library's
      entries this person may add, for quick add's search;
    * `graph_ctx_menu` (`type`, and `id` for a part) — answers the right-press menu's items for a
      node, a container, an edge or the canvas: the builder's and those on
      `builder:context:actions` whose `config.shown` lets them show for that part
      (`MishkaCmsBuilderWeb.Live.KindParts.shown_for?/2`), as `items`: entries of `kind`
      `"item"` (`key`, `label`, `icon` as `Panels.icon_shapes/1`, `shortcut`, `meta`, `tone`
      `"default"` or `"danger"`, `colour`, the line colour of the edge tone its `config.tone`
      names, `checked`, `choice`, `choices` (`id`, `label`, from `config.choices`, see
      `MishkaCmsBuilderWeb.Live.KindParts.choices/2`, each with the `colour` of the edge tone it
      names), `as` (`"field"` when `config.input` is `:text`: a text field opening with `picked`,
      `placeholder`, its `choices` as chips that fill it, Enter runs the item with `name`;
      `"colour"` when it is `:colour`: a colour field opening with `picked`, a pick runs it with
      `colour`, `"#rrggbb"`; `"dots"` when `config.choices_as` is `:dots`, a row of colour dots,
      with one more for a line of a colour of its own; else `"items"`), `picked`
      (`KindParts.picked/2`), `placeholder` (`config.placeholder`), `disabled`), `"heading"`
      (`label`) and
      `"separator"`, one section per item `group`, and the `check` mark's shapes; an edge's
      menu opens with a `"title"` (`label`, "From A to B"), and leaves out "Reset the route"
      while the line has no route drawn by hand. `choice` marks one of a set (a line's kinds):
      an item whose `config` has `checked`, unless its `config.choice` says otherwise, shown as a
      radio item, checked or not; `ctx` with a
      builder item (`rename`, `duplicate`, `remove`, `tidy`, `fit`, `add_container`) makes it;
    * `graph_copy` (`ids`) — hands the host the parts, what they hold and the edges among them
      to keep as the page's clipboard (`{:clip, kept, outcome}`) and answers only an opaque `clip`
      id and the counts;
      `graph_paste` (`clip`, `x`, `y`, `into`) adds that copy again (new ids where theirs are
      taken, as they were after a cut), every node checked against the library this person may
      add from and the kind's `new_node/3` (`copy_of`), so a copy the browser makes up, or a step
      they may not add, is refused with a sentence; `graph_remove` (`ids`) removes them, steps
      first; `graph_duplicate` (`ids`) pastes a copy 24 px off;
    * `tree_rename` (`id`, `value`) and `tree_drop` (`type`, `id`, `parent`, `index`) — the Layers
      tab's rename and drag: one `rename`, `move_node` or `nest`; `tree_fixed` (`id`) — a row the
      kind keeps where it is was dragged: answers the `note` the kind's `check/3` refuses its move
      with (`nil` when it gave no words), and changes nothing;
    * `graph_group` (`ids`, ⌘G) — the chosen steps or groups, side by side in one container or
      all on the stage, put in a new group at the place of the first of them, in their order, as
      one undo step; the new group is chosen;
    * `graph_ungroup` (`id`, ⌘⇧G) — a group inside another gives what it holds to that one, at
      its own place and in its order, and goes, as one undo step; a group on the stage that holds
      only groups lets them out onto the stage where it stood;
    * `graph_step` (`id`, `to`) — Enter (`"in"`) chooses the first of what a group holds,
      Shift+Enter (`"out"`) the group a step or group sits in;
    * `graph_goto` (`id`) — a mark's target: chooses that node or group and scrolls it into view
      (`pb:graph-reveal`); an id that names no part does nothing.
  """
  @impl MishkaCmsBuilderWeb.Canvas
  def event("graph_drag", %{"ids" => ids, "dx" => dx, "dy" => dy} = params, session, scene, _ctx)
      when is_list(ids) and is_number(dx) and is_number(dy) do
    graph = session.document
    opts = Scene.options(session.kind)

    moved =
      for id <- ids,
          %Container{parent: nil, x: x, y: y} <- [Graph.get(graph, id)],
          into: %{},
          do: {id, {x + dx, y + dy}}

    routes = Scene.around(scene, graph, moved, opts)

    {:reply,
     %{
       routes: Map.new(routes, fn {id, route} -> {id, drawn(route)} end),
       lands: lands(graph, released(graph, scene, ids, {dx, dy}), opts),
       seq: params["seq"]
     }}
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

  def event("remove", _params, %{selection: {type, id}} = session, _scene, ctx),
    do: removed(session, type, id, ctx)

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

    verdicts = for to <- targets, do: {to, verdict(session, from, to, ctx)}

    {:reply,
     %{
       targets: for({to, :ok} <- verdicts, do: to),
       refused: for({to, {:refused, why}} <- verdicts, is_binary(why), into: %{}, do: {to, why})
     }}
  end

  def event("graph_connect", %{"from" => from, "to" => to}, session, _scene, ctx)
      when is_binary(from) and is_binary(to) do
    case Info.graph_connect!(session.kind) && new_edge(session, from, to, ctx) do
      false -> {:error, gettext("Lines are not drawn by hand on this canvas.")}
      {:ok, edge} -> hand_drawn(Map.merge(%{id: Op.new_id("e"), from: from, to: to}, edge))
      {:ops, ops, label} -> {:apply_all, ops, label}
      {:window, module} -> {:window, module, %{from: from, to: to}}
      {:error, sentence} -> {:error, sentence}
    end
  end

  def event("graph_place_many", %{"places" => places}, session, _scene, _ctx)
      when is_list(places) do
    ops =
      for %{"id" => id, "x" => x, "y" => y} <- places,
          is_integer(x) and is_integer(y),
          match?(%Container{}, Graph.get(session.document, id)),
          do: %{kind: :place, id: id, x: x, y: y}

    w = Op.words(session.kind)

    many(
      ops,
      &gettext(
        ".input {$count :number}\n.match $count\none {{Moved a {$container}}}\n* {{Moved {$count} {$containers}}}",
        container: w.container,
        containers: w.containers,
        count: &1
      )
    )
  end

  def event("graph_remove_many", %{"ids" => ids}, session, _scene, _ctx) when is_list(ids) do
    items =
      for id <- Enum.uniq(ids), is_binary(id), item = Graph.get(session.document, id), do: item

    nodes = for %Graph.Node{id: id} <- items, do: %{kind: :remove_node, id: id}

    containers =
      for %Container{id: id} <- inner_first(session.document, items),
          do: %{kind: :remove_container, id: id}

    many(nodes ++ containers, &removed_words(&1, nodes, Op.words(session.kind)))
  end

  def event("graph_nest_targets", %{"id" => id}, session, _scene, ctx) when is_binary(id) do
    targets =
      for %{id: other} <- session.document.containers,
          other != id,
          dry?(session, [%{kind: :nest, id: id, container: other}], ctx),
          do: other

    {:reply, %{targets: targets}}
  end

  def event("graph_nest", %{"id" => id} = params, session, _scene, _ctx) do
    nest = %{kind: :nest, id: id, container: params["container"] || "", index: params["index"]}

    case params do
      %{"x" => x, "y" => y} when is_integer(x) and is_integer(y) ->
        {:apply_all, [nest, %{kind: :place, id: id, x: x, y: y}],
         Op.label(nest, Op.words(session.kind))}

      _inside ->
        {:apply, nest}
    end
  end

  def event(
        "graph_reconnect",
        %{"id" => id, "end" => end_, "to" => to} = params,
        session,
        _scene,
        _ctx
      )
      when end_ in ["from", "to"] and is_binary(to) do
    moved = %{kind: :set_edge, id: id, item: %{end_ => to}}

    case pinned_side(session, params["side"]) do
      nil ->
        {:apply, moved}

      side ->
        {:apply_all, [moved, %{kind: :set_data, id: id, path: ["route", end_], value: side}],
         Op.label(moved, Op.words(session.kind))}
    end
  end

  def event("graph_route", %{"id" => id, "end" => end_, "side" => side}, session, _scene, _ctx)
      when end_ in ["from", "to"] do
    case pinned_side(session, side) do
      nil -> :none
      side -> routed(session, id, [end_], side)
    end
  end

  def event("graph_route", %{"id" => id, "bend" => by}, session, _scene, _ctx)
      when is_integer(by) do
    case Enum.find(session.document.edges, &(&1.id == id)) do
      nil -> :none
      edge -> routed(session, id, ["bend"], (Route.route_of(edge)["bend"] || 0) + by)
    end
  end

  def event("graph_insert", %{"edge" => edge, "entry" => key}, session, _scene, ctx)
      when is_binary(edge) and is_binary(key) do
    with {:ok, node} <- entry_node(session, key, ctx) do
      splice(session, node, edge, ctx)
    end
  end

  def event("graph_splice", %{"edge" => edge, "node" => node}, session, _scene, ctx)
      when is_binary(edge) and is_binary(node),
      do: splice(session, node, edge, ctx)

  def event("graph_quick_add", %{"entry" => key, "x" => x, "y" => y}, session, _scene, ctx)
      when is_binary(key) and is_integer(x) and is_integer(y) do
    with {:ok, node} <- entry_node(session, key, ctx) do
      revealed(run({:add, node, %{"x" => x, "y" => y}}, session))
    end
  end

  def event("graph_add_after", %{"container" => from, "entry" => key}, session, _scene, ctx)
      when is_binary(from) and is_binary(key) do
    with {:ok, node} <- entry_node(session, key, ctx) do
      after_ops(session, from, node)
    end
  end

  def event("graph_quick_entries", _params, session, _scene, ctx) do
    entries =
      for {_tab, _label, entries} <- KindParts.palette(session.kind, ctx),
          entry <- entries,
          entry.config[:pick] != false,
          do: %{
            key: entry.key,
            label: translate(entry.label),
            line: translate(entry.config[:line]),
            section: translate(entry.config[:section_label]),
            words: translate(entry.config[:words])
          }

    {:reply, %{entries: entries}}
  end

  def event("graph_ctx_menu", %{"type" => where} = params, session, _scene, ctx)
      when where in ~w(node container edge canvas) do
    where = String.to_existing_atom(where)

    actions =
      Enum.filter(KindParts.context_actions(session.kind, ctx.actor), &KindParts.on?(&1, where))

    target = menu_target(actions, where, params["id"], session, ctx)
    tones = Info.edge_tones(session.kind)

    items =
      for action <- actions,
          own_shown?(action, where, params["id"], session),
          KindParts.shown_for?(action, target),
          do: menu_item(action, where, target, tones)

    entries = menu_title(where, params["id"], session) ++ menu_entries(items)

    {:reply, %{items: entries, check: Panels.icon_shapes("check")}}
  end

  def event("graph_copy", params, session, _scene, _ctx) do
    {id, clip} = kept = keep_clip(session, chosen(params, session))

    {:clip, kept,
     {:reply, %{clip: id, containers: length(clip.containers), nodes: length(clip.nodes)}}}
  end

  def event("graph_cut", params, session, scene, ctx) do
    ids = chosen(params, session)
    {:clip, keep_clip(session, ids), event("graph_remove", %{"ids" => ids}, session, scene, ctx)}
  end

  def event("graph_select_all", _params, session, _scene, _ctx),
    do: {:push, "pb:graph-choose", %{ids: Enum.map(Graph.top(session.document), & &1.id)}}

  def event("graph_remove", %{"ids" => ids}, session, _scene, _ctx) when is_list(ids) do
    clip = Clipboard.copy(session.document, Enum.filter(ids, &is_binary/1))
    nodes = for %{id: id} <- clip.nodes, do: %{kind: :remove_node, id: id}

    containers =
      for %{id: id} <- Enum.reverse(clip.containers), do: %{kind: :remove_container, id: id}

    many(
      nodes ++ containers,
      &gettext(
        ".input {$count :number}\n.match $count\none {{Cut a part}}\n* {{Cut {$count} parts}}",
        count: &1
      )
    )
  end

  def event("graph_paste", params, session, _scene, ctx) do
    at =
      case params do
        %{"x" => x, "y" => y} when is_integer(x) and is_integer(y) -> {x, y}
        _nowhere -> nil
      end

    case {params["clip"], ctx[:clip]} do
      {wanted, {id, clip}} when wanted in [nil, id] ->
        session.document
        |> Clipboard.paste(clip,
          at: at,
          shift: 24,
          into: params["into"] || selected_container(session.document, session.selection),
          fresh: fresh(session, ctx),
          allowed: allowed(session, ctx),
          words: Op.words(session.kind)
        )
        |> pasted()

      _none ->
        {:error, gettext("There is nothing to paste. Copy a part on this canvas first.")}
    end
  end

  def event("graph_duplicate", params, session, _scene, ctx) do
    ids = chosen(params, session)
    clip = Clipboard.copy(session.document, ids)
    into = for %{"container" => container} <- [dumped_node(session, ids)], do: container

    session.document
    |> Clipboard.paste(clip,
      shift: 24,
      into: List.first(into),
      fresh: fresh(session, ctx),
      allowed: allowed(session, ctx),
      words: Op.words(session.kind),
      verb: :duplicated
    )
    |> pasted()
  end

  def event("ctx", %{"action" => action} = params, session, _scene, ctx) do
    target =
      case params do
        %{"type" => type, "id" => id} when type in ~w(node container edge) and is_binary(id) ->
          {String.to_existing_atom(type), id}

        _canvas ->
          nil
      end

    context(action, target, params, session, ctx)
  end

  def event("graph_group", %{"ids" => ids}, session, _scene, _ctx) when is_list(ids),
    do: grouped(session, ids)

  def event("graph_ungroup", %{"id" => id}, session, _scene, _ctx) when is_binary(id),
    do: ungrouped(session, id)

  def event("graph_step", %{"id" => id, "to" => to}, session, _scene, _ctx)
      when is_binary(id) and to in ~w(in out),
      do: stepped(session.document, id, to)

  def event("graph_goto", %{"id" => id}, session, _scene, _ctx) when is_binary(id),
    do: chosen_part(Graph.get(session.document, id))

  def event("tree_rename", %{"id" => id, "value" => value}, session, _scene, _ctx)
      when is_binary(id) and is_binary(value) do
    case {String.trim(value), Graph.get(session.document, id)} do
      {"", _item} -> {:error, gettext("A name cannot be empty.")}
      {_label, nil} -> {:error, gettext("That is no longer on the canvas.")}
      {label, %{label: label}} -> :none
      {label, _item} -> {:apply, %{kind: :rename, id: id, label: label}}
    end
  end

  def event("tree_drop", %{"id" => id} = params, session, _scene, _ctx) when is_binary(id) do
    parent = if params["parent"] in [nil, ""], do: nil, else: params["parent"]
    index = params["index"]

    case Graph.get(session.document, id) do
      %Graph.Node{} when is_binary(parent) ->
        {:apply, %{kind: :move_node, id: id, container: parent, index: index}}

      %Graph.Node{} ->
        {:error, gettext("A step goes inside a group.")}

      %Container{parent: ^parent} ->
        :none

      %Container{} ->
        {:apply, %{kind: :nest, id: id, container: parent || ""}}

      nil ->
        {:error, gettext("That is no longer on the canvas.")}
    end
  end

  def event("tree_fixed", %{"id" => id}, %{document: %Graph{} = graph} = session, _scene, ctx)
      when is_binary(id) do
    note =
      with {node, index} <- Enum.find(placed_nodes(graph), fn {node, _index} -> node.id == id end),
           op = %{kind: :move_node, id: id, container: node.container, index: index},
           {:refused, sentence} when is_binary(sentence) <- tried(session, [op], ctx) do
        sentence
      else
        _none -> nil
      end

    {:reply, %{note: note}}
  end

  def event(_event, _params, _session, _scene, _ctx), do: :unhandled

  defp context("rename", {_type, id}, %{"value" => value}, session, ctx),
    do: event("tree_rename", %{"id" => id, "value" => value}, session, nil, ctx)

  defp context("duplicate", {_type, id}, _params, session, ctx),
    do: event("graph_duplicate", %{"ids" => [id]}, session, nil, ctx)

  defp context("remove", {type, id}, _params, session, ctx),
    do: removed(session, type, id, ctx)

  defp context("group", {type, id}, params, session, _ctx) when type in [:node, :container] do
    ids =
      case params["ids"] do
        [_ | _] = ids -> if id in ids, do: ids, else: [id]
        _one -> [id]
      end

    grouped(session, ids)
  end

  defp context("ungroup", {:container, id}, _params, session, _ctx), do: ungrouped(session, id)

  defp context("into", {:container, id}, _params, session, _ctx),
    do: stepped(session.document, id, "in")

  defp context("out", {_type, id}, _params, session, _ctx),
    do: stepped(session.document, id, "out")

  defp context("reset_route", {_type, id}, _params, session, _ctx) do
    route = session.document.edges |> Enum.find(%{}, &(&1.id == id)) |> Route.route_of()

    case map_size(route) do
      0 ->
        :none

      _set ->
        w = Op.words(session.kind)

        {:apply_all, [%{kind: :set_data, id: id, path: ["route"], value: nil}],
         Localized.plain("default", gettext_noop("Reset a {$edge}'s route"), edge: w.edge)}
    end
  end

  defp context("tidy", _target, _params, session, _ctx),
    do: run(:tidy, %{document: session.document, kind: session.kind})

  defp context("fit", _target, _params, _session, _ctx), do: run(:fit, nil)

  defp context("add_container", _target, params, session, _ctx) do
    case params do
      %{"x" => x, "y" => y} when is_integer(x) and is_integer(y) ->
        opts = Keyword.put(Scene.options(session.kind), :at, {x, y})
        item = %{id: Op.new_id("c"), label: new_name(session.document)}
        {x, y} = opts[:layout].land(session.document, item, opts)
        shown({:apply, %{kind: :add_container, item: Map.merge(item, %{x: x, y: y})}}, item.id)

      _anywhere ->
        run({:op, :add_container}, session)
    end
  end

  defp context(_action, _target, _params, _session, _ctx), do: :none

  defp dumped_node(session, [id]) do
    case Graph.get(session.document, id) do
      %Graph.Node{container: container} -> %{"container" => container}
      _other -> %{}
    end
  end

  defp dumped_node(_session, _ids), do: %{}

  defp pasted({:ops, ops, label}), do: revealed({:apply_all, ops, label})
  defp pasted({:error, sentence}), do: {:error, sentence}

  defp menu_item(action, where, target, tones) do
    own_colour(%{
      kind: "item",
      key: action.key,
      label: translate(action.label),
      icon: Panels.icon_shapes(action.icon),
      colour: menu_colour(tones, action.config[:tone]),
      shortcut: action.shortcut || shortcut(action.key),
      meta: translate(action.config[:meta]),
      tone: (action.group == "danger" && "danger") || "default",
      checked: KindParts.flag?(action, :checked, target),
      choice: choice?(action),
      choices: menu_choices(action, target, tones),
      as: drawn_as(action.config),
      picked: KindParts.picked(action, target),
      placeholder: translate(action.config[:placeholder]),
      disabled: KindParts.flag?(action, :disabled, target),
      section: menu_section(action, where)
    })
  end

  # How the menu draws an item: a row of colour dots, a text field over its choices as chips, a
  # colour field, or a plain item (a submenu when it has several choices).
  defp drawn_as(%{input: :text}), do: "field"
  defp drawn_as(%{input: :colour}), do: "colour"
  defp drawn_as(%{choices_as: :dots}), do: "dots"
  defp drawn_as(_config), do: "items"

  # A row of dots on a line of a colour of its own shows that colour as one more dot, picked.
  defp own_colour(%{as: "dots", picked: picked, choices: choices} = item) do
    case Edge.hex?(picked) and not Enum.any?(choices, &(&1.id == picked)) do
      true ->
        own = %{id: picked, label: picked, colour: picked, ink: KindParts.ink_on(picked)}
        %{item | choices: choices ++ [own]}

      false ->
        item
    end
  end

  defp own_colour(item), do: item

  # One of a set of choices (a line's kinds): an item whose `config` asks whether it is checked,
  # unless it says otherwise with `choice`. Every one shows checked or not, so a screen reader
  # reads the set as radio items.
  defp choice?(%{config: %{choice: choice}}) when is_boolean(choice), do: choice
  defp choice?(%{config: %{} = config}), do: is_map_key(config, :checked)
  defp choice?(_action), do: false

  # A builder item that does nothing on the part pressed is left out: "Reset the route" on a
  # line with no route drawn by hand.
  defp own_shown?(%{key: "reset_route"}, :edge, id, session) when is_binary(id),
    do: session.document.edges |> Enum.find(%{}, &(&1.id == id)) |> Route.route_of() != %{}

  defp own_shown?(_action, _where, _id, _session), do: true

  # A line's menu opens with which line it is, in the words its line reads with.
  defp menu_title(:edge, id, session) when is_binary(id) do
    case Enum.find(session.document.edges, &(&1.id == id)) do
      %{from: from, to: to} ->
        graph = session.document

        [
          %{
            kind: "title",
            label:
              gettext("From {$from} to {$to}",
                from: target_label(graph, from),
                to: target_label(graph, to)
              )
          }
        ]

      nil ->
        []
    end
  end

  defp menu_title(_where, _id, _session), do: []

  # The line colour of the edge tone an item names (`config.tone`, as a string or as one of the
  # kind's own tones, or a `"#rrggbb"` colour itself), so an item that makes a line of that tone
  # shows it; `nil` for any other.
  defp menu_choices(action, target, tones) do
    for %{tone: tone} = choice <- KindParts.choices(action, target),
        do: choice |> Map.delete(:tone) |> Map.put(:colour, menu_colour(tones, tone))
  end

  defp menu_colour(_tones, nil), do: nil

  defp menu_colour(tones, tone) do
    case Edge.hex?(tone) do
      true ->
        tone

      false ->
        Enum.find_value(tones, fn {name, colours} ->
          to_string(name) == to_string(tone) && colours.line
        end)
    end
  end

  # On the bare canvas Paste adds, so it sits with Add a group.
  defp menu_section(%{key: "paste"}, :canvas), do: "add"
  defp menu_section(%{group: group}, _where) when is_binary(group), do: group
  defp menu_section(_action, _where), do: "more"

  # The menu's entries: each section's items in the order its first item comes, a section the
  # builder or a plugin titles under its heading, and a separator between two sections.
  defp menu_entries(items) do
    items
    |> Enum.map(& &1.section)
    |> Enum.uniq()
    |> Enum.map(fn section ->
      inside = for item <- items, item.section == section, do: Map.delete(item, :section)
      menu_heading(section) ++ inside
    end)
    |> Enum.intersperse([%{kind: "separator"}])
    |> Enum.concat()
  end

  defp menu_heading(section) when section in ~w(edit clipboard danger more), do: []
  defp menu_heading("add"), do: [%{kind: "heading", label: gettext("Add")}]
  defp menu_heading("arrange"), do: [%{kind: "heading", label: gettext("Arrange")}]
  defp menu_heading("view"), do: [%{kind: "heading", label: gettext("View")}]
  defp menu_heading(group), do: [%{kind: "heading", label: translate(group)}]

  # The pressed part, with the document as plain data, read only when an item asks for it.
  defp menu_target(actions, where, id, session, ctx) do
    case Enum.any?(actions, &asks?/1) do
      true ->
        %{type: where, id: id, document: session.document_module.dump(session.document), ctx: ctx}

      false ->
        %{type: where, id: id, document: nil, ctx: ctx}
    end
  end

  # Whether an item asks a function of the pressed part: whether it shows, is checked or is off.
  defp asks?(%{config: config}) when is_map(config),
    do:
      Enum.any?(
        [:shown, :checked, :disabled, :choices, :picked],
        &match?({_module, _function}, config[&1])
      )

  defp asks?(_action), do: false

  defp revealed({:apply_all, _ops, _label} = apply),
    do: {:all, [apply, {:push, "pb:graph-reveal", %{selected: true}}]}

  defp revealed(other), do: other

  # A splice chooses the group it put on the line, not the line that was pressed.
  defp chose_added({:apply_all, ops, _label} = apply) do
    case Enum.find_value(ops, &added_container/1) do
      nil ->
        revealed(apply)

      id ->
        {:all,
         [apply, {:select, {:container, id}}, {:push, "pb:graph-reveal", %{selected: true}}]}
    end
  end

  defp added_container(%{kind: :add_container, item: %{id: id}}), do: id
  defp added_container(%{"kind" => "add_container", "item" => %{"id" => id}}), do: id
  defp added_container(_op), do: nil

  defp fresh(session, ctx) do
    document = Info.editor_document!(session.kind)

    case function_exported?(document, :new_node, 3) do
      false ->
        &Clipboard.fresh/1

      true ->
        dumped = session.document_module.dump(session.document)
        &kind_copy(document, &1, dumped, ctx)
    end
  end

  defp chosen(%{"ids" => ids}, _session) when is_list(ids), do: Enum.filter(ids, &is_binary/1)
  defp chosen(_params, %{selection: {_type, id}}), do: [id]
  defp chosen(_params, _session), do: []

  defp keep_clip(session, ids), do: {Op.new_id("clip"), Clipboard.copy(session.document, ids)}

  defp kind_copy(document, node, dumped, ctx) do
    copy =
      for {key, value} <- node, key in @node_keys, into: %{} do
        {String.to_existing_atom(key), value}
      end

    case document.new_node(Map.put(copy, :copy_of, node["id"]), dumped, ctx) do
      {:ok, made} -> node |> Clipboard.fresh() |> Map.merge(stringed(made))
      {:error, sentence} -> {:error, sentence}
      _ops -> Clipboard.fresh(node)
    end
  end

  defp allowed(session, ctx) do
    types =
      for {_tab, _label, entries} <- KindParts.palette(session.kind, ctx),
          entry <- entries,
          type = entry.config[:type],
          into: MapSet.new(),
          do: to_string(type)

    fn node ->
      case MapSet.member?(types, to_string(node["type"])) do
        true ->
          :ok

        false ->
          {:error, gettext("{$step} cannot be added here.", step: node["label"] || node["type"])}
      end
    end
  end

  defp stringed(map), do: Map.new(map, fn {key, value} -> {to_string(key), value} end)

  defp entry_node(session, key, ctx) do
    entry =
      Enum.find_value(KindParts.palette(session.kind, ctx), fn {_tab, _label, entries} ->
        Enum.find(entries, &(&1.key == key))
      end)

    document = Info.editor_document!(session.kind)

    case entry &&
           document.new_node(entry.config, session.document_module.dump(session.document), ctx) do
      nil -> {:error, gettext("That is no longer in the library.")}
      {:ok, node} -> {:ok, node}
      {:ops, ops, label} -> {:apply_all, ops, label}
      {:error, sentence} -> {:error, sentence}
    end
  end

  defp splice(session, what, edge, ctx) do
    document = Info.editor_document!(session.kind)

    answer =
      case function_exported?(document, :splice, 4) do
        true ->
          dumped = session.document_module.dump(session.document)
          plain = Enum.find(dumped.edges, &(&1.id == edge))

          case plain do
            nil -> {:error, gettext("That line is no longer on the canvas.")}
            plain -> document.splice(what, plain, dumped, ctx)
          end

        false ->
          Splice.ops(session.document, what, edge, Scene.options(session.kind))
      end

    case answer do
      {:ops, ops, label} ->
        {:all,
         [
           chose_added({:apply_all, ops, label}),
           {:then, fn -> Splice.spliced(session.kind, session.resource_id, edge) end}
         ]}

      {:error, sentence} ->
        {:error, sentence}
    end
  end

  defp after_ops(session, from, node) do
    graph = session.document

    case Graph.get(graph, from) do
      %Container{} ->
        opts = Keyword.put(Scene.options(session.kind), :near, from)
        id = Op.new_id("c")
        node_id = with id when id in [nil, ""] <- stringed(node)["id"], do: Op.new_id("n")
        item = %{id: id, label: new_name(graph)}
        {x, y} = opts[:layout].land(graph, item, opts)

        {start, finish} =
          case Info.graph_edges_join!(session.kind) do
            :nodes -> {last_node(graph, from), node_id}
            :containers -> {from, id}
          end

        joined =
          for start when is_binary(start) <- [start],
              do: %{kind: :add_edge, item: %{from: start, to: finish}}

        container = %{kind: :add_container, item: Map.merge(item, %{x: x, y: y})}
        placed = %{kind: :add_node, container: id, item: Map.put(stringed(node), "id", node_id)}

        ops =
          case finish == node_id do
            true -> [container, placed | joined]
            false -> [container | joined] ++ [placed]
          end

        w = Op.words(session.kind)

        revealed(
          {:apply_all, ops,
           Localized.plain("default", gettext_noop("Added a {$container} after another"),
             container: w.container
           )}
        )

      _gone ->
        {:error, gettext("That is no longer on the canvas.")}
    end
  end

  defp last_node(graph, container) do
    case graph |> Graph.nodes_of(container) |> List.last() do
      nil -> nil
      node -> node.id
    end
  end

  # A side the kind's ports allow, by its name, or `nil`.
  defp pinned_side(session, side) when is_binary(side) do
    Enum.find_value(Info.graph_ports!(session.kind)[:sides], fn allowed ->
      if Atom.to_string(allowed) == side, do: side
    end)
  end

  defp pinned_side(_session, _side), do: nil

  # One `set_data` on the edge's route, one undo step in the kind's word for an edge.
  defp routed(session, id, path, value) do
    w = Op.words(session.kind)

    {:apply_all, [%{kind: :set_data, id: id, path: ["route" | path], value: value}],
     Localized.plain("default", gettext_noop("Moved a {$edge}'s route"), edge: w.edge)}
  end

  defp shortcut("copy"), do: "⌘C"
  defp shortcut("cut"), do: "⌘X"
  defp shortcut("paste"), do: "⌘V"
  defp shortcut("duplicate"), do: "⌘D"
  defp shortcut("code"), do: "⌘/"
  defp shortcut("remove"), do: "⌫"
  defp shortcut("rename"), do: "F2"
  defp shortcut("group"), do: "⌘G"
  defp shortcut("ungroup"), do: "⇧⌘G"
  defp shortcut("into"), do: "↵"
  defp shortcut("out"), do: "⇧↵"
  defp shortcut("fit"), do: "⇧1"
  defp shortcut(_key), do: nil

  defp translate(text) when is_binary(text), do: Gettext.gettext(MishkaCmsCore.Gettext, text)
  defp translate(other), do: other

  # Several ops as one undo step named by how many there are.
  # The containers among `items`, each after those inside it, so one removed with another inside
  # it finds the inner one gone already.
  defp inner_first(graph, items) do
    items
    |> Enum.filter(&match?(%Container{}, &1))
    |> Enum.sort_by(&depth(graph, &1), :desc)
  end

  defp depth(graph, %Container{parent: parent}) when is_binary(parent),
    do: 1 + depth(graph, Graph.get(graph, parent))

  defp depth(_graph, _top), do: 0

  defp removed_words(count, [], w),
    do:
      gettext(
        ".input {$count :number}\n.match $count\none {{Removed a {$container}}}\n* {{Removed {$count} {$containers}}}",
        container: w.container,
        containers: w.containers,
        count: count
      )

  defp removed_words(count, _nodes, _w),
    do:
      gettext(
        ".input {$count :number}\n.match $count\none {{Removed a part}}\n* {{Removed {$count} parts}}",
        count: count
      )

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
  # A line drawn by hand is chosen and its menu opened at once (`pb:graph-line-menu`), so what it
  # is (a kind's success or failure path) is one press away.
  defp hand_drawn(%{id: id} = item),
    do:
      {:all,
       [
         {:apply, %{kind: :add_edge, item: item}},
         {:select, {:edge, id}},
         {:push, "pb:graph-line-menu", %{id: id, fresh: true}}
       ]}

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
  # Whether a line from `from` may end on `to`: `:ok`, or `{:refused, sentence}` with the kind's
  # reason (`nil` when it gave none), which the drop pill says over that card.
  defp verdict(session, from, to, ctx) do
    case new_edge(session, from, to, ctx) do
      {:ok, edge} ->
        tried(session, [%{kind: :add_edge, item: Map.merge(%{from: from, to: to}, edge)}], ctx)

      {:ops, ops, _label} ->
        tried(session, ops, ctx)

      {:window, _module} ->
        :ok

      {:error, sentence} ->
        {:refused, sentence}
    end
  end

  defp dry?(session, ops, ctx), do: tried(session, ops, ctx) == :ok

  # The ops tried on the document without changing it: `:ok`, or `{:refused, sentence}` with the
  # kind's own words when it gave them (`nil` otherwise).
  defp tried(session, ops, ctx) do
    %{document_module: module, kind: kind} = session
    document = Info.editor_document!(kind)

    ops
    |> Enum.reduce_while({:ok, session.document}, fn params, {:ok, graph} ->
      with {:ok, op} <- module.op(params),
           :ok <- document.check(op, module.dump(graph), ctx),
           {:ok, next} <- applied(module.apply_op(op, graph)) do
        {:cont, {:ok, next}}
      else
        {:error, sentence} when is_binary(sentence) -> {:halt, {:refused, sentence}}
        _refused -> {:halt, {:refused, nil}}
      end
    end)
    |> case do
      {:ok, _graph} -> :ok
      refused -> refused
    end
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

  # The ops a release there makes: each container on the stage placed, or the one carried out of the
  # container that holds it, put on the stage.
  defp released(graph, scene, ids, by) do
    case Enum.map(ids, &Graph.get(graph, &1)) do
      [%Container{id: id, parent: parent}] when is_binary(parent) ->
        [%{kind: :nest, id: id, container: ""}, held(id, scene.boxes[id], by)]

      held ->
        for %Container{id: id, parent: nil} = container <- held, do: held(id, container, by)
    end
  end

  defp held(id, %{x: x, y: y}, {dx, dy}),
    do: %{kind: :place, id: id, x: round(x + dx), y: round(y + dy)}

  # Where the layout puts what comes too near another after those ops, `[x, y]` by id.
  defp lands(_graph, [], _opts), do: %{}

  defp lands(graph, ops, opts) do
    graph
    |> Layout.settled(ops, opts)
    |> Enum.drop(length(ops))
    |> Map.new(&{&1.id, [&1.x, &1.y]})
  end

  # GROUPING FROM THE KEYBOARD AND THE MENU. What is grouped sits side by side: every one in the
  # same container (steps and groups alike), or every one a group on the stage.
  defp grouped(%{document: graph, kind: kind}, ids) do
    items = ids |> Enum.uniq() |> Enum.map(&Graph.get(graph, &1))
    homes = items |> Enum.map(&home/1) |> Enum.uniq()
    w = Op.words(kind)
    id = Op.new_id("c")
    label = gettext("Grouped into a {$container}", container: w.container)

    case homes do
      [:none] -> {:error, gettext("Choose steps or groups to group.")}
      [nil] -> grouped_on_stage(graph, items, id, label)
      [parent] when is_binary(parent) -> grouped_inside(graph, parent, items, id, label)
      _apart -> {:error, gettext("Choose steps or groups that sit side by side.")}
    end
  end

  defp grouped_on_stage(graph, items, id, label) do
    containers = Enum.sort_by(items, &{&1.y, &1.x})
    x = containers |> Enum.map(& &1.x) |> Enum.min()
    y = containers |> Enum.map(& &1.y) |> Enum.min()
    group = %{kind: :add_container, item: %{id: id, label: new_name(graph), x: x, y: y}}
    nests = for %{id: inner} <- containers, do: %{kind: :nest, id: inner, container: id}

    chose({:apply_all, [group | nests], label}, id)
  end

  defp grouped_inside(graph, parent, items, id, label) do
    chosen = MapSet.new(items, & &1.id)
    members = Graph.members(graph, parent)
    at = Enum.find_index(members, &MapSet.member?(chosen, &1.id))

    moves =
      members
      |> Enum.filter(&MapSet.member?(chosen, &1.id))
      |> Enum.with_index()
      |> Enum.map(fn {item, index} -> placed(item, id, index) end)

    ops = [
      %{kind: :add_container, item: %{id: id, label: new_name(graph)}},
      %{kind: :nest, id: id, container: parent, index: at} | moves
    ]

    chose({:apply_all, ops, label}, id)
  end

  defp home(%Container{parent: parent}), do: parent
  defp home(%Graph.Node{container: container}) when is_binary(container), do: container
  defp home(_other), do: :none

  # The op that puts a member at `index` among what the container `into` holds.
  defp placed(%Graph.Node{id: id}, into, index),
    do: %{kind: :move_node, id: id, container: into, index: index}

  defp placed(%Container{id: id}, into, index),
    do: %{kind: :nest, id: id, container: into, index: index}

  defp chose(apply, id),
    do: {:all, [apply, {:select, {:container, id}}, {:push, "pb:graph-reveal", %{id: id}}]}

  defp ungrouped(%{document: graph, kind: kind}, id) do
    w = Op.words(kind)
    label = gettext("Ungrouped a {$container}", container: w.container)

    case Graph.get(graph, id) do
      %Container{parent: nil} = group -> ungrouped_on_stage(graph, group, label)
      %Container{parent: parent} -> ungrouped_inside(graph, id, parent, label)
      _other -> {:error, gettext("Choose a group to ungroup.")}
    end
  end

  defp ungrouped_inside(graph, id, parent, label) do
    at = graph |> Graph.members(parent) |> Enum.find_index(&(&1.id == id))

    moves =
      graph
      |> Graph.members(id)
      |> Enum.with_index(at)
      |> Enum.map(fn {item, index} -> placed(item, parent, index) end)

    {:apply_all, moves ++ [%{kind: :remove_container, id: id}], label}
  end

  defp ungrouped_on_stage(graph, %Container{id: id, x: x, y: y}, label) do
    case Graph.nodes_of(graph, id) do
      [] ->
        outs =
          graph
          |> Graph.children(id)
          |> Enum.with_index()
          |> Enum.flat_map(fn {%{id: inner}, index} ->
            [
              %{kind: :nest, id: inner, container: ""},
              %{kind: :place, id: inner, x: x + index * 24, y: y + index * 24}
            ]
          end)

        {:apply_all, outs ++ [%{kind: :remove_container, id: id}], label}

      _steps ->
        {:error, gettext("Steps stay in a group. Ungroup a group that sits inside another.")}
    end
  end

  # Enter goes into a group, to the first of what it holds; Shift+Enter out, to the group it sits in.
  defp stepped(graph, id, "in") do
    case Graph.get(graph, id) do
      %Container{} -> graph |> Graph.members(id) |> List.first() |> chosen_part()
      _other -> :none
    end
  end

  defp stepped(graph, id, "out") do
    case Graph.get(graph, id) do
      %Graph.Node{container: container} when is_binary(container) ->
        chosen_part(Graph.get(graph, container))

      %Container{parent: parent} when is_binary(parent) ->
        chosen_part(Graph.get(graph, parent))

      _other ->
        :none
    end
  end

  defp chosen_part(%Container{id: id}),
    do: {:all, [{:select, {:container, id}}, {:push, "pb:graph-reveal", %{selected: true}}]}

  defp chosen_part(%Graph.Node{id: id}),
    do: {:all, [{:select, {:node, id}}, {:push, "pb:graph-reveal", %{selected: true}}]}

  defp chosen_part(_none), do: :none

  defp removed(session, type, id, ctx) when type in [:node, :container] do
    case removal(session, {type, id}, ctx) do
      %{ops: [op], emptied: nil} ->
        {:apply, op}

      %{ops: ops, label: label, emptied: nil} ->
        {:apply_all, ops, label}

      %{ops: ops, label: label} ->
        said = gettext("{$change}.", change: label)

        {:all,
         [{:apply_all, ops, label}, {:then, fn -> KindHost.flash(:info, said, undo: true) end}]}
    end
  end

  defp removed(_session, type, id, _ctx), do: {:apply, %{kind: remove(type), id: id}}

  @doc """
  What Delete on the node or container of `target` (`{:node, id}` or `{:container, id}`) makes,
  read from the editing `session` and tried through the kind's `check/3` with `ctx`: the `ops`,
  as one undo step named `label`, and the container that went with its last node (`emptied`,
  `nil` when none did).

  When exactly one edge comes into what goes from outside and one goes out (edges between its own
  nodes not counted), the two not joining the same cards already or making a loop, the flow
  heals: the edge coming in is pointed at where the one going out went (keeping its id, its
  branch and the pin of its start), then the item goes. When the kind refuses the joined edge,
  the item goes alone.

  A node that is the only thing its container holds (no other node, no container inside it)
  takes the container with it, healed the same way, when the kind's document module answers
  `remove_emptied?(container, document, ctx)` with `true` for that container (a plain map, as
  `check/3` is handed the document). A container an admin added empty is never removed this way:
  only a Delete on its last node empties it.
  """
  @spec removal(map(), {:node | :container, String.t()}, map()) :: %{
          ops: [map()],
          label: String.t(),
          emptied: Container.t() | nil
        }
  def removal(session, {type, id}, ctx) do
    w = Op.words(session.kind)

    with %Container{} = container <- emptied(session, type, id, ctx),
         both = [%{kind: :remove_node, id: id}, %{kind: :remove_container, id: container.id}],
         true <- dry?(session, both, ctx) do
      label =
        gettext("Removed the {$node} and its empty {$container} {$name}",
          node: w.node,
          container: w.container,
          name: container.label
        )

      gone = gone(session.document, :container, container.id)
      %{ops: healed(session, gone, both, ctx), label: label, emptied: container}
    else
      _alone ->
        remove = %{kind: remove(type), id: id}
        ops = healed(session, gone(session.document, type, id), [remove], ctx)
        %{ops: ops, label: Op.label(remove, w), emptied: nil}
    end
  end

  # The container a Delete on the node `id` empties, when the kind takes it away too.
  defp emptied(%{document: graph, kind: kind}, :node, id, ctx) do
    document = Info.editor_document!(kind)

    with %Graph.Node{container: container} when is_binary(container) <- Graph.get(graph, id),
         [%Graph.Node{id: ^id}] <- Graph.members(graph, container),
         true <- function_exported?(document, :remove_emptied?, 3),
         %Container{} = held <- Graph.get(graph, container),
         true <- document.remove_emptied?(Map.from_struct(held), Graph.dump(graph), ctx) do
      held
    else
      _kept -> nil
    end
  end

  defp emptied(_session, _type, _id, _ctx), do: nil

  # The ops that join the edge coming into `gone` to the one leaving it, then `removes`; just
  # `removes` when there is no such pair or the kind refuses the joined edge.
  defp healed(session, gone, removes, ctx) do
    case bridged(session.document, gone) do
      nil ->
        removes

      ops ->
        case dry?(session, ops ++ removes, ctx) do
          true -> ops ++ removes
          false -> removes
        end
    end
  end

  defp gone(_graph, :node, id), do: MapSet.new([id])

  defp gone(graph, :container, id),
    do: MapSet.new([id | for(node <- Graph.nodes_of(graph, id), do: node.id)])

  defp bridged(graph, gone) do
    into = Enum.filter(graph.edges, &(&1.to in gone and &1.from not in gone))
    out = Enum.filter(graph.edges, &(&1.from in gone and &1.to not in gone))

    case {into, out} do
      {[%{from: from} = into], [%{to: to} = out]} when from != to ->
        case Enum.any?(graph.edges, &(&1.from == from and &1.to == to)) do
          true -> nil
          false -> [%{kind: :set_edge, id: into.id, item: %{to: to}} | rerouted(into, out)]
        end

      _other ->
        nil
    end
  end

  # The joined edge keeps the pin of its start and takes the pin the outgoing edge had at its end;
  # bends drawn for the old way are dropped.
  defp rerouted(into, out) do
    before = Route.route_of(into)

    route =
      before
      |> Map.take(["from"])
      |> Map.merge(Map.take(Route.route_of(out), ["to"]))

    case route == before do
      true -> []
      false -> [%{kind: :set_data, id: into.id, path: ["route"], value: empty_nil(route)}]
    end
  end

  defp empty_nil(map) when map_size(map) == 0, do: nil
  defp empty_nil(map), do: map

  defp remove(:node), do: :remove_node
  defp remove(:container), do: :remove_container
  defp remove(:edge), do: :remove_edge

  @doc """
  The rows of the Layers tab (`MishkaCmsBuilderWeb.Live.KindTree`): every container on the stage
  in the graph's order, then what it holds as the canvas draws it (its nodes, and each container
  inside it at its place among them, `MishkaCmsBuilder.Graph.members/2`), then a "→ target" row
  for each edge that leaves it or one of its nodes. A node's row carries the node as `item`, so the
  tree can draw it with the kind's node component, as its card is drawn; an edge's row carries the
  edge, so the tree can ask the kind for its rule.
  """
  @impl MishkaCmsBuilderWeb.Canvas
  def tree(%Scene{graph: %Graph{} = graph}) do
    kids = Enum.group_by(graph.containers, & &1.parent)
    nodes = Enum.group_by(graph.nodes, & &1.container)
    leaving = Enum.group_by(graph.edges, &owner(graph, &1.from))
    known = %{kids: kids, nodes: nodes, leaving: leaving, graph: graph}

    kids |> Map.get(nil, []) |> Enum.flat_map(&container_rows(known, &1, 0))
  end

  def tree(_scene), do: []

  @doc """
  The nodes the kind keeps where they are: those its `check/3` refuses to move even to the place
  they stand, such as a workflow's trigger. Their Layers rows are not dragged.
  """
  @impl MishkaCmsBuilderWeb.Canvas
  def fixed(%{document: %Graph{} = graph} = session, ctx) do
    for {node, index} <- placed_nodes(graph),
        not dry?(
          session,
          [%{kind: :move_node, id: node.id, container: node.container, index: index}],
          ctx
        ),
        do: node.id
  end

  def fixed(_session, _ctx), do: []

  # Every node in a container with its place among what the container holds: the index a move
  # to where it stands names.
  defp placed_nodes(graph) do
    for container <- graph.containers,
        {%Graph.Node{} = node, index} <- Enum.with_index(Graph.members(graph, container.id)),
        do: {node, index}
  end

  defp container_rows(known, container, depth) do
    inner = Map.get(known.kids, container.id, [])
    nodes = Map.get(known.nodes, container.id, [])
    edges = Map.get(known.leaving, container.id, [])

    head = %{
      id: container.id,
      type: :container,
      label: container.label,
      icon: nil,
      depth: depth,
      parent: container.parent,
      children?: inner != [] or nodes != [] or edges != [],
      dots: [],
      targets: Enum.map(edges, &%{edge: &1.id, label: target_label(known.graph, &1.to)})
    }

    member_rows =
      Enum.flat_map(Graph.members(nodes, inner), fn
        %Container{} = kid ->
          container_rows(known, kid, depth + 1)

        node ->
          [
            %{
              id: node.id,
              type: :node,
              label: node.label,
              icon: node.icon,
              item: node,
              depth: depth + 1,
              parent: container.id,
              children?: false,
              dots: [],
              targets: []
            }
          ]
      end)

    edge_rows =
      for edge <- edges,
          do: %{
            id: edge.id,
            type: :edge,
            label: edge_line(known.graph, edge),
            icon: nil,
            item: edge,
            siblings: edges,
            tone: edge.tone,
            depth: depth + 1,
            parent: container.id,
            children?: false,
            dots: [],
            targets: []
          }

    [head | member_rows] ++ edge_rows
  end

  defp owner(graph, id) do
    case Graph.get(graph, id) do
      %Graph.Node{container: container} -> container
      _container -> id
    end
  end

  defp edge_line(graph, edge) do
    case edge.label do
      label when is_binary(label) and label != "" ->
        "→ #{target_label(graph, edge.to)} · #{label}"

      _none ->
        "→ #{target_label(graph, edge.to)}"
    end
  end

  attr(:session, :map, required: true, doc: "the `MishkaCmsBuilder.DocumentSession`")
  attr(:kind, :atom, required: true, doc: "the `MishkaCmsCore.Builder.Kind` module")
  attr(:editable?, :boolean, default: true, doc: "whether this viewer may change the graph")
  attr(:picked, :any, default: nil, doc: "the library entry picked to be placed with a press")

  attr(:watching, :string,
    default: nil,
    doc:
      "what to say over a drag, a press or an arrow key that would change a graph nobody may now"
  )

  attr(:way_out, :map,
    default: nil,
    doc:
      "the button beside `watching`, `%{label:, event:}`: what ends the try or leaves the version"
  )

  attr(:problems, :list, default: [], doc: "what is wrong, each pinned to its `node` or `edge`")
  attr(:overlay, :map, default: %{}, doc: "the live state the kind draws over its nodes")

  attr(:marks, :map,
    default: %{},
    doc: "the kind's `marks/2`: the words drawn on each node and container, by its id"
  )

  attr(:scene, Scene, default: nil, doc: "the `MishkaCmsBuilder.Graph.Scene` the host built")

  attr(:ends, :atom,
    values: [nil, :arrow, :dots],
    default: nil,
    doc: "the ends of the lines in this drawing, instead of the kind's `graph edge` `ends`"
  )

  attr(:pan_event, :string,
    default: nil,
    doc: "the event pushed when the person moves the view by hand; `nil` pushes nothing"
  )

  attr(:csp_nonce, :string,
    default: nil,
    doc: "the page's CSP nonce, for the `<style>` that moves the dashes of a running line"
  )

  @doc "The stage: containers, their nodes and the edges between them."
  @impl MishkaCmsBuilderWeb.Canvas
  def canvas(%{session: session} = assigns) do
    scene = assigns.scene || scene(session.document, assigns.kind)

    siblings = siblings(session.document)

    assigns =
      assign(assigns,
        graph: session.document,
        selection: session.selection,
        zoom: session.zoom,
        bounds: scene.bounds,
        metrics: Layout.metrics(),
        boxes: scene.boxes,
        drawn: scene.drawn,
        routes:
          for(edge <- session.document.edges, route = scene.routes[edge.id], do: {edge, route}),
        pluses: Map.new(scene.routes, fn {id, route} -> {id, plus_at(route)} end),
        lines_out: lines_out(session.document, scene.routes),
        siblings: siblings,
        node_component: assigns.kind |> Info.graph_node_component() |> set(),
        container_component: assigns.kind |> Info.graph_container_component() |> set(),
        edge_label_component: assigns.kind |> Info.graph_edge_label_component() |> set(),
        words: Op.words(assigns.kind),
        range: Info.graph_zoom!(assigns.kind),
        flagged: flagged(assigns.problems),
        edge_flags: flagged(assigns.problems, :edge),
        minimap?: Info.graph_minimap!(assigns.kind),
        tones: Info.edge_tones(assigns.kind),
        line: drawn_line(Info.graph_edge!(assigns.kind), assigns.ends),
        walking?: walking?(assigns.overlay),
        snap: Info.graph_snap!(assigns.kind),
        edge_ends: edge_ends(assigns.editable?, session.selection, scene, session.document),
        edge_bend:
          edge_bend(assigns.editable?, session.selection, scene, Scene.options(assigns.kind)),
        trunks: trunks(scene),
        badges: badges(session, siblings, beside_words(assigns.kind), assigns.editable?),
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
      data-sides={Enum.join(@sides, " ")}
      data-port-y={@port_y}
      data-pan-event={@pan_event}
      data-snap-grid={@snap[:grid]}
      data-note-watching={@watching || gettext("You are only watching: nothing here can be moved.")}
      data-note-fit-least={
        gettext("Some groups are off screen at the smallest size. Tidy up or scroll.")
      }
      data-note-offline={
        gettext("The move was not saved: the page lost its connection. The card went back.")
      }
      data-new-name={new_name(@graph)}
      data-note-settled={
        gettext("It was too close to another {$container}, so it moved to the nearest free place.",
          container: @words.container
        )
      }
      data-say-lands={gettext("Lands on the dashed outline")}
      data-say-add={gettext("Add to {$name}", name: "{name}")}
      data-say-move={gettext("Move to {$name}", name: "{name}")}
      data-say-splice={gettext("Insert on this {$edge}", edge: @words.edge)}
      data-say-nest={gettext("Put inside {$name}", name: "{name}")}
      data-say-out={gettext("Take it out onto the canvas")}
      data-say-connect={gettext("Connect to {$name}", name: "{name}")}
      data-say-refused={gettext("Can't connect here: {$reason}", reason: "{reason}")}
      data-say-refused-why={gettext("it does not take this line")}
      data-note-press-only={gettext("This is not dragged: press it to use it.")}
      data-say-find={gettext("Search…")}
      data-note-wire-start={
        gettext("Drawing a line: the arrow keys choose where it goes, Enter joins, Escape stops.")
      }
      data-note-wire-to={
        gettext("To {$name}, {$number} of {$count}.",
          name: "{name}",
          number: "{number}",
          count: "{count}"
        )
      }
      data-note-wire-none={gettext("No card here can take a line from this one.")}
      data-note-wire-stopped={gettext("No line was drawn.")}
      data-note-tree-fixed={
        gettext("This {$node} stays where it is: it cannot be moved.", node: @words.node)
      }
      data-ask-remove-parts={
        gettext("Remove these {$count} parts? Undo brings them back.", count: "{count}")
      }
      data-ask-remove-many={
        gettext("Remove these {$count} {$containers}? Undo brings them back.",
          count: "{count}",
          containers: @words.containers
        )
      }
      class="@container/graph relative flex min-h-0 flex-1 flex-col"
    >
      <style :if={@walking? and @csp_nonce != nil} id="pb-graph-walk" nonce={@csp_nonce}>
        @media (prefers-reduced-motion: no-preference) {
          #pb-graph-edges path[data-walked="now"] { animation: pb-graph-walk .6s linear infinite; }
        }
        @keyframes pb-graph-walk { to { stroke-dashoffset: -12; } }
      </style>
      <div
        id="pb-graph-quick"
        data-graph-quick
        data-placeholder={gettext("Search the library…")}
        data-empty={gettext("Nothing in the library matches.")}
        phx-update="ignore"
        hidden
        class="fixed z-[95] w-[248px] rounded-[13px] border border-(--pb-border) bg-(--pb-float) p-2 shadow-[0_18px_46px_rgba(20,18,26,.22)]"
      >
      </div>
      <div
        id="pb-graph-menu"
        data-graph-menu
        role="menu"
        phx-update="ignore"
        hidden
        aria-label={gettext("Actions")}
        class="fixed z-[95] max-h-[min(70vh,440px)] w-[232px] overflow-y-auto overscroll-contain rounded-[13px] border border-(--pb-border) bg-(--pb-float) p-1.5 shadow-[0_18px_46px_rgba(20,18,26,.22)]"
      >
      </div>
      <div
        id="pb-graph-ask"
        data-graph-ask
        role="alertdialog"
        aria-modal="true"
        data-keep={gettext("Keep them")}
        data-remove={gettext("Remove")}
        phx-update="ignore"
        hidden
        class="absolute left-1/2 top-16 z-[96] w-[300px] -translate-x-1/2 rounded-[14px] border border-(--pb-border) bg-(--pb-float) p-4 shadow-[0_18px_46px_rgba(20,18,26,.22)]"
      >
      </div>
      <div class="pointer-events-none absolute left-1/2 top-3 z-40 hidden w-max max-w-[calc(100%-24px)] -translate-x-1/2 items-center gap-2.5 rounded-lg bg-(--pb-toast) px-3 py-1.5 text-[12px] font-semibold text-white has-[>[data-shown]]:flex">
        <p
          id="pb-graph-note"
          data-graph-note
          role="status"
          aria-live="polite"
          phx-update="ignore"
          phx-mounted={JS.ignore_attributes(["data-shown", "data-way"])}
          class="peer m-0 min-w-0"
        >
        </p>
        <button
          :if={@way_out}
          type="button"
          id="pb-graph-note-way"
          data-graph-note-way
          phx-click={
            JS.remove_attribute("data-shown", to: "#pb-graph-note") |> JS.push(@way_out.event)
          }
          class="pointer-events-auto hidden min-h-[28px] flex-none rounded-[8px] bg-(--pb-toast-action) px-3 text-[11.5px] font-bold text-(--pb-code) hover:bg-(--pb-toast-action-hover) focus-visible:outline-2 focus-visible:outline-(--pb-code-focus) peer-data-[way]:block"
        >
          {@way_out.label}
        </button>
      </div>
      <div
        :if={@graph.containers == [] and @graph.nodes == []}
        class="pointer-events-none absolute inset-0 z-30 grid place-items-center p-6"
      >
        <Panels.empty_card
          id="pb-graph-empty"
          words={@words}
          library?={assigns[:library?] == true}
          editable?={assigns[:editable?] != false}
          class="pointer-events-auto w-full max-w-[340px] shadow-[0_10px_30px_rgba(20,18,26,.08)]"
        />
      </div>
      <div
        id="pb-graph-viewport"
        data-graph-viewport
        class="relative min-h-0 flex-1 touch-none select-none overflow-auto [overflow-anchor:none] bg-(--pb-work-canvas) [container-type:size] data-[space-held]:cursor-grab data-[panning]:cursor-grabbing data-[drop-stage]:outline-dashed data-[drop-stage]:outline-2 data-[drop-stage]:-outline-offset-4 data-[drop-stage]:outline-(--pb-focus-glow) transition-shadow data-[edge=left]:shadow-[inset_36px_0_28px_-20px_rgba(139,135,234,0.8)] data-[edge=right]:shadow-[inset_-36px_0_28px_-20px_rgba(139,135,234,0.8)] data-[edge=top]:shadow-[inset_0_36px_28px_-20px_rgba(139,135,234,0.8)] data-[edge=bottom]:shadow-[inset_0_-36px_28px_-20px_rgba(139,135,234,0.8)] data-[edge=left]:data-[edge-wait]:shadow-[inset_36px_0_28px_-20px_rgba(139,135,234,0.35)] data-[edge=right]:data-[edge-wait]:shadow-[inset_-36px_0_28px_-20px_rgba(139,135,234,0.35)] data-[edge=top]:data-[edge-wait]:shadow-[inset_0_36px_28px_-20px_rgba(139,135,234,0.35)] data-[edge=bottom]:data-[edge-wait]:shadow-[inset_0_-36px_28px_-20px_rgba(139,135,234,0.35)] [background-image:radial-gradient(var(--pb-dot)_1px,transparent_1px)] [background-size:18px_18px]"
      >
        <div
          id="pb-graph-air"
          data-graph-air
          phx-click="select"
          phx-value-on="canvas"
          class="w-max [padding:100cqh_100cqw]"
        >
          <div
            id="pb-graph-stage"
            data-testid="graph-stage"
            data-graph-stage
            data-zoom-root
            data-zoom={@zoom}
            data-w={@bounds.w + 160}
            data-h={@bounds.h + 160}
            data-left={@bounds.left}
            data-top={@bounds.top}
            data-min={@range[:min]}
            data-max={@range[:max]}
            data-step={@range[:step]}
            phx-click="select"
            phx-value-on="canvas"
            data-pb-island={Shell.island?(@kind)}
            class={["relative", Shell.island(@kind), @picked && "[&_[data-card]]:cursor-copy"]}
            style={"--pb-graph-zoom:#{@zoom / 100}; zoom:var(--pb-graph-zoom); width:#{@bounds.w + 160}px; height:#{@bounds.h + 160}px; margin-left:#{@bounds.left}px; margin-top:#{@bounds.top}px"}
          >
            <svg
              id="pb-graph-edges"
              class="pointer-events-none absolute left-0 top-0 overflow-visible"
              width={@bounds.w + 160}
              height={@bounds.h + 160}
            >
              <defs :if={@line[:ends] == :arrow} aria-hidden="true">
                <marker
                  :for={{tone, colours} <- @tones}
                  id={"pb-graph-arrow-#{tone}"}
                  viewBox="0 0 8 8"
                  refX="7"
                  refY="4"
                  markerWidth="7"
                  markerHeight="7"
                  orient="auto"
                >
                  <path d="M0 0 L8 4 L0 8 z" fill={colours.line} />
                </marker>
                <marker
                  :for={hex <- hex_tones(@routes)}
                  id={arrow_id(hex)}
                  viewBox="0 0 8 8"
                  refX="7"
                  refY="4"
                  markerWidth="7"
                  markerHeight="7"
                  orient="auto"
                >
                  <path d="M0 0 L8 4 L0 8 z" fill={hex} />
                </marker>
              </defs>
              <path
                :for={{edge, route} <- @routes}
                :if={selected?(@selection, :edge, edge.id)}
                id={"pb-graph-edge-halo-#{edge.id}"}
                data-testid="graph-edge-halo"
                data-edge-halo={edge.id}
                d={route.d}
                aria-hidden="true"
                fill="none"
                stroke={halo_stroke(edge)}
                stroke-opacity={halo_opacity(edge)}
                stroke-width="16"
                stroke-linecap="round"
                stroke-linejoin="round"
              />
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
                data-walked={walked(@overlay, edge.id)}
                d={route.d}
                aria-hidden="true"
                fill="none"
                stroke={tone(@tones, edge.tone).line}
                stroke-width={stroke(@line[:width], selected?(@selection, :edge, edge.id))}
                stroke-dasharray={if edge.tone == :loop, do: "5 4"}
                marker-end={@line[:ends] == :arrow && "url(##{arrow_id(edge.tone)})"}
                style={"--pb-edge-w:#{@line[:width]}px"}
                class="transition-[stroke-width,opacity] data-[splice]:[stroke-width:calc(var(--pb-edge-w)+2.25px)] data-[splice]:stroke-(--pb-focus) data-[splice]:[filter:drop-shadow(0_0_1.5px_var(--pb-focus-glow))_drop-shadow(0_0_3px_var(--pb-focus-glow))] data-[walked=yes]:[stroke-width:calc(var(--pb-edge-w)+1.25px)] data-[walked=no]:opacity-55 data-[walked=now]:[stroke-width:calc(var(--pb-edge-w)+1.25px)] data-[walked=now]:[stroke-dasharray:7_5] data-[hover-preview]:stroke-(--pb-focus) data-[hover-preview]:opacity-100! data-[hover-preview]:[stroke-width:calc(var(--pb-edge-w)+1.5px)]!"
              />
              <path
                :for={{{a, b}, ids} <- @trunks}
                data-trunk-of={Enum.join(ids, " ")}
                data-testid="graph-edge-trunk"
                d={Route.d([a, b])}
                aria-hidden="true"
                fill="none"
                stroke={tone(@tones, :plain).line}
                stroke-width={@line[:width]}
                class="data-[hover-preview]:stroke-(--pb-focus)"
              />
              <g :for={{edge, route} <- @routes} class="group/edge">
                <path
                  id={"pb-graph-edge-hit-#{edge.id}"}
                  data-testid="graph-edge-hit"
                  data-edge-hit={edge.id}
                  role="button"
                  tabindex="-1"
                  aria-label={line_label(@graph, edge)}
                  aria-pressed={to_string(selected?(@selection, :edge, edge.id))}
                  aria-haspopup={@editable? && "menu"}
                  d={route.d}
                  fill="none"
                  stroke="transparent"
                  stroke-width="16"
                  pointer-events="stroke"
                  class="cursor-pointer outline-none pointer-coarse:[stroke-width:28px] hover:[stroke:rgba(139,135,234,.16)] focus-visible:[stroke:rgba(139,135,234,.16)] data-[focus]:[stroke:rgba(139,135,234,.28)]"
                  phx-click="select"
                  phx-value-type="edge"
                  phx-value-id={edge.id}
                />
                <g
                  :if={@editable? and @pluses[edge.id] != nil}
                  id={"pb-graph-edge-plus-#{edge.id}"}
                  data-testid="graph-edge-plus"
                  data-edge-plus={edge.id}
                  role="button"
                  tabindex="0"
                  aria-label={gettext("Add a step on this line")}
                  transform={@pluses[edge.id]}
                  pointer-events={(selected?(@selection, :edge, edge.id) && "all") || "none"}
                  class={[
                    "cursor-pointer opacity-0 transition-opacity hover:opacity-100 focus:opacity-100 focus:outline-none focus:[pointer-events:all] group-hover/edge:opacity-100",
                    selected?(@selection, :edge, edge.id) && "opacity-100"
                  ]}
                >
                  <title>{gettext("Add a step on this line")}</title>
                  <circle r="9" stroke-width="1.5" class="fill-(--pb-float) stroke-(--pb-focus)" />
                  <path
                    d="M-4 0 H4 M0 -4 V4"
                    stroke-width="1.8"
                    stroke-linecap="round"
                    class="stroke-(--pb-focus)"
                  />
                </g>
              </g>
            </svg>

            <span
              :for={{edge, route} <- @routes}
              :if={@edge_flags[edge.id]}
              id={"pb-graph-edge-problem-#{edge.id}"}
              data-testid="graph-edge-problem"
              data-problem-for={edge.id}
              title={@edge_flags[edge.id].message}
              class={[
                "pointer-events-auto absolute z-10 grid size-4 -translate-x-1/2 -translate-y-[150%] place-items-center rounded-full text-[10px] font-bold text-(--pb-on-signal)",
                (@edge_flags[edge.id].level == :error && "bg-(--pb-danger-4)") ||
                  "bg-(--pb-warning-solid)"
              ]}
              style={"left:#{elem(route.label, 0)}px; top:#{elem(route.label, 1)}px"}
            >
              !
            </span>

            <button
              :for={{edge, route} <- @routes}
              :if={@badges[edge.id]}
              type="button"
              id={"pb-graph-edge-label-#{edge.id}"}
              data-testid="graph-edge-label"
              data-label-for={edge.id}
              data-ghost={@badges[edge.id] == :ghost && "true"}
              data-chosen={selected?(@selection, :edge, edge.id) && "true"}
              aria-haspopup={selected?(@selection, :edge, edge.id) && @editable? && "menu"}
              title={
                selected?(@selection, :edge, edge.id) && @editable? && gettext("Change this line")
              }
              phx-click={!selected?(@selection, :edge, edge.id) && "select"}
              phx-value-type="edge"
              phx-value-id={edge.id}
              class={[
                "absolute z-[12] inline-flex h-6 -translate-x-1/2 -translate-y-1/2 items-center gap-1.5 whitespace-nowrap rounded-[12px] border px-2.5 text-[11px] font-bold shadow-[0_1px_2px_rgba(30,28,24,.08)] outline-none focus-visible:ring-2 focus-visible:ring-(--pb-focus-glow) data-[ghost]:border-dashed",
                selected?(@selection, :edge, edge.id) && "ring-2 ring-(--pb-focus)"
              ]}
              style={badge_style(route, tone(@tones, edge.tone))}
            >
              <.part
                component={@edge_label_component}
                edge={edge}
                siblings={@siblings[edge.id]}
                selected?={selected?(@selection, :edge, edge.id)}
              >
                {edge.label || @words.edge}
              </.part>
              <svg
                :if={selected?(@selection, :edge, edge.id) and @editable?}
                data-badge-caret
                width="9"
                height="9"
                viewBox="0 0 24 24"
                aria-hidden="true"
                class="-mr-0.5 flex-none"
              >
                <path
                  d="M6 9l6 6 6-6"
                  fill="none"
                  stroke="currentColor"
                  stroke-width="3"
                  stroke-linecap="round"
                  stroke-linejoin="round"
                />
              </svg>
            </button>

            <section
              :for={container <- @drawn}
              id={"pb-graph-container-#{container.id}"}
              data-testid="graph-container"
              role="group"
              aria-label={container.label}
              data-card
              data-id={container.id}
              data-parent={container.parent}
              data-selected={selected?(@selection, :container, container.id)}
              data-x={@boxes[container.id].x}
              data-y={@boxes[container.id].y}
              data-label={container.label}
              data-end={@join == :containers && container.id}
              phx-click={(@picked && "graph_place_picked") || "select"}
              phx-value-container={container.id}
              phx-value-type="container"
              phx-value-id={container.id}
              class={[
                "group/card absolute flex flex-col rounded-[14px] border bg-(--pb-float) shadow-[0_1px_2px_rgba(0,0,0,.05)] transition-opacity data-[dragging]:z-10 data-[dragging]:shadow-[0_14px_34px_rgba(30,28,24,.18)] data-[drop-target]:ring-2 data-[drop-target]:ring-(--pb-focus-glow) data-[connect=dull]:opacity-40 data-[connect=target]:ring-2 data-[connect=target]:ring-(--pb-focus-glow) data-[connect-over]:ring-4 data-[connect-over]:ring-(--pb-focus) data-[nest-target]:bg-(--pb-focus-soft) data-[nest-target]:ring-4 data-[nest-target]:ring-(--pb-focus) data-[chosen]:ring-2 data-[chosen]:ring-(--pb-focus)/60 data-[hover-preview]:outline-2 data-[hover-preview]:outline-dashed data-[hover-preview]:outline-offset-2 data-[hover-preview]:outline-(--pb-focus)",
                (selected?(@selection, :container, container.id) &&
                   "border-(--pb-focus) ring-2 ring-(--pb-focus)/30") || "border-(--pb-border-strong)"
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
                  inside={inside(@graph, container)}
                  selected?={selected?(@selection, :container, container.id)}
                >
                  <span class="min-w-0 flex-1 truncate text-[13px] font-bold text-(--pb-text-code)">
                    {container.label}
                  </span>
                  <span
                    :if={container.badge}
                    class="flex-none rounded-full bg-(--pb-fill) px-2 py-0.5 text-[10px] font-semibold uppercase tracking-[0.06em] text-(--pb-text-muted)"
                  >
                    {container.badge}
                  </span>
                </.part>
              </button>
              <.marks
                :if={Map.get(@marks, container.id, []) != []}
                id={"pb-graph-marks-#{container.id}"}
                testid="container-mark"
                marks={@marks[container.id]}
                style={card_marks_style(@boxes[container.id])}
              />

              <%= for member <- Graph.members(@graph, container.id) do %>
                <div
                  :if={match?(%Container{}, member)}
                  data-graph-slot={member.id}
                  class="flex-none"
                  style={"height:#{@boxes[member.id].h + @metrics.gap}px"}
                />
                <button
                  :if={match?(%Graph.Node{}, member)}
                  type="button"
                  id={"pb-graph-node-#{member.id}"}
                  data-testid="graph-node"
                  data-graph-node={member.id}
                  data-label={member.label}
                  data-selected={selected?(@selection, :node, member.id)}
                  data-end={@join == :nodes && member.id}
                  data-x={@join == :nodes && @boxes[member.id].x}
                  data-y={@join == :nodes && @boxes[member.id].y}
                  data-end-w={@join == :nodes && @boxes[member.id].w}
                  data-end-h={@join == :nodes && @boxes[member.id].h}
                  draggable="false"
                  phx-click={!@picked && "select"}
                  phx-value-type="node"
                  phx-value-id={member.id}
                  class={[
                    "mx-[10px] mb-[8px] flex flex-none touch-none select-none flex-col justify-center rounded-[10px] border px-3 text-left data-[lifted]:opacity-40 data-[connect=dull]:opacity-40 data-[connect=target]:ring-2 data-[connect=target]:ring-(--pb-focus-glow) data-[connect-over]:ring-4 data-[connect-over]:ring-(--pb-focus) data-[chosen]:ring-2 data-[chosen]:ring-(--pb-focus)/60 data-[hover-preview]:outline-2 data-[hover-preview]:outline-dashed data-[hover-preview]:outline-offset-2 data-[hover-preview]:outline-(--pb-focus) group-data-[hover-preview]/card:outline-2 group-data-[hover-preview]/card:outline-dashed group-data-[hover-preview]/card:outline-offset-2 group-data-[hover-preview]/card:outline-(--pb-focus)",
                    (selected?(@selection, :node, member.id) &&
                       "border-(--pb-focus) ring-2 ring-(--pb-focus)/30") ||
                      "border-(--pb-border) bg-(--pb-subtle) hover:border-(--pb-border-hover)"
                  ]}
                  style={"height:#{@metrics.row - @metrics.gap}px"}
                >
                  <span
                    :if={@flagged[member.id]}
                    data-testid="graph-problem"
                    title={@flagged[member.id].message}
                    class={[
                      "absolute right-[18px] mt-[-14px] size-2 rounded-full",
                      (@flagged[member.id].level == :error && "bg-(--pb-danger-4)") ||
                        "bg-(--pb-warning-solid)"
                    ]}
                  />
                  <.part
                    component={@node_component}
                    node={member}
                    selected?={selected?(@selection, :node, member.id)}
                    overlay={@overlay}
                  >
                    <span class="truncate text-[12.5px] font-semibold text-(--pb-text-code)">
                      {member.label}
                    </span>
                    <span :if={member.line} class="truncate text-[11px] text-(--pb-text-muted-2)">{member.line}</span>
                  </.part>
                </button>
                <.marks
                  :if={match?(%Graph.Node{}, member) and Map.get(@marks, member.id, []) != []}
                  id={"pb-graph-marks-#{member.id}"}
                  testid="node-mark"
                  marks={@marks[member.id]}
                  style={node_marks_style(@boxes[member.id], @boxes[container.id])}
                />
              <% end %>
              <div
                id={"pb-graph-drop-#{container.id}"}
                data-testid="graph-drop"
                class="mx-[10px] mb-[10px] grid flex-1 place-items-center rounded-[10px] border border-dashed border-(--pb-border-dashed) text-[11px] text-(--pb-text-faint-2)"
                title={container.note}
              >
                {container.note || gettext("Drop a {$node} here", node: @words.node)}
              </div>
              <.port
                :for={
                  {node, side} <- node_ports(@connect? and @join == :nodes, @graph, container, @sides)
                }
                of={node.id}
                side={side}
                y={div(@boxes[node.id].h, 2)}
                label={port_label(node.label, side)}
                title={gettext("Drag to another node to connect")}
                joined?={side in Map.get(@joined, node.id, [])}
                dots?={@line[:ends] == :dots}
                style={node_port_style(side, @boxes[node.id], @boxes[container.id])}
              />
              <.port
                :for={side <- @sides}
                :if={@connect? and @join == :containers}
                of={container.id}
                side={side}
                y={@port_y}
                label={port_label(container.label, side)}
                title={gettext("Drag to another card to connect")}
                joined?={side in Map.get(@joined, container.id, [])}
                dots?={@line[:ends] == :dots}
                style={port_style(side, @port_y)}
              />
              <button
                :if={@editable? and :right in @sides}
                type="button"
                id={"pb-graph-port-plus-#{container.id}"}
                data-testid="graph-port-plus"
                data-port-plus={container.id}
                title={gettext("Add the next group")}
                aria-label={gettext("Add the next group")}
                class="absolute z-20 grid size-5 -translate-y-1/2 place-items-center rounded-full border border-(--pb-border-hover) bg-(--pb-float) text-[13px] font-bold leading-none text-(--pb-focus) opacity-0 transition-opacity hover:border-(--pb-focus) focus:opacity-100 group-hover/card:opacity-100"
                style={"left:calc(100% + 14px); top:#{side_top(@port_y)}"}
              >
                +
              </button>
              <span
                :for={edge <- Map.get(@lines_out, container.id, [])}
                id={"pb-graph-line-stop-#{edge.id}"}
                data-testid="graph-line-stop"
                data-line-of={edge.id}
                role="button"
                tabindex="0"
                aria-label={line_label(@graph, edge)}
                aria-pressed={to_string(selected?(@selection, :edge, edge.id))}
                aria-haspopup={@editable? && "menu"}
                phx-focus={
                  JS.set_attribute({"data-focus", "true"}, to: "#pb-graph-edge-hit-#{edge.id}")
                }
                phx-blur={JS.remove_attribute("data-focus", to: "#pb-graph-edge-hit-#{edge.id}")}
                class="sr-only"
              />
            </section>

            <svg
              id="pb-graph-ends"
              class="pointer-events-none absolute left-0 top-0 z-[15] overflow-visible"
              width={@bounds.w + 160}
              height={@bounds.h + 160}
            >
              <g :if={@line[:ends] == :dots} data-graph-dots>
                <circle
                  :for={{edge, side, {x, y}} <- dots(@routes, @edge_ends)}
                  id={"pb-graph-edge-dot-#{edge.id}-#{side}"}
                  data-testid="graph-edge-dot"
                  data-edge-dot={edge.id}
                  data-dot-end={side}
                  cx={x}
                  cy={y}
                  r="4.5"
                  stroke={tone(@tones, edge.tone).line}
                  class="fill-(--pb-float)"
                  stroke-width="2"
                />
              </g>
              <rect
                :for={{id, axis, {x, y}} <- @edge_bend}
                id={"pb-graph-edge-bend-#{id}"}
                data-testid="graph-edge-bend"
                data-edge-bend={id}
                data-axis={axis}
                role="button"
                tabindex="-1"
                aria-label={gettext("Move this bend")}
                x={x - if(axis == :y, do: 9, else: 4)}
                y={y - if(axis == :y, do: 4, else: 9)}
                width={if axis == :y, do: 18, else: 8}
                height={if axis == :y, do: 8, else: 18}
                rx="4"
                stroke-width="2"
                pointer-events="all"
                class={[
                  "fill-(--pb-float) stroke-(--pb-focus)",
                  (axis == :y && "cursor-row-resize") || "cursor-col-resize"
                ]}
                style="touch-action:none"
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
                role="button"
                tabindex="0"
                aria-label={end_label(side)}
                cx={x}
                cy={y}
                r="6"
                stroke-width="2"
                pointer-events="all"
                class="cursor-grab fill-(--pb-float) stroke-(--pb-focus) outline-none focus-visible:[stroke-width:4]"
                style="touch-action:none"
              />
            </svg>
          </div>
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

  attr(:of, :string, required: true)
  attr(:side, :atom, required: true)
  attr(:y, :any, default: nil)
  attr(:label, :string, required: true)
  attr(:title, :string, required: true)
  attr(:joined?, :boolean, default: false)
  attr(:dots?, :boolean, default: false)
  attr(:style, :string, required: true)

  # A PORT a line is drawn out of: a 24 px press area round its 12 px dot, so a press beside the
  # dot still starts a line rather than a pan. A free port shows on hover and on the chosen card;
  # a joined one always, unless the kind rings its lines' ends (`ends: :dots`): the ring stands for
  # it, and its dot shows only under the pointer. While a line's end is carried, every port of the
  # card under the pointer shows, and the one it would land on is lit (`data-lit`).
  defp port(assigns) do
    ~H"""
    <span
      id={"pb-graph-port-#{@of}-#{@side}"}
      data-testid="graph-port"
      data-port={@side}
      data-port-of={@of}
      data-port-y={@y}
      role="button"
      tabindex="0"
      aria-label={@label}
      title={@title}
      class="group/port absolute z-20 grid size-6 -translate-x-1/2 -translate-y-1/2 cursor-crosshair place-items-center rounded-full outline-none"
      style={@style}
    >
      <span
        data-port-dot
        class={[
          "size-3 rounded-full border-2 border-(--pb-float) shadow-[0_0_0_1px_var(--pb-focus-glow)] transition-opacity group-hover/port:opacity-100 group-focus-visible/port:opacity-100 group-focus-visible/port:ring-2 group-focus-visible/port:ring-(--pb-focus) group-data-[connect-over]/card:opacity-100 group-data-[lit]/port:size-4 group-data-[lit]/port:bg-(--pb-focus) group-data-[lit]/port:opacity-100 group-data-[lit]/port:ring-4 group-data-[lit]/port:ring-(--pb-focus)/25",
          dot_look(@joined?, @dots?)
        ]}
      />
    </span>
    """
  end

  # A joined port is lit; with ringed ends the ring stands for it, and its dot shows only under
  # the pointer. A free port shows on the card's hover, focus and choice.
  defp dot_look(true, false), do: "bg-(--pb-focus-glow) opacity-100"
  defp dot_look(true, true), do: "bg-(--pb-focus) opacity-0"

  defp dot_look(false, _dots?),
    do:
      "bg-(--pb-focus) opacity-0 group-hover/card:opacity-100 group-focus-within/card:opacity-100 group-data-[selected]/card:opacity-100"

  attr(:graph, Graph, required: true)
  attr(:bounds, :map, required: true)
  attr(:boxes, :map, required: true)
  attr(:selection, :any, default: nil)
  attr(:zoom, :integer, required: true)
  attr(:range, :list, required: true)

  # THE MINIMAP AND THE ZOOM ROW, over the canvas's bottom right corner. Every container is a block
  # at its place, scaled into the map; `PbGraph` draws the frame of what is in view and scrolls the
  # canvas where the map is pressed. The map keeps the stage's shape inside 134 by
  # `@minimap_tallest` px, so a long top-to-bottom stage makes a narrow map, not one that covers
  # the canvas.
  @minimap_widest 134
  @minimap_tallest 120

  defp minimap(assigns) do
    stage_w = assigns.bounds.left + assigns.bounds.w + 160
    stage_h = assigns.bounds.top + assigns.bounds.h + 160
    scale = min(@minimap_widest / stage_w, @minimap_tallest / stage_h)

    assigns =
      assign(assigns,
        scale: scale,
        map_w: max(round(stage_w * scale), 24),
        map_h: max(round(stage_h * scale), 24)
      )

    ~H"""
    <div
      id="pb-graph-minimap"
      class="absolute bottom-3.5 right-3.5 z-20 w-[150px] rounded-[12px] border border-(--pb-border-strong) bg-(--pb-float) p-2 shadow-[0_6px_18px_rgba(30,28,24,0.08)] @max-[720px]/graph:w-auto @max-[720px]/graph:p-1"
    >
      <div
        data-minimap
        class="relative mx-auto cursor-pointer overflow-hidden rounded-[8px] bg-(--pb-work) @max-[720px]/graph:hidden"
        style={"width:#{@map_w}px; height:#{@map_h}px"}
      >
        <span
          :for={container <- Graph.top(@graph)}
          data-testid="graph-minimap-box"
          class={[
            "absolute rounded-[3px]",
            (selected?(@selection, :container, container.id) && "bg-(--pb-focus-glow)") ||
              "bg-(--pb-handle)"
          ]}
          style={"left:#{round((container.x + @bounds.left) * @scale)}px; top:#{round((container.y + @bounds.top) * @scale)}px; width:#{max(round(@boxes[container.id].w * @scale), 4)}px; height:#{max(round(@boxes[container.id].h * @scale), 4)}px"}
        />
        <span
          data-minimap-frame
          class="pointer-events-none absolute rounded-[3px] border border-(--pb-focus)/60 bg-(--pb-focus)/5"
        />
      </div>
      <div class="mt-1.5 flex items-center justify-between gap-1 font-['JetBrains_Mono',monospace] text-[10px] text-(--pb-text-3) @max-[720px]/graph:mt-0">
        <button
          type="button"
          id="pb-graph-zoom-out"
          phx-click="graph_zoom"
          phx-value-step="-1"
          disabled={@zoom <= @range[:min]}
          aria-label={gettext("Smaller")}
          class="px-1 disabled:text-(--pb-text-disabled)"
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
          class="px-1 disabled:text-(--pb-text-disabled)"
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

  attr(:id, :string, required: true)

  attr(:marks, :list,
    required: true,
    doc: "the part's marks, one or more: words, or `%{text:, target:}`"
  )

  attr(:testid, :string, required: true)
  attr(:style, :string, required: true, doc: "where the chip sits on its card")

  # The kind's marks on one part, as one chip on the top edge of its card or row: it sits half
  # over the edge, in the padding above the part's own text, so it never covers a name, a header
  # or the drop box and never moves them, and the layout's fixed heights stay the boxes on screen.
  # One mark is its words; several are one chip (the first words and "+N") whose list opens under
  # it on hover, on focus, or pinned by a press (`data-open`). A press away closes it. Escape
  # closes it too, even with the pointer still on the chip: `data-shut` keeps the list hidden over
  # hover and focus until the chip is pressed again, the focus leaves it or a press lands away,
  # and a pinned list gives the focus back to its chip. The boxes are not stacking contexts, so a
  # chip's layer competes with every layer of the stage (pipe labels 12, the ends layer 15, ports
  # and "+" buttons 20): while its list is shown the chip is raised to 30, above them all, and
  # sits at 13 again when it is shut. A mark about another part (`target`) is a button that
  # chooses it and scrolls it into view (`graph_goto`): the chip itself for one mark, its row in
  # the list for several, the list then shut.
  defp marks(assigns),
    do: assigns |> update(:marks, &Enum.map(&1, fn m -> mark(m) end)) |> marks_of()

  defp marks_of(%{marks: [%{target: target} = mark]} = assigns) when is_binary(target) do
    assigns = assign(assigns, mark: mark)

    ~H"""
    <button
      type="button"
      id={@id}
      data-testid={@testid}
      data-marks="1"
      data-mark-target={@mark.target}
      title={@mark.text}
      aria-label={gettext("{$words}: go to it", words: @mark.text)}
      phx-click={JS.push("graph_goto", value: %{id: @mark.target})}
      class={[
        mark_chip(),
        "absolute z-[13] cursor-pointer outline-none hover:border-(--pb-focus) focus-visible:z-30 focus-visible:ring-2 focus-visible:ring-(--pb-focus-glow)"
      ]}
      style={@style}
    >
      <span class="truncate">{@mark.text}</span>
    </button>
    """
  end

  defp marks_of(%{marks: [mark]} = assigns) do
    assigns = assign(assigns, mark: mark)

    ~H"""
    <span
      id={@id}
      data-testid={@testid}
      data-marks="1"
      title={@mark.text}
      class={[mark_chip(), "pointer-events-none absolute z-[13]"]}
      style={@style}
    >
      <span class="truncate">{@mark.text}</span>
    </span>
    """
  end

  defp marks_of(assigns) do
    assigns =
      assign(assigns,
        count: length(assigns.marks),
        words: Enum.map(assigns.marks, & &1.text),
        close: close_marks(assigns.id),
        escape: escape_marks(assigns.id)
      )

    ~H"""
    <div
      id={@id}
      data-testid={@testid}
      data-marks={@count}
      class="group/marks absolute z-[13] flex flex-col items-start hover:z-30 focus-within:z-30 data-[open]:z-30"
      style={@style}
      phx-click-away={@close}
      phx-window-keydown={@escape}
      phx-key="Escape"
    >
      <button
        type="button"
        data-marks-chip
        aria-expanded="false"
        aria-controls={"#{@id}-list"}
        aria-label={
          gettext("{$count} marks: {$words}", count: @count, words: Enum.join(@words, "; "))
        }
        phx-click={
          JS.toggle_attribute({"data-open", "true"}, to: "##{@id}")
          |> JS.remove_attribute("data-shut", to: "##{@id}")
          |> JS.toggle_attribute({"aria-expanded", "true", "false"})
        }
        phx-blur={JS.remove_attribute("data-shut", to: "##{@id}")}
        class={[
          mark_chip(),
          "max-w-full cursor-pointer outline-none hover:border-(--pb-focus) focus-visible:ring-2 focus-visible:ring-(--pb-focus-glow) group-data-[open]/marks:border-(--pb-focus)"
        ]}
      >
        <span class="truncate">{hd(@words)}</span>
        <span
          aria-hidden="true"
          class="flex-none rounded-full bg-(--pb-focus) px-1 text-[9px] leading-[11px] text-(--pb-float)"
        >
          +{@count - 1}
        </span>
      </button>
      <div class="hidden pt-1 group-hover/marks:block group-focus-within/marks:block group-data-[open]/marks:block">
        <ul
          id={"#{@id}-list"}
          data-marks-list
          class="group-data-[shut]/marks:hidden w-max min-w-[160px] max-w-[260px] rounded-[10px] border border-(--pb-border) bg-(--pb-float) p-1.5 shadow-[0_6px_18px_rgba(30,28,24,0.12)]"
        >
          <li :for={mark <- @marks} data-mark>
            <button
              :if={mark.target}
              type="button"
              data-mark-target={mark.target}
              aria-label={gettext("{$words}: go to it", words: mark.text)}
              phx-click={JS.push("graph_goto", value: %{id: mark.target}) |> JS.exec("data-close")}
              data-close={@close}
              class="flex w-full cursor-pointer items-center gap-1.5 rounded-[6px] border-0 bg-transparent px-1.5 py-1 text-left text-[11px] font-semibold text-(--pb-text-2) outline-none hover:bg-(--pb-focus-soft) hover:text-(--pb-focus) focus-visible:ring-2 focus-visible:ring-(--pb-focus-glow)"
            >
              <span aria-hidden="true" class="size-1.5 flex-none rounded-full bg-(--pb-focus)" />
              <span class="min-w-0 break-words">{mark.text}</span>
              <span aria-hidden="true" class="ms-auto flex-none ps-1">→</span>
            </button>
            <span
              :if={!mark.target}
              class="flex items-center gap-1.5 rounded-[6px] px-1.5 py-1 text-[11px] font-semibold text-(--pb-text-2)"
            >
              <span aria-hidden="true" class="size-1.5 flex-none rounded-full bg-(--pb-focus)" />
              <span class="min-w-0 break-words">{mark.text}</span>
            </span>
          </li>
        </ul>
      </div>
    </div>
    """
  end

  # A press anywhere else closes the pinned list and lets hover and focus open it again.
  defp close_marks(id) do
    "##{id}"
    |> then(&JS.remove_attribute("data-open", to: &1))
    |> JS.remove_attribute("data-shut", to: "##{id}")
    |> JS.set_attribute({"aria-expanded", "false"}, to: "##{id} [data-marks-chip]")
  end

  # Escape reaches every chip on the canvas, so each step picks only a chip whose list is shown:
  # pinned, hovered or holding the focus. That list is shut, and a pinned one hands the focus back
  # to its chip, before the pin itself goes.
  defp escape_marks(id) do
    "##{id}:is([data-open], :hover, :focus-within)"
    |> then(&JS.set_attribute({"data-shut", "true"}, to: &1))
    |> JS.focus(to: "##{id}[data-open] [data-marks-chip]")
    |> JS.remove_attribute("data-open", to: "##{id}")
    |> JS.set_attribute({"aria-expanded", "false"}, to: "##{id} [data-marks-chip]")
  end

  # One mark as the canvas draws it: `%{text:, target:}`, from words or from a map with atom or
  # string keys; a target that is not a non-empty string is none.
  defp mark(%{} = mark) do
    target = Map.get(mark, :target, Map.get(mark, "target"))

    %{
      text: to_string(Map.get(mark, :text, Map.get(mark, "text", ""))),
      target: if(is_binary(target) and target != "", do: target)
    }
  end

  defp mark(words), do: %{text: to_string(words), target: nil}

  defp mark_text(mark), do: mark(mark).text

  # The chip's look, one for the card and the outline: tinted, ringed and solid, so it reads over a
  # card's border in both themes.
  defp mark_chip,
    do:
      "inline-flex h-[14px] items-center gap-1 whitespace-nowrap rounded-full border border-(--pb-focus-line) bg-(--pb-focus-soft-2) px-1.5 text-[10px] font-semibold leading-[12px] text-(--pb-focus)"

  attr(:marks, :list, required: true)
  attr(:testid, :string, required: true)

  # The kind's marks in an outline row, after the part: one chip, the list in its title and in its
  # accessible words, since a row is itself the button that chooses the part.
  defp row_marks(%{marks: []} = assigns), do: ~H""

  defp row_marks(assigns) do
    assigns = assign(assigns, :marks, Enum.map(assigns.marks, &mark_text/1))

    ~H"""
    <span
      data-testid={@testid}
      data-marks={length(@marks)}
      title={Enum.join(@marks, "\n")}
      class={[mark_chip(), "max-w-[45%] flex-none"]}
    >
      <span class="truncate">{hd(@marks)}</span>
      <span
        :if={length(@marks) > 1}
        aria-hidden="true"
        class="flex-none rounded-full bg-(--pb-focus) px-1 text-[9px] leading-[11px] text-(--pb-float)"
      >
        +{length(@marks) - 1}
      </span>
      <span :if={length(@marks) > 1} class="sr-only">{Enum.join(tl(@marks), "; ")}</span>
    </span>
    """
  end

  # A node's chip: on the top edge of the node's card, a row's width in from its left side, half
  # over the gap above it (the header's foot, for the first node) and half in its own top padding.
  defp node_marks_style(node, card),
    do:
      "left:#{node.x - card.x + @mark_in}px; top:#{node.y - card.y - @mark_up}px; max-width:#{node.w - 2 * @mark_in}px"

  # A container's chip: on the top edge of its card, outside its header.
  defp card_marks_style(card),
    do: "left:#{@mark_in + 2}px; top:#{-@mark_up}px; max-width:#{card.w - 2 * (@mark_in + 2)}px"

  # A `graph` option the kind may leave out, read as its value or `nil`.
  defp set({:ok, value}), do: value
  defp set(_unset), do: nil

  attr(:session, :map, required: true, doc: "the `MishkaCmsBuilder.DocumentSession`")
  attr(:kind, :atom, default: nil)
  attr(:overlay, :map, default: %{}, doc: "the live state the kind draws over its nodes")

  attr(:marks, :map,
    default: %{},
    doc: "the kind's `marks/2`: the words drawn on each node and container, by its id"
  )

  @doc """
  The graph as a tree, drawn as the page editor's Layers rows are: every container on the stage,
  then what it holds as the canvas draws it (`MishkaCmsBuilder.Graph.members/2`), each node one
  step in and each container inside it one step in with what it holds a step further, then where
  its edges go (each one chosen with a press, as on the canvas). Each row is drawn with the kind's
  own `node_component`, `container_component` and `edge_label_component`, as its card is, and a
  press on a row chooses its part.
  """
  @impl MishkaCmsBuilderWeb.Canvas
  def outline(%{session: session} = assigns) do
    kind = assigns.kind || session.kind

    assigns =
      assign(assigns,
        graph: session.document,
        words: Op.words(kind),
        tree: %{
          graph: session.document,
          selection: session.selection,
          marks: assigns.marks,
          overlay: assigns.overlay,
          node_component: kind |> Info.graph_node_component() |> set(),
          container_component: kind |> Info.graph_container_component() |> set(),
          edge_label_component: kind |> Info.graph_edge_label_component() |> set(),
          siblings: siblings(session.document)
        }
      )

    ~H"""
    <div id="pb-graph-outline" class="min-h-0 flex-1 overflow-auto bg-(--pb-work-canvas) p-6">
      <Panels.empty_card
        :if={@graph.containers == []}
        id="pb-outline-empty"
        words={@words}
        library?={assigns[:library?] == true}
        editable?={assigns[:editable?] != false}
        class="mx-auto max-w-xl"
      />
      <div
        :if={@graph.containers != []}
        class="mx-auto max-w-xl rounded-[14px] border border-(--pb-border-strong) bg-(--pb-float) p-2 shadow-[0_1px_2px_rgba(0,0,0,.05)]"
      >
        <ul role="tree" aria-label={gettext("Outline")} class="space-y-px">
          <.outline_branch
            :for={container <- Graph.top(@graph)}
            container={container}
            depth={0}
            tree={@tree}
          />
        </ul>
      </div>
    </div>
    """
  end

  attr(:container, Container, required: true)
  attr(:depth, :integer, required: true)
  attr(:tree, :map, required: true, doc: "the graph, the selection and the kind's faces")

  # One container's row and, one step in, what it holds and where its edges go.
  defp outline_branch(assigns) do
    assigns =
      assign(assigns,
        members: Graph.members(assigns.tree.graph, assigns.container.id),
        edges: leaving(assigns.tree.graph, assigns.container.id),
        chosen?: selected?(assigns.tree.selection, :container, assigns.container.id)
      )

    ~H"""
    <li
      id={"pb-outline-container-#{@container.id}"}
      role="treeitem"
      aria-level={@depth + 1}
      aria-expanded="true"
      aria-selected={to_string(@chosen?)}
    >
      <button
        type="button"
        phx-click="select"
        phx-value-type="container"
        phx-value-id={@container.id}
        aria-current={to_string(@chosen?)}
        class={outline_row(@chosen?, "font-bold")}
        style={outline_indent(@depth)}
      >
        <span class={["grid size-[15px] flex-none place-items-center", outline_glyph(@chosen?)]}>
          <Panels.icon name={:frames} size={13} />
        </span>
        <.part
          component={@tree.container_component}
          container={@container}
          inside={inside(@tree.graph, @container)}
          selected?={@chosen?}
        >
          <span class="min-w-0 flex-1 truncate">{@container.label}</span>
          <span
            :if={@container.badge}
            class="flex-none rounded-full bg-(--pb-fill) px-1.5 py-px text-[9.5px] font-semibold uppercase tracking-[0.06em] text-(--pb-text-muted)"
          >
            {@container.badge}
          </span>
        </.part>
        <.row_marks marks={Map.get(@tree.marks, @container.id, [])} testid="container-mark" />
      </button>
      <ul
        :if={@members != [] or @edges != []}
        role="group"
        class="relative space-y-px before:absolute before:inset-y-1 before:left-[var(--pb-outline-guide)] before:w-px before:bg-(--pb-border)"
        style={"--pb-outline-guide:#{outline_guide(@depth)}px"}
      >
        <%= for member <- @members do %>
          <.outline_branch
            :if={match?(%Container{}, member)}
            container={member}
            depth={@depth + 1}
            tree={@tree}
          />
          <li
            :if={match?(%Graph.Node{}, member)}
            id={"pb-outline-node-#{member.id}"}
            role="treeitem"
            aria-level={@depth + 2}
            aria-selected={to_string(selected?(@tree.selection, :node, member.id))}
          >
            <button
              type="button"
              phx-click="select"
              phx-value-type="node"
              phx-value-id={member.id}
              aria-current={to_string(selected?(@tree.selection, :node, member.id))}
              class={outline_row(selected?(@tree.selection, :node, member.id), "font-medium")}
              style={outline_indent(@depth + 1)}
            >
              <.part
                component={@tree.node_component}
                node={member}
                selected?={selected?(@tree.selection, :node, member.id)}
                overlay={@tree.overlay}
              >
                <span class="min-w-0 flex-1 truncate">{member.label}</span>
              </.part>
              <.row_marks marks={Map.get(@tree.marks, member.id, [])} testid="node-mark" />
            </button>
          </li>
        <% end %>
        <li
          :for={edge <- @edges}
          id={"pb-outline-edge-#{edge.id}"}
          role="treeitem"
          aria-level={@depth + 2}
          aria-selected={to_string(selected?(@tree.selection, :edge, edge.id))}
        >
          <button
            type="button"
            phx-click="select"
            phx-value-type="edge"
            phx-value-id={edge.id}
            aria-current={to_string(selected?(@tree.selection, :edge, edge.id))}
            class={[
              outline_row(selected?(@tree.selection, :edge, edge.id), "font-medium"),
              "text-(--pb-text-3)"
            ]}
            style={outline_indent(@depth + 1)}
          >
            <span class="grid size-[15px] flex-none place-items-center text-(--pb-text-faint)">
              <Panels.icon name={:arrow_right} size={12} />
            </span>
            <span class="flex-none font-semibold text-(--pb-text-code)">
              {target_label(@tree.graph, edge.to)}
            </span>
            <span :if={edge.label || edge.max_visits} class="min-w-0 truncate">
              ·
              <.part
                component={@tree.edge_label_component}
                edge={edge}
                siblings={@tree.siblings[edge.id]}
                selected?={selected?(@tree.selection, :edge, edge.id)}
              >
                {edge.label}
              </.part>
            </span>
          </button>
        </li>
      </ul>
    </li>
    """
  end

  # The page editor's Layers row: full width, rounded, the chosen one tinted.
  defp outline_row(chosen?, weight) do
    [
      "flex min-h-[30px] w-full items-center gap-2 rounded-[9px] border py-[5px] pr-[9px] text-left font-['Space_Grotesk'] text-[12px] outline-none focus-visible:ring-2 focus-visible:ring-(--pb-focus-glow)",
      (chosen? && "border-(--pb-focus-line) bg-(--pb-focus-soft) font-bold text-(--pb-focus-ink)") ||
        "border-transparent text-(--pb-text-2) hover:bg-(--pb-hover) #{weight}"
    ]
  end

  defp outline_glyph(true), do: "text-(--pb-focus)"
  defp outline_glyph(false), do: "text-(--pb-text-muted)"

  defp outline_indent(depth), do: "padding-left:#{9 + depth * 16}px"

  # Where the line that joins a container's rows runs: under its own glyph's middle.
  defp outline_guide(depth), do: 16 + depth * 16

  # The edges that leave the container `id` or one of its nodes, in the graph's order.
  defp leaving(graph, id) do
    from = MapSet.new([id | Enum.map(Graph.nodes_of(graph, id), & &1.id)])
    Enum.filter(graph.edges, &MapSet.member?(from, &1.from))
  end

  defp inside(_graph, %Container{parent: nil}), do: nil
  defp inside(graph, %Container{parent: parent}), do: target_label(graph, parent)

  defp line_label(graph, edge) do
    gettext("Line from {$from} to {$to}",
      from: target_label(graph, edge.from),
      to: target_label(graph, edge.to)
    )
  end

  # The drawn lines by the card they leave: a card's own, and those of the steps it holds, so the
  # card can carry each line's keyboard stop.
  # The edges that leave the same container as each edge, in their list order, by the edge's
  # id: one pass over the nodes and one over the edges, once a render.
  defp siblings(%Graph{nodes: nodes, edges: edges}) do
    homes = Map.new(nodes, &{&1.id, &1.container})

    edges
    |> Enum.group_by(&Map.get(homes, &1.from, &1.from))
    |> Enum.flat_map(fn {_home, group} -> Enum.map(group, &{&1.id, group}) end)
    |> Map.new()
  end

  defp lines_out(graph, routes) do
    graph.edges
    |> Enum.filter(&Map.has_key?(routes, &1.id))
    |> Enum.group_by(&source_card(graph, &1.from))
  end

  defp source_card(graph, id) do
    case Graph.get(graph, id) do
      %Graph.Node{container: container} -> container
      _container -> id
    end
  end

  defp target_label(graph, id) do
    case Graph.get(graph, id) do
      %{label: label} when is_binary(label) -> label
      _none -> id
    end
  end

  defp points(points), do: Enum.map_join(points, " ", fn {x, y} -> "#{x},#{y}" end)

  defp walked(%{walked: walked}, id) when is_map(walked) do
    case Map.fetch(walked, id) do
      {:ok, true} -> "yes"
      {:ok, :now} -> "now"
      _not_walked -> "no"
    end
  end

  defp walked(_overlay, _id), do: nil

  defp walking?(%{walked: walked}) when is_map(walked), do: :now in Map.values(walked)
  defp walking?(_overlay), do: false

  defp drawn_line(line, nil), do: line
  defp drawn_line(line, ends), do: Keyword.put(line, :ends, ends)

  # An arc from a box to itself carries its "+" on its outer leg, just under its label on the far
  # leg and level with the box's corner, clear of the lines that leave the box's side lower down.
  defp plus_at(%{shape: :self, points: [_start, {x, start}, {x, far} | _rest]}) do
    toward = if start > far, do: 1, else: -1
    "translate(#{x} #{far + toward * @plus_under})"
  end

  # Any other line carries it half way between the start of the leg its middle is on and that
  # middle, so a press on the middle of a line, where its badge is or would be, opens its menu.
  # A line too short for that point to keep `@plus_clear` from both its ends has no "+": the
  # middle is no place for it either, since a chosen line's badge sits there, and its menu's
  # "Add a step here" does the same.
  defp plus_at(%{label: {lx, ly}, points: points}) do
    {x, y} =
      points
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.find_value({lx, ly - 20}, fn [{ax, ay}, {bx, by}] ->
        on_leg?({lx, ly}, {ax, ay}, {bx, by}) && {div(ax + lx, 2), div(ay + ly, 2)}
      end)

    if Enum.all?([hd(points), List.last(points)], &(apart({x, y}, &1) >= @plus_clear)),
      do: "translate(#{x} #{y})"
  end

  defp apart({x, y}, {ex, ey}), do: :math.sqrt((x - ex) ** 2 + (y - ey) ** 2)

  defp on_leg?({x, y}, {ax, ay}, {bx, by}),
    do: x >= min(ax, bx) and x <= max(ax, bx) and y >= min(ay, by) and y <= max(ay, by)

  # The two ends of the chosen edge, each a handle an editor carries to another card.
  defp edge_ends(true, {:edge, id}, scene, graph) do
    case {Enum.find(graph.edges, &(&1.id == id)), scene.routes[id]} do
      {nil, _route} -> []
      {_edge, nil} -> []
      {edge, route} -> [{edge, "from", hd(route.points)}, {edge, "to", List.last(route.points)}]
    end
  end

  defp edge_ends(_editable?, _selection, _scene, _graph), do: []

  # The chosen edge's bend: on the leg it turns on (neither its first nor its last), a handle an
  # editor drags across that leg (`axis` `:y` for a level leg, `:x` for an upright one). It sits at
  # the leg's middle, or beside the line's badge when the badge is there, so it never hides the
  # badge's words: along the leg when the leg has room, else just past the badge.
  defp edge_bend(true, {:edge, id}, scene, opts) do
    with %{points: [_, _, _, _ | _] = points, shape: shape} = route when shape != :self <-
           scene.routes[id],
         index = div(length(points) - 1, 2) |> max(1) |> min(length(points) - 3),
         {{x1, y1}, {x2, y2}} <- {Enum.at(points, index), Enum.at(points, index + 1)} do
      axis = if y1 == y2, do: :y, else: :x
      reach = badge_reach(Graph.get(scene.graph, id), opts)
      [{id, axis, bend_at(axis, {x1, y1}, {x2, y2}, route.label, reach)}]
    else
      _none -> []
    end
  end

  defp edge_bend(_editable?, _selection, _scene, _opts), do: []

  @badge_tall 22

  # Half the width of the badge a chosen line shows: its words, or the ghost badge's.
  defp badge_reach(edge, opts) do
    case Layout.label_text(edge, opts) do
      text when is_binary(text) and text != "" -> div(Layout.label_width(text) + 18, 2)
      _none -> 34
    end
  end

  defp bend_at(:y, {x1, y}, {x2, _y}, {lx, ly}, reach) when abs(ly - y) < @badge_tall,
    do: beside(min(x1, x2), max(x1, x2), round(lx), reach, &{&1, y}, {round(lx), y + @badge_tall})

  defp bend_at(:x, {x, y1}, {_x, y2}, {lx, ly}, reach) when abs(lx - x) < reach,
    do:
      beside(
        min(y1, y2),
        max(y1, y2),
        round(ly),
        div(@badge_tall, 2),
        &{x, &1},
        {x + reach + 12, round(ly)}
      )

  defp bend_at(_axis, {x1, y1}, {x2, y2}, _label, _reach), do: {div(x1 + x2, 2), div(y1 + y2, 2)}

  # The first spot on the leg from `low` to `high` clear of a badge centred at `at` reaching
  # `reach` along it: the middle, then either side of the badge; `past` when none is.
  defp beside(low, high, at, reach, point, past) do
    clear = reach + 10

    [div(low + high, 2), at - clear, at + clear]
    |> Enum.find(&(&1 >= low + 4 and &1 <= high - 4 and abs(&1 - at) >= clear))
    |> case do
      nil -> past
      spot -> point.(spot)
    end
  end

  # Every shared trunk once, with the ids of the edges that run along it.
  defp trunks(scene) do
    scene.routes
    |> Enum.flat_map(fn {id, route} -> Enum.map(Map.get(route, :trunks, []), &{&1, id}) end)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.sort()
  end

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

  defp port_label(name, :left), do: gettext("Draw a line from {$name}, left side", name: name)
  defp port_label(name, :right), do: gettext("Draw a line from {$name}, right side", name: name)
  defp port_label(name, :top), do: gettext("Draw a line from {$name}, top side", name: name)
  defp port_label(name, :bottom), do: gettext("Draw a line from {$name}, bottom side", name: name)

  defp end_label("from"), do: gettext("Move where this line starts")
  defp end_label("to"), do: gettext("Move where this line ends")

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

  defp tone(tones, tone), do: KindParts.edge_colours(tones, tone)

  # The id of the arrowhead an edge's tone ends in: its name, or `hex-rrggbb` for its own colour.
  defp arrow_id("#" <> digits), do: "pb-graph-arrow-hex-" <> digits
  defp arrow_id(tone), do: "pb-graph-arrow-#{tone}"

  # The colours of their own the edges are drawn in, one arrowhead each.
  defp hex_tones(routes),
    do: for({edge, _route} <- routes, Edge.hex?(edge.tone), uniq: true, do: edge.tone)

  # The glow under the chosen line: violet, or the line's own colour, a third as strong, when it
  # has one.
  defp halo_stroke(%{tone: tone}) do
    case Edge.hex?(tone) do
      true -> tone
      false -> "rgba(139,135,234,.38)"
    end
  end

  defp halo_opacity(%{tone: tone}), do: Edge.hex?(tone) && ".34"

  # A line's width, one more when it is chosen, never thinner than 3 px then.
  defp stroke(width, true), do: max(width + 1, 3)
  defp stroke(width, false), do: width

  # Which edges show a badge: those with a label or with words among their siblings, and the chosen
  # one for an editor even without either (a ghost badge, worded by the kind's
  # `edge_label_component`), so there is something to press for its menu.
  defp badges(%{document: %{edges: edges}, selection: selection}, siblings, words, editable?) do
    Map.new(edges, fn edge ->
      text = edge.label || words.(edge, siblings[edge.id])
      {edge.id, badge(text, editable? and selected?(selection, :edge, edge.id))}
    end)
  end

  # A kind's words for an edge beside the others that leave its card, when its component's module
  # says them (`label_text/2`).
  defp beside_words(kind) do
    with {:ok, {module, _function}} <- Info.graph_edge_label_component(kind),
         true <- Code.ensure_loaded?(module) and function_exported?(module, :label_text, 2) do
      &module.label_text/2
    else
      _none -> fn _edge, _siblings -> nil end
    end
  end

  defp badge(text, _chosen?) when is_binary(text) and text != "", do: :label
  defp badge(_edge, true), do: :ghost
  defp badge(_edge, false), do: nil

  defp badge_style(%{label: {x, y}}, colours),
    do:
      "left:#{x}px; top:#{y}px; color:#{colours.ink}; " <>
        "background-color:#{colours.fill}; border-color:#{colours.border}"

  # The ringed port at each end of every line, but the chosen one's, whose ends are handles.
  defp dots(routes, edge_ends) do
    handled = MapSet.new(edge_ends, fn {edge, _side, _at} -> edge.id end)

    for {edge, route} <- routes,
        not MapSet.member?(handled, edge.id),
        {side, at} <- [{"from", hd(route.points)}, {"to", List.last(route.points)}],
        do: {edge, side, at}
  end

  defp selected?({type, id}, type, id), do: true
  defp selected?(_selection, _type, _id), do: false
end
