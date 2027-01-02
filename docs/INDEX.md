# Mishka CMS Builder: handbook index

Short pages for people and agents. A page that is not reachable from here fails
`test/mishka_cms_builder/agent_files_test.exs`.

## The rules

| Page | Holds |
|---|---|
| [../AGENTS.md](../AGENTS.md) | the agent rules |
| [the `mishka-code-design` skill](../.claude/skills/mishka-code-design/SKILL.md) | how Mishka code is written |
| [the `verify` skill](../.claude/skills/verify/SKILL.md) | see a change working as a person would |
| [STRUCTURE.md](STRUCTURE.md) | all our repos and what each is for, and the tree of this one |
| [REVIEW.md](REVIEW.md) | what matters in a review here |
| [contracts.md](contracts.md) | fixed shapes: landing, report, commit, PR, issue, handoff |
| [guardrails.md](guardrails.md) | every check, what runs it and what it catches |
| [../dependency-rules.md](../dependency-rules.md) | where the usage rules of the dependencies are |
| [../usage-rules.md](../usage-rules.md) | for who builds on Mishka CMS Builder |
| [../GLOSSARY.md](../GLOSSARY.md) | the words this project uses |
| [../FRICTION.md](../FRICTION.md) | the guesses log |
| [../TODO.md](../TODO.md) | known gaps |
| [../SECURITY.md](../SECURITY.md) | how to report a security problem |
| [../README.md](../README.md) | what a person gets |

## Principles

[principles/README.md](principles/README.md): how we write Elixir in any project, one topic a page: simplicity, libraries, style, data,
errors, processes, telemetry, testing and performance.

## Guides

| Guide | About |
|---|---|
| [agents/working.md](agents/working.md) | clones, tests, browser checks, code to copy, known gaps |
| [agents/words.md](agents/words.md) | words a person reads |
| [agents/ash.md](agents/ash.md) | how Ash is used here |
| [agents/guarded-struct.md](agents/guarded-struct.md) | shapes |
| [agents/generators.md](agents/generators.md) | Igniter, macros, DSLs |
| [agents/extension-wiring.md](agents/extension-wiring.md) | routes, plugins, the host |
| [agents/admin-pages.md](agents/admin-pages.md) | the admin pages |
| [agents/tables-and-forms.md](agents/tables-and-forms.md) | gervaz |
| [agents/events-and-plugins.md](agents/events-and-plugins.md) | firing and hearing events |
| [agents/writing-a-plugin.md](agents/writing-a-plugin.md) | a plugin's contract, and plugins for other extensions |
| [agents/settings.md](agents/settings.md) | where a value lives, forms two people have open |
| [agents/outside-calls.md](agents/outside-calls.md) | keys, secrets, webhooks |
| [agents/testing.md](agents/testing.md) | the test harness, and how a kit is built |
| [agents/domain.md](agents/domain.md) | glossary and decisions, how to use them |
| [agents/insider.md](agents/insider.md) | watching a running node |
| [agents/recon.md](agents/recon.md) | one question to a running node, the calls of a function |
| [agents/debugging-tools.md](agents/debugging-tools.md) | which tool for which problem: insider, recon, PhoenixReplay, LiveDebugger, Argus |
| [agents/issue-tracker.md](agents/issue-tracker.md) | GitHub issues |
| [agents/triage-labels.md](agents/triage-labels.md) | labels |

## Decisions, guides, history

- [adr/README.md](adr/README.md): the decisions; the template is [adr/adr-template.md](adr/adr-template.md).
- [artifacts/README.md](artifacts/README.md): illustrated guides; none yet.
- [handoffs/README.md](handoffs/README.md): how a handoff is written. The editor's, of 2026-12-02:
  [wave 0 and 1, the contracts and the arrows](handoffs/2026-12-02-editor-wave-0-1.md),
  [wave 2, routing and layout](handoffs/2026-12-02-editor-wave-2-route-layout.md),
  [track H](handoffs/2026-12-02-editor-track-h.md) and [gaps E and K](handoffs/2026-12-02-editor-gaps-ek.md).
  Of 2027-01-02: [drafts between tabs](handoffs/2027-01-02-drafts-between-tabs.md) and
  [the run map and editor finds](handoffs/2027-01-02-run-map-and-editor-finds.md).
  Of 2027-01-01: [the address opens its draft](handoffs/2027-01-01-the-address-opens-its-draft.md),
  [a card stays where it is dropped](handoffs/2027-01-01-a-card-stays-where-it-is-dropped.md).
  Of 2026-12-28: [leaving the window that names a new document](handoffs/2026-12-28-leave-a-new-document.md),
  [who may change a shared draft](handoffs/2026-12-28-who-may-change-a-shared-draft.md),
  [keys behind an open window](handoffs/2026-12-28-keys-behind-a-window.md),
  [a window that asks before it closes](handoffs/2026-12-28-a-window-asks.md) and
  [the tests wait for the page](handoffs/2026-12-28-tests-wait-for-the-page.md).
