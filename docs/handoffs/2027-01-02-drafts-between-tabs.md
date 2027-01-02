# Handoff: drafts between tabs, and a card's line to itself

The nine points of [#128](https://github.com/mishka-group/mishka_cms_builder/issues/128).

## Done

- `start_fresh/2` in `BuilderLive` lets the session go with `let_go/3`, as `open_draft` does, and only then puts the live page on the
  canvas (`onto_live_page/1`, shared with the delete). The bar asks with `id: :live`.
- A draft deleted from elsewhere is heard (`destroyed` among `PageAgents`' draft topics) and kept on the session as `lost_draft`
  (`EditorSession.lose_draft/2`). While it is there, `autosave/1` writes nothing and the bar `#pb-lost-bar` asks. `Keeper.write_draft/6`
  writes such a session into a new draft made from the lost one (`Drafts.save_as/8`), so its settings are kept. `Keeper.keep_lost/2` is
  the button, `keep_on_the_way_out/1` the closed page.
- `leave_deleted/1` takes the page to the live one after its own delete, in the session's turn.
- `Presence.open?/1` says whether another living page is on a session; `live_session/1` leaves such a session alone.
- `MishkaCmsBuilder.SpentDraft` deletes the draft a publish shipped, or keeps an error page's draft that holds changes for another
  status.
- `Graph.Route.SelfLoop` has one shape, over the top; `side` and the mirrored arc are gone.
- `fit(ids, { say: true })` of the graph canvas goes down to the stage's `data-min`; a fit that comes by itself keeps `FIT_LEAST`.
- The drop pill wraps. `KindChrome.inspector/1` shows `locked` over a pale body, and the box that scrolls is no longer the inert one.

## Checks

The results are in the pull request. The whole suite runs on GitHub. Dialyzer was not run: the CI has it off. Not opened in a browser.

## Files for agents

- `CHANGELOG.md`, `docs/INDEX.md`, the moduledocs of `BuilderLive` and `SelfLoop`: updated.
- Skill, shapes, guide, usage rules, `GLOSSARY.md`, ADR, `FRICTION.md`, `TODO.md`: not needed, since no event, setting or resource is
  new.

## Next

- A draft published from the list of pages, not by an editor, stays as a published row: an editor open on it goes on writing to it.
- A kept draft of an error page that was behind the error page before the publish may hold an older entry of another status. It is kept
  too, since nothing says which of the two is the person's work.
