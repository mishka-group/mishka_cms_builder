# Handoff: who may change a shared draft, said in every tab

## Done

- **The hold reaches the panels at once.** `KindHost` told the session its lock in `:after_render`, and a panel's tab read
  it inside that render, so a tab was one drawing behind: the page that took the draft still read "press Edit here", the
  one that lost it kept its box. The lock is now said where the hold moves (claim, hand-over, idle), before the drawing.
- **`locked`** is handed to every tab a panel draws, beside `editable?`: why this page may not change the document, in a
  sentence (`KindHost.locked_said/1`), or `nil`. A window or drawer of a kind does not get it.
- **`Assistant.ask/3` refuses first.** A page that watches, looks at a version or runs a preview opens no ask.
- **The Audit's ring** shows "!" where no check says that it passed; the count stays in the title.
- **The page editor's bar on a phone** (below 480px): the four device buttons left the title block no width. They are rows
  of the ••• menu there (`#pb-more-devices`), and every ••• menu is as wide as the screen. `Shell.segment/1` takes `class`.
- **`CloseToAgents.plugins/0`** is a written list, so Sobelow has no finding left.

The page editor has no holder: two tabs of one page may both ask, and only its Published view takes the box away.

## Checks

| Check | Result |
|---|---|
| `kind_hold_test.exs` (two live pages, each way) and `assistant_test.exs` (no ask is opened) | the new tests fail on the old code |
| taking out the early word in `KindHost` alone | turns its test red again |
| format, Credo, Sobelow, `hex.audit`, `ex_dna --max-clones 4` | clean |
| the bar and its menu at 375x812 and 1440x700 | looked at in Chrome |

Not run here: Dialyzer and the whole suite; CI runs it. The lock takes tailwind 0.5.3: 0.5.2 refuses the certificates
github.com sends since the end of December, so no test that compiles a stylesheet could fetch the binary.

## Next

Nothing waits on this.
