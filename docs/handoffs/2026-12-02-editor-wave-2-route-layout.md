# Handoff: visual editor, Wave 2, tracks R (routing) and L (layout)

Plan: the editor arrows plan, section 5, tracks R (R1–R8) and L (L1–L6), plus the Scene's one-pass
box index left open by `2026-12-02-editor-wave-0-1.md`. Branch `wt/graph-route-layout`, merged into
`feat/editor-kinds` (PR #44).

## What the code now does

| Step | What |
|---|---|
| perf(scene) | `Layout.boxes/2` works out every box in one pass (nodes by container, containers by parent); the Scene, its drag answer, its carried set and its drawing order read it. `Layout.inner_heights/2`, `Layout.bounds/2` take the boxes. |
| R1 | `Route.Sides`: an arrow leaves and enters by the sides that face each other (right→left, left→right, bottom→top, top→bottom); boxes too close, and a box's edge to itself, take the outer lane. Side ports sit on the header line (`ports anchor: :header`) or the middle (`:middle`); `ports sides` limits the sides. |
| R2 | `Route.Slots`: every end on one side gets its own slot, in the order of the other ends; ends that face their other ends line up with them when they fit, so a straight arrow does not step. |
| R3 | A stub of `edge stub` px out of every port; `d` rounds each turn by `edge corner` (quadratic curves); `points` keep the square corners (the hook's stretch is unchanged). |
| R4 | `Route.Search`: an elbow through a card turns elsewhere, then a corridor along a free lane (the lanes past every card last), then a bounded A* over the grid of card sides (length + 40 per bend). Cards are filed once per pass by cell (`index/2`) and narrowed per edge (`field/4`). An edge always has a line. The Scene names the outermost cards (`obstacles`) and counts `searched` (`shape: :around`) in its `:stop` telemetry. |
| R5 | `Route.Lanes`: middle legs of different lines in one channel are spread `edge lane` px apart; a lane that would cut a card takes the other side or stays. |
| R6 | `Route.Label`: a label slides along its line (longest leg first, 8 px steps from its middle) to the first place off every card and every label placed before it; longest labels first. |
| R7 | `Scene.problems/2`: an edge with an end that has no box is a warning pinned to `edge: id`. |
| R8 | test: a kind's own router draws the canvas and answers `graph_drag` (`test/support/routed_kind.ex`). |
| L1 | `Layout.land/3`: right of `opts[:near]` (a container on the stage), else under the last one, else the corner, at the nearest free place (`Layout.Place.free/4`). |
| L2 | `settle(graph, ids, why: :grew)` pushes the containers under a grown one down, in a cascade. |
| L3 | `settle(graph, ids, why: :placed)` (the default) moves a container let go on, or within 16 px of, another to the nearest free place, 40 px clear. |
| L4 | `Layout.Order`: ranks, barycentre sweeps (fewest crossings kept, never more than the graph's own order), level placement (a card at the mean of what feeds it). Tidy no longer depends on where the cards were: a second tidy changes nothing. `direction: :down` lays ranks out as rows. |
| L5 | The gap after a column is 96 + 8 per arrow leaving it (at most 12 lanes), and at least the two widest labels there + 96; containers with no edge go in a row under the rest. |
| L5+ | `settle(graph, edge_ids, why: :joined)`: a new labelled edge between two close side-by-side groups moves the right one, and everything from it on, right until the label fits. |
| L6 | test: a kind's own layout tidies and lands. |

`Layout.settled(graph, ops, opts)` is the one call a canvas needs: it tries the ops on the graph, and
appends the `place` ops the kind's layout (`opts[:layout]`) answers for the containers the ops placed
(`:placed`), made taller (`:grew`), and the edges they added (`:joined`). The result goes into
`{:apply_all, ops, label}` so the push is one undo step with the change.

## Contracts kept, and what is new

- Router callbacks and `Route.t()` unchanged. New optional `input` key `obstacles: [id]` (the Scene
  passes the top containers); without it the router works out the outermost boxes itself.
- Layout callbacks unchanged. `settle/3` reads `opts[:why]` (`:placed` default, `:grew`, `:joined`);
  a kind's own layout may ignore it.
- `Route.path/3` stays (a one-edge route); `Route.d/2` takes a corner radius (`d/1` is square).

## Not wired yet (needs track H or the integrator)

1. **The canvas does not call `Layout.settled/3` yet.** `graph_canvas.ex` is track H's. The patch is
   in the scratchpad, `ed2-rl-graph-canvas-settle.patch`: `graph_place`, `graph_move` and
   `run({:add, …})` go through `settled/3` (one `:apply` when nothing moves, else `:apply_all` with
   the op's label), and `run({:op, :add_container})` passes the selected container as `near`. It
   was applied to a scratch copy for the Chrome check and works (drop on a card settles, a grown group
   pushes, one ⌘Z undoes both).
2. **Changes that do not come through the canvas** (Automation's step, condition and loop forms) only
   settle if `DocumentSession` (or the host) runs `Layout.settled/3` with `Scene.options(session.kind)`
   on every graph op list before applying it. Recommended in `DocumentSession.fold/3`.
3. **`Scene.problems/2` is not listed yet.** `KindHost.findings/2` should append
   `Scene.problems(socket.assigns.scene, session.document)`; the canvas's `flagged/1` pins only
   `node:` problems, so an `edge:` one needs drawing on the arrow (track H).
4. **Reveal after + Group** (`pb:graph-reveal %{id}`) and **fit after Tidy** are host/hook work.
5. The label width is estimated from `edge.label` (7 px a character + 22); a kind whose
   `edge_label_component` draws more text (Automation adds ", max 3") gets a slightly narrow room.

## Checks run

- `mix test test/mishka_cms_builder/graph` and the kind LV tests (`kind_routing`, `kind_dragging`,
  `kind_editing`, `kind_host`, `kind_overlay`, `kind_saving`, `kind_parts`, `graph_test`): green.
- `mix format --check-formatted`, `mix credo --strict` (graph modules clean),
  `mix compile --warnings-as-errors`, `mix sobelow --config`; JS suite 27 files / 410 tests on the merge.
- Bench (`ed2-rl-bench.exs` in the scratchpad), 100 groups / 300 steps / 148 pipes, random graph:
  Scene.build ≈ 45–60 ms, after Tidy ≈ 55–65 ms (was 250 ms and 2.4 s before the index), drag
  answer (`Scene.around`) ≈ 2 ms, Tidy ≈ 7–10 ms, `settled` for a place ≈ 3 ms; no arrow through a
  card. The plan's 30 ms target for a full scene is not met on this random worst case.

## Chrome (port 4031, `edr.localhost`, scratch copy with the settle patch)

Demo: first load and after Tidy, no card overlap, no arrow through a card, no label on a card or
label (E6); Done dropped on Check settles under it (E5); four steps into Check push Done down, one ⌘Z
undoes step and push (E11); + Group with Check chosen lands right of it, chosen, on no card (E12, not
scrolled to: item 4); scattered cards then Tidy give the same clean layout (E13). Workflow "Pause a
minute, then call": Call left of, above, below Pause each enters on the facing side (E4); Call dropped
on Pause settles under it; a loop added by the form, then Tidy, has its label free (E46 after Tidy;
before Tidy the label is crowded until item 2 is wired). Screenshots `scratchpad/screens/ed2-rl-*.jpg`.
