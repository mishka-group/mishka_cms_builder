# Handoff: the address opens its draft, and Preview shares it

Points 1 and 2 of [mishka_cms_core#284](https://github.com/mishka-group/mishka_cms_core/issues/284).

## Done

- `?draft_id=` opens its draft on the connected mount (`visited/1` in `BuilderLive`), in the person's own session of it
  (`EditorSessionState.find_on/5`), else in a session of its own (`EditorSession.open/1` with `:draft`).
- What is being left is written first (`let_go/3`, through `Keeper.keep/4`), on the mount and for `open_draft`. The bar asks, and nothing
  moves, when somebody else is in the session, when the changes were made in Publish mode, or when the write fails.
- The address follows the session's draft (`readdress/1`, a `push_patch` with `replace: true`); `Paths.on_draft/2` and `Paths.draft_in/1`
  write and read it. `Shell.kept_notices/1` came out of `KindHost`, which uses it too.
- Preview's menu is always drawn where the section keeps drafts, and its link is that of the draft on the canvas alone.
- `@draft` goes when the session lets go of its draft; an autosave of a draft left since is not adopted.

## Checks

The results are in the pull request. The whole suite runs on GitHub. Dialyzer was not run: the CI has it off. Not opened in a browser.

## Files for agents

- `CHANGELOG.md`, `docs/INDEX.md`, the moduledoc of `BuilderLive`: updated.
- Skill, shapes, guide, usage rules, `GLOSSARY.md`, ADR, `FRICTION.md`, `TODO.md`: not needed, since no event, setting, resource or word
  is new.

## Next

- Opening a document without `draft_id` in a second tab moves the session of the first tab to the live page, as before.
- The status strip of an error page opens another status without its draft.
- An open editor does not hear that somebody else deleted its draft; its next write makes a new one.
