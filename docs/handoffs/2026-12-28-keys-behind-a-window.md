# Handoff: keys behind an open window, and Paste after a reload

## Done

- `modalOpen/0` (`assets/js/pb_graph/keys.js`) answers whether a window lies over the editor: `data-pb-modal` marks one that
  closes itself on Escape, as Gervaz's question does without a mark; `data-pb-over` one the page's own Escape closes (the page
  editor's sheet, the media preview).
- `PbShortcuts` sends no shortcut while one is open, nor one the canvas frame forwards. Two exceptions: Escape goes on as
  before, and ⌘S saves the page from the page editor's windows. In an editor kind ⌘S opens a window, so there it does nothing.
- `PbGraph` takes none of its own keys either: Delete, the arrows, ⌘C ⌘X ⌘V ⌘D, ⌘G, F2, Enter, Tab, Space, ⇧2 and the keys of
  Layers. Its question before several parts are removed carries `data-pb-modal` while it is asked.
- A panel beside the canvas (the Inspector, the code drawer) has no mark, so the keys go on there.
- The right-press menu offers Paste when this tab kept a copy of the kind (`keptClip/1`, now in `pb_graph/menu.js`). The page
  has it back since it opened (`clip_restore`), as for ⌘V.

## Checks

| Check | Result |
|---|---|
| `assets`: `vitest run` | 678 passed; 9 of them fail on the old code |
| `keyboard_test.exs`, `kind_overlay_test.exs`, `chrome_controls_test.exs`, warnings as errors | 162 passed |
| format, Credo on the touched files | clean |

Not run here: Dialyzer and the whole suite. Not opened in a browser.

## Files for agents

- `CHANGELOG.md`, `docs/INDEX.md`: updated.
- Usage rules, `GLOSSARY.md`, ADR, `FRICTION.md`, `TODO.md`: not needed.

## Next

An extension that draws a window of its own over the editor marks it with one of the two attributes.
