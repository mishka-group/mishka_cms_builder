# Testing

`mix test` (the alias runs `ash.setup` first). The harness is the core's (`MishkaCmsCore.Test.*`, in its `lib/`), started by
`test/test_helper.exs`; what is only the editor's is in `test/support/`.

| Module | Gives |
|---|---|
| `MishkaCmsBuilder.LiveCase` | the page editor through its real LiveView: a signed-in `*` admin, a cached site and one page, and the helpers that drive the editor by its `pb-*` ids |
| `MishkaCmsBuilder.Test.Settled` | `settled/1`: waits until a page has no message waiting and no async read running. `LiveCase` imports it |
| `MishkaCmsCore.DataCase`, `MishkaCmsCore.ConnCase` | the sandbox; a `conn` |
| `MishkaCmsCore.Test.Factory`, `MishkaCmsCore.Test.Admin` | records; signed-in admins and their connections |
| `MishkaCmsCore.Test.Installer` | `register!/2` a plugin for one test |
| `test/support/*_kind.ex` | small editor kinds, one for each thing a kind may do (held, routed, audited, published and the like) |
| `test/support/plugins/` | `MishkaCmsBuilder.Test.Plugins.*`: plugins that probe a registry, a gate or a notice of the editor |
| `MishkaCmsBuilder.TestRouter`, `MishkaCmsBuilder.TestEndpoint` | the test host, on port 4108 |

- Jobs are manual: drain them. No sleeps or retries.
- A tenant change is tested with two sites; a permission change with someone who lacks it.
- A plugin test registers a probe; one left in Mnesia is swept at boot by the test helper.
- CI runs its partitions each on its own database (`MIX_TEST_PARTITION`).
- `config/test.exs` sends email to the Swoosh test adapter. The editor calls no outside service.
- Wait for a page with `settled/1`, never with `render_async/2` itself: it waits only for the reads that run when it is
  called, and a check (`counted_renders_test.exs`) finds it. For one event a test can name, `assert_receive` with a pattern.
- A wait lasts up to 30 seconds (`test_helper.exs` says why): a longer wait delays only a failure.
- A test tagged `:draft_css`, `:pre_elements` or `:apply_check` is left out against a core that lacks what it tests.
- The hooks have their own tests: `bun run test` in `assets/`.

- Every control has a `data-testid`.
- When a page hangs, a job stalls or a test waits on a message that never comes, watch the running node
  before guessing: [insider.md](insider.md), or [recon.md](recon.md) for one question.

## A structure that helps build the feature

A feature comes with the test structure that helps build it (a kit in `lib/`, contract cases per plugin
kind, stand-ins for outside services, and `Igniter.Test` for every mix task), not only tests of its
output.

Tests here are not a check of one output after the fact. Each feature comes with the test structure
that makes it easy to build, change and prove: a test kit, contract cases, stand-ins and fixtures,
as Mishka Pay and Igniter do. This page is why, and the rules. How a test waits, stays async and is proved is in the
`mishka-code-design` skill, `references/testing.md`.

## Learn from

| Pattern | Where | What to copy |
|---|---|---|
| A test kit shipped in `lib/` for the package and for every project that uses it | `mishka_pay/lib/mishka_pay/test.ex` (`MishkaPay.Test`) | `setup!/0` in `test_helper.exs`; `start_plugin!/1`, `await_plugin!/1` (waits on mishka_installer's message, never sleeps); `put_keys/3`, `stub_http/1` per test process through `$callers`, so tests stay `async: true`; `sweep!/1` to clean what a killed run left |
| A contract case every plugin passes, ours and a project's | `mishka_pay/lib/mishka_pay/provider_case.ex` (`use MishkaPay.ProviderCase, provider: …`) | one `use` line runs the whole contract; each stage adds its operations' contract to the case |
| Stand-ins for outside services | `mishka_pay/lib/mishka_pay/__test/` (`MishkaPay.Test.PayPal`), `mishka_pay/test/support/stripe/stripe_mock.ex` | answer as the real service does, with no keys and no network; live tests run only when their key is set (tags excluded in `test_helper.exs`) |
| Test resources and plugins | `mishka_pay/test/support/` (`ash/`, `providers/`, `listeners/`, `gates/`, `credentials/`) | small real Ash resources and plugins made for tests, a `DataCase` with the SQL sandbox |
| Testing a mix task or installer | `mishka_pay/test/mix/tasks/mishka_pay.install_test.exs`, Igniter's `Igniter.Test` (https://igniter.hexdocs.pm/Igniter.Test.html) | `phx_test_project()` / `test_project()`, `assert_creates/2`, `assert_has_patch/3`, `assert_unchanged/1`; run twice, assert nothing changes; all `async: true`, no files written |

## Learn how Igniter built its own test framework, and build ours the same way

Igniter did not test its tasks by their output files. It made a test framework for itself,
`Igniter.Test` (source: `deps/igniter/lib/igniter/test.ex`, docs:
https://igniter.hexdocs.pm/Igniter.Test.html), and every Igniter task is tested with it. Read the
source before writing our kit. What it does, and what ours copies:

| Igniter.Test | What it gives | The shape for ours (`MishkaCmsBuilder.Test`) |
|---|---|---|
| `test_project(files: …)`, `phx_test_project()` | a whole project in memory, nothing on disk, `async: true` | one call that makes a site, its actors, its plugins and a few rows in the sandbox |
| every assertion takes the igniter and returns it | tests read as one pipe | create, publish, sync, assert each, in one pipe |
| `assert_creates`, `assert_has_patch`, `assert_moves`, `assert_rms`, `refute_creates`, `assert_unchanged` | assert on the effect, as a diff, not on the whole output | assert on rows, mail, jobs and events, not on a whole struct |
| `assert_has_notice`, `assert_has_warning`, `assert_has_issue`, `assert_has_task` | what the task told the user and queued | what the site was told, what was refused and why, which job was queued |
| `apply_igniter/1` | carry the result into the next step of the test | go on from the rows, as after a restart |
| `diff/1`, `puts_diff/1` | show what changed when a test fails | the story of a record as text, line by line |
| run twice, `assert_unchanged` | proves the task is idempotent | the same webhook twice makes one change |

Names to start from, as mishka_automation planned them. None is here yet; the shape is the rule for a new kit: an
in-memory world, pipeable assertions on effects, a text view for failures.

```elixir
test_world(sites: [:one], plugins: [MyPlugin])
|> run!(record)
|> assert_step(:fetch, :ok)
|> assert_notified(:owner)
|> assert_refused("reason")
|> assert_enqueued(:send)
```

`continue!/1` goes on from the rows, as after a restart, and `puts_journal/1` prints the record as text, step by step.

## The structure

```
test/test_helper.exs                       starts the core's harness with this package's plugins, sweeps the test plugins
test/support/live_case.ex                  use MishkaCmsBuilder.LiveCase: the editor, driven
test/support/<name>_kind.ex                an editor kind with its document and its plugin
test/support/plugins/<name>.ex             MishkaCmsBuilder.Test.Plugins.*, swept at boot
test/fixtures/                             kits and components a test reads
test/mishka_cms_builder/                   one file per module or behaviour
test/mishka_cms_builder_web/live/   the page editor, one module a topic, so a partitioned run spreads them
assets/test/<hook>.test.js                 the hooks, in jsdom
```

A test plugin is named `MishkaCmsBuilder.Test.Plugins.<Name>`, so `test_helper.exs` sweeps the ones a killed run left registered. Rows a test
starts from come from the core's factory; a test whose subject is the action itself (its policy, its validation) calls the domain's
code interface. A dependency cannot reach this `test/support`: what another package needs to test its own editor kind goes into `lib/`.

## Rules

1. A feature lands with its test kit functions, contract case and stand-ins, not only its tests;
   the kit follows `Igniter.Test`'s shape (in-memory world, pipeable assertions on effects).
2. Wait on messages and telemetry (`assert_receive`), never `Process.sleep`, retries or a longer
   timeout.
3. `async: true` by default. A test is `async: false` only when it changes something every test sees
   (what it changes), and the reason is written at the top of the module.
4. No network: outside calls go through `Req.Test` stubs or a stand-in; live tests are tagged and
   excluded without their key.
5. Every mix task and installer, when there is one, is tested with `Igniter.Test`, including that a second run changes
   nothing.
6. The suite's setup (registry, repo, Oban, sweep) runs once in `test_helper.exs`, not per test.

7. A rule that must not touch the database proves it by counting the queries the test's own process made, from the repo's telemetry. How many rows came back is another question: a page that reads every row of a month into memory
   passes a query count, so a read that adds up has a bound on its rows too.
8. A row made with an actor is made as that person makes it, their permissions checked.
9. A new resource with a site has a test of two sites from its first commit (`test/mishka_cms_builder/resources/site_test.exs`).
10. Waiting for a page: a press or a filter answers before the table's own load does, so a helper waits until
    the page has no message and no async left, and answers the HTML. Never count renders. It waits for every page the test
    opened, as they share one database connection, and a read stopped inside a query ends that connection
    (`DBConnection.OwnershipError`).

## Which libraries are under test

CI tests against the **released** Mishka packages, a clone with siblings against the **unreleased** ones in the folders beside
it, so a green clone does not prove CI. What only a newer library has is asked for in one function, in the code and in the
test. A page offers nothing the library does not have.

## Speed

A site with a person in it costs some 18 ms and 28 queries, and the first use of an event in a run compiles it once, some 40 ms
(mishka_commerce). A test asks for the sites it needs and no more.

A slow test is a bug. Every task checks and fixes it:

- Run `mix test --slowest 10` on what the change touched; put the slowest list in the task report.
- A test over about 1 second, or a suite that got slower, is investigated before the commit: why
  (`async: false` without need, a sleep, a real HTTP call, a plugin started per test, a database
  set up per test, a large fixture, a compile in the test) and refactored to be fast.
- What made it slow, if it can come back, becomes a `FRICTION.md` row and then a check.
