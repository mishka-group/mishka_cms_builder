# The map: our repos, and where a file goes

Two questions: **which repo** holds the thing, and **which folder** of this one. Read it before you add a file, a folder or a
dependency, and before you write something another repo may have already.

## The repos

All on `https://github.com/mishka-group/<name>`. To read one: a sibling checkout (`../<name>`) first, then `deps/<name>`, then GitHub.

| Repo | What it is for | Go there when |
|---|---|---|
| **The CMS** | | |
| `mishka_cms` | the Phoenix app that people run: config, installed extensions, demo image, the shared CI workflows | wiring an extension in, CI |
| `mishka_cms_core` | the engine: sites (tenants), accounts, permissions, settings, runtime pages and components, translations, mail, notifications, jobs | anything every extension needs; the reference for patterns |
| `mishka_cms_builder` | the visual editor of pages, layouts and components | the canvas, its panels, drag and drop |
| **Extensions of the CMS** | | |
| `mishka_blog` | posts, bloggers, comments, ratings, feeds | the reference for an extension |
| `mishka_document` | versioned docs in many languages, with reviews | the reference for an extension |
| `mishka_automation` | workflows, AI models and agents, MCP, channels, knowledge | anything with AI: other extensions ask it |
| `mishka_commerce` | the shop: products, stock, carts, orders | selling; still being built |
| `mishka_cms_migration` | brings a WordPress site into the CMS | imports from another system |
| `mishka_cms_auth_google`, `_github`, `_slack`, `_discord` | one sign-in provider each, as a plugin | the smallest real examples of a plugin |
| **Libraries, usable without the CMS** | | |
| `mishka_installer` | plugins, events and hooks | an extension point |
| `mishka_gervaz` | admin tables and forms as a DSL on Ash resources | a table, a form, a field type, an error a person sees |
| `guarded_struct` | structs with validation, sanitizing and nesting | the shape of an input, an option or an answer |
| `mishka_pay` | payments: Stripe, PayPal, more as plugins | any payment; the model for a package's `mix ci`, `AGENTS.md` and test kit |
| `mishka_slug` | slugs that keep the script of the language | an address made from a title |
| `mishka_chelekom` | UI components for Phoenix and LiveView | a component; also how we write Igniter tasks |

Private repos are not listed here, since this page may stand in a public one.

### Who depends on whom

```
guarded_struct
  ├─ mishka_installer ── mishka_pay
  ├─ mishka_slug
  └─ mishka_chelekom
mishka_gervaz

mishka_cms_core          uses installer, guarded_struct, gervaz, slug; so do most extensions
  ├─ mishka_cms_builder
  ├─ mishka_cms_auth_*
  └─ the extensions      blog, document, automation, migration; commerce also uses pay
        └─ mishka_cms    the host; ships with the builder, blog, document and the sign-ins
```

A dependency points up in this tree, never down: the core knows no extension, and a library knows no CMS. What two extensions
share goes into the core or a library. One extension reaches another as an optional dependency only: through its events, or with
modules that are compiled only when the other one is there. Such optional ones today: automation knows the builder, migration the blog.

## This project

```
mishka_cms_builder/
├── AGENTS.md                    the rules, read first; CLAUDE.md, GEMINI.md, .cursorrules only point to it
├── README.md                    what a person gets, how a host sets it up, every config key
├── GLOSSARY.md                  one word for one idea
├── FRICTION.md  TODO.md         what an agent had to guess; the known gaps
├── CHANGELOG.md  SECURITY.md
├── usage-rules.md, usage-rules/ for who builds on this package; ships with it
├── dependency-rules.md          where the rules of the dependencies are
├── mix.exs                      siblings through mishka_dep/2; the `ci` alias
│
├── lib/
│   ├── mishka_cms_builder/              what the editor knows
│   │   ├── mishka_cms_builder.ex        MishkaCmsBuilder: the Ash domain
│   │   ├── application.ex       starts the caches, presence, the hold and every plugin, listed in plugins/0
│   │   ├── resources/           the rows, with __actions/, __changes/, __checks/, __validations/
│   │   ├── editor_session.ex, editor_session/      one open page: its tree, selection and undo journal
│   │   ├── document_session.ex, document.ex, document/   one open document of an editor kind
│   │   ├── graph.ex, graph/     the graph canvas: scene, layout, arrows, operations
│   │   ├── tree/                patches of a page's tree
│   │   ├── states/              the ETS tables: sessions, undo history, card previews
│   │   ├── plugins/  activity/  the hooks on the core's events; the history as an Activity source
│   │   ├── marketplace.ex, marketplace/   what Studio shows: tokens, presets, kits
│   │   ├── live_view/           reading HEEx into JSON and back for the canvas
│   │   ├── dev/                 a demo kind and history seeds
│   │   └── *.ex                 one matter a file: blocks, snippets, mentions, presets, placement, classes, conditions, agents
│   └── mishka_cms_builder_web/          what is seen; may call the part above
│       ├── routes.ex            the editor and its canvas, both `:admin_standalone`
│       ├── sidebar_menu.ex      who may open them; neither is a link in the menu
│       ├── live/                builder_live (the page editor), canvas_live (its iframe), kind_* (the editor of a kind), graph_canvas, panels, shell
│       ├── templates/  ui_adapters/   how gervaz draws the editor's tables and forms
│       └── forms/               what a gervaz form calls
├── assets/                      js/: the hooks, bundled by the host; test/: their vitest tests, run with bun
├── config/                      only to run and test this repo alone
├── test/
│   ├── mishka_cms_builder/  mishka_cms_builder_web/   the same paths as lib/
│   ├── fixtures/                kits and components a test reads
│   └── support/                 test router, endpoint, LiveCase, test kinds, plugins/
│
├── docs/
│   ├── INDEX.md                 every page, start here
│   ├── STRUCTURE.md             this page
│   ├── principles/              how we write Elixir in any project
│   ├── agents/                  how it is done here, one topic a page
│   ├── adr/                     decisions, with their reasons
│   ├── artifacts/  handoffs/    illustrated guides; work passed on
│   └── REVIEW.md  contracts.md  guardrails.md
├── .claude/
│   ├── skills/                  the steps of a job
│   ├── hooks/                   stops commands that lose work
│   └── settings.json            what an agent may do
├── .github/                     CI, thin callers of the shared workflows
├── .githooks/                   the check before a commit, the notes before a push
└── LICENSES/  REUSE.toml        the licence of each file
```

## Where does it go?

| You have | It goes to |
|---|---|
| a rule about data | the resource, as a validation, a change or a policy |
| code one part uses | that part's `__` folder |
| code two parts use | the closest folder that holds both; the table of helpers has the details |
| something in the editor | the panel or `kind_*` file it belongs to in `lib/mishka_cms_builder_web/live/`; what it works out, in a pure module beside the others of `lib/mishka_cms_builder/` |
| a rule every page must satisfy, edited here or not | `mishka_cms_core`, in `Runtime.Authoring` |
| a point where others may join in | an event: its row and function in the core's `MishkaCmsCore.Builder.Events`, its call here |
| a rule for agents | the page of its topic; one line in `AGENTS.md` only when every task needs it |
| a reason somebody will ask for | a decision in `adr/` |

How a folder with `__` names its module, the rules for helpers, and the trees of the core, the builder and the host: the
`mishka-code-design` skill, `references/structure.md`.
