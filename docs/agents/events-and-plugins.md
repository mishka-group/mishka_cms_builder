# Events and plugins: for an agent who fires one or adds a kind

How the editor asks and tells plugins, and how a new event or place is added. Every extension point is a `mishka_installer` event. How a
plugin itself is written: [writing-a-plugin.md](writing-a-plugin.md).

**The names and the payloads are the core's.** `MishkaCmsCore.Builder.Events` has the catalogue, one function for each event, and stays in
the core so an extension can ship a plugin for the editor without depending on this package. The editor calls those functions.

| Part | What it does | Module |
|---|---|---|
| the names | the only place an event of the editor is named, with its payload | `MishkaCmsCore.Builder.Events` |
| what is contributed | the checked shape of a rail, a tool, a command, a check and the like | `MishkaCmsCore.Builder.Descriptor` |
| an editor kind | a document of another extension that opens here | `MishkaCmsCore.Builder.Kind` (a DSL) |
| the agents | asked of the package that connects agents: `builder:agent:*` | `MishkaCmsBuilder.AgentConnect`, `MishkaCmsBuilder.OpenToAgents` |
| events of a write | `cms_builder:<resource>:after_<action>` for a snippet and a review note, after the commit | `MishkaCmsCore.Runtime.Resources.Notifiers.PluginHook` |
| what the package hears itself | the hooks on the core's events | `lib/mishka_cms_builder/plugins/`, listed in `MishkaCmsBuilder.Application.plugins/0` |

## What is a plugin, and how an event is named

Hard rules 5 and 26 in full.

- **Plugin-based everywhere**: a block, a component of the palette, a rail or Studio tab, a section of the inspector, a toolbar button, a
  command, a view, an audit check or fix, a condition, a page starter, a source of mentions, a canvas, an editor kind and an assistant
  are plugins, and every place another package may want to extend fires an event. Mishka CMS Builder stays small: what a page may hold is
  the core's, what a kind holds is its extension's.
- **Event names follow one rule**: `builder:<thing>:<what>`. A plural or a place (`builder:rails`) collects,
  `before_<verb>` runs before and its answer is read, `after_<verb>` tells and nothing is read back. A `before_` point that
  fails refuses the action: a failing plugin is never the same as no plugin.

## The four ways to fire one

| You want | Call | When plugins fail |
|---|---|---|
| to collect | `Events.collect/2`, or `collect_appended/2` when the seed must stay first | the editor's own list stands |
| the value changed | the function of the event, such as `Events.serialize/2`, or `Events.transform/2` | the value stays as it was |
| to ask | `Events.before_<what>` | refused, and the editor says so |
| to tell | `Events.after_<what>` | the work goes on |

- The editor's own entries go through the same call as the seed, so a plugin's stands beside ours and is drawn the same way.
- A key of the editor's own stays the editor's: a plugin does not replace it.
- What comes back is another package's input: a `Descriptor` checks it, and one of another shape is dropped.
- A list that is asked while a page is drawn is asked once for each change, never for each node.
- A contributed place shows only to who may see it: ask its `permission` where it is drawn and again where its event is handled.

## A new event or place is done when

1. it is in `MishkaCmsCore.Builder.Events` with its row and its function: a pull request to the core, released first;
2. the editor calls it, and `test/mishka_cms_builder/seam_catalog_test.exs` names it;
3. a test plugin in `test/support/plugins/` hears it, and one that may refuse has a test of the refusal and of a plugin that raises;
4. an event of this package's own (`builder:agent:*`) has its payload in the moduledoc and its row in `usage-rules/events.md`.

A name that went out is not changed and a key of its payload is not taken away: plugins we do not know listen to it.

## Traps already met

- A registry nobody collects behaves like a working one until a plugin registers on it and nothing happens. The seam catalogue test
  finds it.
- A list drawn from a registry and written again by hand in another place misses the plugin's entries there.
- A hook left out of `Application.plugins/0` never registers.
- A plugin's exception holds its payload. Log what kind of failure and where, never its text.
- A test that registers a plugin is `async: false`: the compiled event is global to the node. A killed run leaves its plugin in Mnesia,
  so `test_helper.exs` sweeps `MishkaCmsBuilder.Test.Plugins.*`.
