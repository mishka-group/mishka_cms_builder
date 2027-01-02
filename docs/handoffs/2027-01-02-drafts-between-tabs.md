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

## Published drafts, after that

- A draft published from a list is heard as an update to `status: :published` and lost like a deleted one (`draft_is_gone/2`). The page
  reads the live record again (`read_published/2`).
- The steps of an error page's kept draft are not collected by the publish of another status (`shipped/2`).

## Windows and sheets that hold fields

- `closing_window/3` in `BuilderLive` names the forms a box takes with it and asks only for those. `Windows.before_loss/3` counts every
  form of the page, and Page settings may wait under the Media sheet.
- The Code window's forms post nothing until Apply or Save, so their `phx-change` (`code_typed`) only marks them, as a field is left.
- The question is drawn once, last on the page, as a modal of its own: a sheet is no `data-pb-modal`, and its Escape comes from the
  keyboard hook.
- An editor kind's window asks when its form tells the page (`notify_dirty`). `Shell.close_outside/2` is gone.

## Checks

The results are in the pull request. The whole suite runs on GitHub. Dialyzer was not run: the CI has it off. Not opened in a browser.

## Files for agents

- `CHANGELOG.md`, `docs/INDEX.md`, the moduledocs of `BuilderLive` and `SelfLoop`: updated.
- Skill, shapes, guide, usage rules, `GLOSSARY.md`, ADR, `FRICTION.md`, `TODO.md`: not needed, since no event, setting or resource is
  new.

## Next

- `Drafts.autosave/8` in the core writes into a published row when it is handed its id. `Keeper.put_draft/6` sees the answer and makes a
  new draft, so nothing is lost, but the published row has the change too.
- A kept draft of an error page that was behind the error page before the publish may hold an older entry of another status. It is kept
  too, since nothing says which of the two is the person's work.
