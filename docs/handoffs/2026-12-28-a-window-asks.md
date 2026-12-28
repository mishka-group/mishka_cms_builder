# Handoff: the kind's window and the History sheet ask before they close

## Done

- `KindHost` attaches `MishkaCmsCoreWeb.Live.Admin.Windows`, counts its window and its sheet as open (`:drawn`), and closes both
  through it, so what a form of one window left behind never counts for the next one.
- `close_window`, `close_sheet`, `shortcut escape` and another tab of the open sheet go through `Windows.before_loss/3`: they run at
  once while nothing is typed. A window's Escape that comes while the question is open belongs to the question.
- A form counts once it is mounted with `notify_dirty`. "Save a named draft" is. After a refused publish the note put back counts too.
- `KindHost.open_window/2` for a rail tab's own form, `KindHost.leave_window/0` for the X and Cancel of a window.
- `PbLeaveGuard`: a further Back while the question is open is stopped and sent to nobody, as long as something typed would go. Under
  a question with nothing typed Back goes.
- The Preview button of a kind with a `preview form` stops the preview that is drawn and opens the form for the next one
  (`preview_toggle`); "Back to editing" sends `preview_leave`.

## Checks

| Check | Result |
|---|---|
| `kind_*_test.exs`, `new_document_dialog_test.exs`, `shell_parts_test.exs`, warnings as errors | 433 passed |
| `assets`: `vitest run` | passed |
| format, Credo, Sobelow, `deps.audit`, `hex.audit`, `ex_dna` | clean |

Not run here: Dialyzer and the whole suite. Not opened in a browser.

## Files for agents

- `CHANGELOG.md`, `docs/INDEX.md`, the moduledoc of `KindHost`: updated.
- Usage rules, `GLOSSARY.md`, ADR, `FRICTION.md`, `TODO.md`: not needed.

## Next

An extension mounts its window's forms with `notify_dirty`. Without it a window closes as before.
