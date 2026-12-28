# Handoff: the tests wait for the page, not for a count of renders

## Done

- **`settled/1`** (`test/support/settled.ex`): waits until a page has no message waiting and no async read running, both
  seen at the same instant. `LiveCase` imports it. It took the place of 362 `render_async` calls in 48 files, and of the
  waits that three files had written for themselves.
- **The check** (`test/support/counted_renders.ex`, `test/mishka_cms_builder/counted_renders_test.exs`) finds a
  `render_async` outside `settled/1`, a page rendered twice in a row and a loop that only renders.
- **The pasted token with a wrong end** (`kind_host_flows_test.exs`): "xx" in place of the last two characters could give
  back the token that was signed, because base64 leaves out some bits of the last character. One character of the middle is
  changed now. The code was right: no token with other bytes was ever accepted.
- **"The rest is one press away"** (`agent_activity_test.exs`): the test wrote a change on the live page while the editor
  still made the sitting's first draft, which then took that change in. It waits for the draft first now.
- **`closing_test.exs`** slept and looked again in two places. It waits for the end of the flush's task, and for the
  session's own word that a write landed.
- **`card_preview_state_test.exs`** looked up to 200 times for a cache that is empty when the call answers: it looks once.

## Checks

| Check | Result |
|---|---|
| the History test, unchanged, on one scheduler | failed on its first run, twice: the read had finished and answered no row |
| 180,000 signed tokens with "xx" at the end | up to 1 in 256 was still the signed one; none with other bytes was accepted |
| the check on the old tests | red, with every place named |

## Files for agents

`docs/guardrails.md` and `docs/agents/testing.md` updated. Not needed: shapes, usage rules, glossary, ADR, friction and
`CHANGELOG.md`, because only tests changed.

## Next

Which history rows a sitting's first draft takes in is an issue of its own.
