# Handoff: visual editor, the gaps after Wave 2 (track ek)

Builds on `2026-12-02-editor-wave-0-1.md`, `2026-12-02-editor-wave-2-route-layout.md` and
`2026-12-02-editor-track-h.md`. Branch `wt/editor-ek`, merged into `feat/editor-kinds` (PR #44).
The Automation side is on `fix/editor-ek`, merged into `feat/stage-0-ground-work`.

## What the code now does

| Area | What |
|---|---|
| Router | Two edges each way between one pair of boxes never share sides: the one running back takes the outer lane under the boxes (beside them, for a column) (`Route.Sides.separate/2`). A loop (`tone: :loop` or `max_visits`) running back along a row takes that lane too, and goes round the cards between. Labels of such pairs no longer overlap. |
| Scene | `around/4` also routes the other edges at the far ends of a dragged card's lines, so every end keeps its resting slot and nothing hops on release. |
| Notices | The kind page draws its own notices (`KindChrome.notices/1`, the core flash group's ids and hook): an info leaves after 5 s, an error or warning stays until pressed. They sit under the top bar. A server `push_patch` (choosing a card) keeps them (`KindHost.patched/1` says them again). |
| Ports | A kind with `edges_join :nodes` gets ports on its nodes (left and right); `graph_connect_start` offers nodes; a line joins two nodes. The hook reads every line end from `[data-end]` (a node carries its stage box in `data-x`, `data-y`, `data-end-w`, `data-end-h`). |
| Hook | A press within 14 screen px of a chosen arrow's end carries that end even where a port lies over it (and a 14 px transparent hit circle). The arrow keys move the card just pressed, before the server marks it. No page text is selected during a pan, marquee or drag. A drag that grew and scrolled the stage keeps that room, so the page does not jump. The edge scroll is 12 px a frame and a drag grows the stage at most 1600 px. A move that does nothing says why (watching, or offline). A held drag lights only containers the kind accepts (`graph_nest_targets`). |
| Canvas | New groups are named "New group", "New group 2", …; a document's `load/1` may answer `hint:`, drawn at the end of the toolbar. |
| Demo | An id that starts with `many` opens 100 containers, 300 nodes and 150 edges (`GraphDemo.Document.many/0`). |
| Tests | `kind_connecting_test.exs` with `test/support/line_kind.ex`: the `{:window, …}`, `{:ok, edge}` and refusal answers of `new_edge/4`, node ports, nest targets, the hint. `UserDeleteLiveTest` answers the core's question window (core `b33f96c` moved Delete behind gervaz's `confirm title:`). |

## Numbers

Bench on the many seed (idle machine): `Scene.build` 20–23 ms, one card moved 23 ms, `Scene.around`
about 1 ms. Under the 50 ms line, so no route cache was added. One `graph_place` in a LiveView test
under load: one Scene build (about 20 ms), `handle_event` about 30 ms, two renders of 15 ms; the rest
of the 0.3–0.8 s seen was the machine's load (load average about 35), not repeated work.

## Open

- Dialyzer: the PLT rebuild did not finish under the machine's load, so the old warnings in
  `builder_live.ex` and `panels.ex` (two `MapSet.member?` opaque calls in `panels.ex`, near lines
  4384 and 4429; `Op.label/1` called with a plain map in `graph_canvas.ex` `graph_nest`) are not
  fixed. Sobelow is green (the skips were re-marked on the lines they moved to).
- Not built (no plan step or design for them): a hover "+" on an edge, a tile dropped on an arrow
  splices in, a stage that pans past its content when zooming out. The design's status chip is the
  toolbar's Live link already.
- Chrome walk of the touched rows was not done in this track (stopped on the owner's word).
