# Handoff: leaving the window that names a new document

## Done

`Panels.new_document/1` (`#pb-new-document`), for a page, a layout, a component and an error page:

- Its close button and Escape push `leave_new_document`. `BuilderLive` decides one message later, so a change the form
  sent right before the press is counted: `Ask.discard/3` when `Windows.dirty?/1`, else the list at once.
- `leave_new_document/0` dispatches `blur` to the focused field before the push, so typing that still waits for its
  debounce is sent first.
- The form has `notify_dirty`, and `mount_editor/7` calls the core's `Windows.attach/1`, which keeps what the form says
  and draws nothing itself.
- The question is drawn in `#pb-new-document-question` (`z-[97]`), because the core's question stands at `z-[60]` and
  this window at `z-[95]`. While it is open the window has no key of its own, so Escape closes the question alone.
- `data-pb-modal` on the window keeps the editor's `PbShortcuts` from answering the same Escape.

## Cancel

The form's own Cancel is asked by the core's `CancelAsks`, on the resource. The locked core, 0.0.11-alpha.2, does not have
it: there Cancel still leaves at once. The tests of Cancel are compiled only where the module exists; they were also run
against the core's master.

## Checks

| Check | Result |
|---|---|
| `new_document_dialog_test.exs`, the locked core | 21 passed; 18 of the first 20 failed on the old code |
| the same file, the core's master | 25 passed; without `notify_dirty` 14 of them fail, the four of Cancel too |
| the tests that open an editor for a new document | 586 passed: 583 in one run, the 3 that compile a stylesheet once the Tailwind binary was in place |
| format, Credo, `hex.audit`, `deps.audit`, `ex_dna --max-clones 4` | clean |
| Sobelow | one finding, there before this change: the module names of `CloseToAgents.plugins/0`, from two fixed lists |

Not run here: Dialyzer and the whole suite. Not opened in a browser.

## Files for agents

- `CHANGELOG.md`, `docs/INDEX.md`: updated.
- Usage rules, `GLOSSARY.md`, ADR, `FRICTION.md`, `TODO.md`: not needed; no new public function, word, decision or gap.

## Next

After the lock takes a core with `CancelAsks`, the tests of Cancel run by themselves: drop the condition around them.
