# Handoff: visual editor, Track H (the hand)

Plan: the editor arrows plan, Wave 2, Track H (steps H1–H12). Builds on
`2026-12-02-editor-wave-0-1.md` (its contracts are kept; what Track H added to them is marked there
too). Branch `wt/graph-hand`, merged into `feat/editor-kinds` (PR #44).

## What the canvas does now

| Step | Commit | What an admin can do |
|---|---|---|
| H1 | `dd4bbf0` | Drag the bare stage to pan (mouse, pen, one finger). Ctrl/⌘ + wheel, a trackpad pinch or two fingers zoom about the pointer; the zoom is drawn at once and `graph_zoom` is pushed when it rests. |
| H2 | `fe93673` | A card drag follows the stage point under the pointer, so a wheel, pan or zoom mid-drag still lands it under the pointer. Within 40 px of the viewport's edge the viewport scrolls; the stage grows to hold the card; the stage is never smaller than the viewport. |
| H3 | `c26b896`, `801aa36` | A dragged card snaps to guides (edges and centres of the other cards, `snap guides`, default 6 px) and to `snap grid` when set; Alt moves freely. |
| H4 | `385b2fd` | Every edge has a 12 px wide unseen hit line: pressing it chooses the edge (labelled or not); Delete removes it. |
| kind host | `c04c305` | `Canvas.event/5` (ctx with the real actor), `{:window, module[, params]}` outcome, `graph_drop` passes the drop place. Approved by the integrator; touches `canvas.ex`, `kind_host.ex`, `kind_chrome.ex`. |
| H5 | `9a9ba24` | Ports on each card side (hover; a joined side always shows). Drag from a port: `graph_connect_start` lights the cards the kind takes (dry `new_edge/4` + `check/3`), the line snaps within 24 px, release on a card pushes `graph_connect`. Bare stage or Escape: nothing. |
| H6 | `ceb0868` | A chosen edge shows a handle on each end; carry one to another card: `graph_reconnect` → `:set_edge`. |
| H7 | `0eaaef2` | Nodes and library tiles are carried with pointer events (no HTML5 drag; works on touch); a line shows the exact index; `graph_move`/`graph_drop` carry `index`. The library drawer closes when a tile is carried out. |
| H8 | `b043692` | A tile let go on the bare stage makes a new container there holding the node, one undo step. |
| H9 | `ee919a8` | A container held 400 ms over another lights it; release → `graph_nest`. An inner container dragged off its parent comes out at the drop place (`graph_nest` with `container: ""` and `x`, `y`, one undo step). Every container has a grip now. |
| H10 | `ce8f1fb` | Shift-click on titles and a Shift-drag box choose several containers (held in the browser); dragging one moves all → `graph_place_many`; Delete with several asks once → `graph_remove_many`. |
| H11 | `c84ff92` | Arrow keys move the chosen container(s) 8 px (Shift 40 px); one `graph_place`/`graph_place_many` after 500 ms of rest, so a burst is one undo step. |
| H12 | `10e8735` | The Outline lists, under each container, where its edges go (target and label), each one choosable. |
| test | `e2baf44` | The wave-1 "asks the server as it goes" JS test no longer depends on machine speed (Date frozen). |
| fix | `6fcf007` | A node being carried is dimmed in place; a finger on a node never scrolls the page. |

## After tracks R and L (integrator's list, merged in at `f03a840`)

| Item | Commit | What |
|---|---|---|
| 1 | `d713e14` | `+ Group` passes the chosen group as `near` to the layout's `land/3`. The rest of `ed2-rl-graph-canvas-settle.patch` (settling `graph_place`, `graph_move`, library adds in the canvas) is not applied: item 2 settles every graph change in the session, so the canvas would settle twice. |
| 2 | `ee30771` | `DocumentSession` runs `Layout.settled/3` (with `Scene.options(kind)`) on every graph change: `apply_ops/4` folds the room ops in, `apply_op/3` applies them after its op in the same undo step, through the same funnel. A room op the funnel refuses leaves the op's own document. Kinds' own forms (`apply_op`) now push groups down and widen gaps. |
| 3 | `ec06868` | `KindHost.findings` appends `Scene.problems/2` (computed from the scene of the same render); a problem pinned to `edge:` draws a `!` marker on that arrow (`#pb-graph-edge-problem-<id>`). An unplaced edge has no line, so it shows only in the list. |
| 4 | `ad469ec` | New canvas outcome `{:all, outcomes}` (made in order, stops at the first not made). `+ Group` mints the id and answers `{:all, [apply, {:push, "pb:graph-reveal", %{id}}]}`; the hook scrolls a card out of view into the middle. Tidy up answers `{:all, [apply_all, {:push, "pb:graph-fit"}]}` (a fit alone when nothing moves). |
| 5 | `46d0ba7` | `Scene.options/1` adds `label_text` when the module of the kind's `edge_label_component` exports `label_text/1` (edge → the text it draws); `Layout.label_text/2` and `Layout.label_width/1` are what the router's label places, Tidy's gaps and the `:joined` widening use. Default: the edge's `label`. **Automation must add `label_text/1` (e.g. `"Redo, max 3"`) to its edge label module** to get the wider room. |

Rows walked again: E12 passes (+ Group with Check chosen lands right of it, on no card, chosen, scrolled
into view). E46: the condition pipe and the loop from the forms are clear of the cards, labels
readable, and the loop widened the gap (Call moved right); but the loop Call → Pause and the plain
pipe Pause → Call run in the same channel almost on one line (router, R).

## Events added to `GraphCanvas.event/5`

| Event | Payload | Outcome |
|---|---|---|
| `graph_connect_start` | `from` | `{:reply, %{targets: ids}}` |
| `graph_connect` | `from, to` | `new_edge/4` → `:add_edge` / `{:apply_all}` / `{:window, m, %{from, to}}` / `{:error, s}` |
| `graph_reconnect` | `id, end, to` | `:set_edge` |
| `graph_move` | `id, container, index` | `:move_node` (index now passed) |
| `graph_nest` | `id, container` or `id, "", x, y` | `:nest`, or `[:nest, :place]` |
| `graph_place_many` | `places: [%{id, x, y}]` | `{:apply_all, places, "Moved N containers"}` |
| `graph_remove_many` | `ids` | `{:apply_all, removes, "Removed N containers"}` |
| `graph_drop` (host) | `entry, container, index` or `entry, x, y` | `run({:add, node, target})`: at index, or a new container |

## The hook

`assets/js/pb_graph.js` (the hook), `assets/js/pb_graph/geometry.js` (pure: `zoomAbout`, `wheelZoom`,
`zoomIn`, `edgeSpeed`, `snapTo`, `portPoint`, `sideFacing`, `connectPath`, `nearestCard`, `cardAt`,
`dropIndex` and the wave-1 helpers), `assets/js/pb_graph/pieces.js` (node and tile carrying, mixed
into the hook). Pointer-follow states: `drag` (card; now with `ids`, `parent`, `nest`, `nudging`),
`pan`, `connecting` (a new line or a reconnect), `piece`, `marquee`. No new JS dependency.

`Phoenix.LiveView.JS` stays for every one-press action (select, zoom buttons, tidy, fit, delete,
view switch, the drawer toggles); the hook only follows the pointer and the keys.

## Checks run

- JS: `npx vitest run` — 27 files, all green (`pb_graph_hand.test.js` + `pb_graph.test.js`: 69).
- Elixir: `mix format --check-formatted`, `mix compile --warnings-as-errors --force`,
  `mix credo --strict` (no issues), `mix sobelow --config`, and
  `MIX_TEST_PARTITION=_edh mix test test/mishka_cms_builder/graph test/mishka_cms_builder_web/live/`.
  Two failures there are not Track H's: `UserDeleteLiveTest` ("the row has no Delete", the users
  admin table), failing the same on the base.
- Full `mix ci` (dialyzer) not run: the builder's older dialyzer warnings in `builder_live.ex` and
  `panels.ex` are out of Track H's files.

## Chrome (port 4032, DB `mishka_cms_automation_edh`, host `edh.localhost`)

Passed: E7, E8, E9, E10, E12, E25, E30, E14, E15, E16, E17, E18, E20, E22 (no edge on bare stage), E24, E26
(demo and workflow), E28, E29, E31, E32, E33 (demo and workflow), E34 (demo and workflow), E35,
E47. Screens: `scratchpad/screens/ed2-h-*.jpg`.

Not walked by Track H: E21, E23 (Automation's `new_edge/4`, Track A), E38–E40 (no device mode in
the Chrome extension; covered by JS tests with `pointerType: "touch"`), E45 (no 100-group seed in
`dev/graph_demo.ex`, integrator-owned).

## Seen in Chrome, for other tracks

- Router (R): an arrow runs straight through a card (Start → Done through Do the work); routes
  still leave side ports at the card's middle while the port dots sit on the header line; loop
  labels (`retry · 3×`) float off the line; two labels overlap after a reconnect.
- Layout (L): a group that grows (4 steps) overlaps the group under it; a card dropped on another
  stays on top of it; `+ Group` lands under everything.
- Automation: choosing an edge opens no Pipe tab in the rail; after a group is nested by drag, the
  open Group tab's "Inside group" still says "None" until it is reopened.
- Builder (integrator): flashes disappear before a person can read them (the connect refusal).

## Open

- `new_edge/4` `{:window, m}` from `graph_connect` is wired, but no LiveView test covers it: the
  demo kind has no `new_edge/4` (dev/graph_demo.ex is the integrator's).
- `graph_connect_start` lights containers only; `edges_join :nodes` ports are not drawn yet.
- The 100-group performance walk (plan 4.6) waits for the demo's seed.
