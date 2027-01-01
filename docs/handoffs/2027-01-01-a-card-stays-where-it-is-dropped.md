# Handoff: a card stays where it is dropped, to every side

[mishka_cms_builder#127](https://github.com/mishka-group/mishka_cms_builder/issues/127).

## Done

- A container's `x` and `y` may be negative. Everything is still counted from the stage's zero point, and the stage reaches left of and
  above it by its margin (`Graph.Layout.bounds/2`: `left`, `top`).
- Not chosen: moving every card on the drop so the smallest place is 8. It writes each card in the undo step and in "Compare", and it makes
  the places an agent or a second editor just read wrong.
- `Graph.Layout.clamp/2` only keeps a place within 1,000,000 px. Kinds that call it when they read a draft need no change.
- Three limits at 0 left the router: the outer lane (`route.ex`), and the corridor and the grid of the search (`route/search.ex`).
- `PbGraph` keeps the view still when that reach changes (`reachTo`, `keepStill`), under a drag and after a patch of anybody's change.
- `graph_drag` also answers `lands`, where the release puts what comes too near another card, from the same `Graph.Layout.settled/3`
  the session uses on the release. The hook draws an outline there.
- The canvas's `watching` is now `KindHost.locked_said/1`, so a try and an old version have their own sentence; `way_out` is the button
  beside it.

## Checks

The results are in the pull request. The whole suite runs on GitHub. Not opened in a browser by its author.

## Files for agents

- `CHANGELOG.md`, `docs/INDEX.md` and the moduledocs of `Graph.Layout`, `Graph.Layout.Place`, `Graph.Scene`, `GraphCanvas` and the hook:
  updated.
- Skill, shapes, guide, usage rules, `GLOSSARY.md`, ADR, `FRICTION.md`, `TODO.md`: not needed.

## Next

- An arc from a card to itself goes under the card when it stands less than the arc's height under the stage's zero point, as before
  (`Graph.Route.SelfLoop`), though there is stage above it now.
