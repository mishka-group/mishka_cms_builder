# Write a plugin

For who adds something to Mishka CMS Builder from another package. A plugin is
one or more modules in a package of its own. Each joins an extension at one name, and the other side is not changed: with the
package removed, nothing of it is left. How Mishka CMS Builder fires its own events: [events-and-plugins.md](events-and-plugins.md).

What an extension may add to the editor. Each contract is in the core, with an example in its moduledoc, so the extension needs no
dependency on this package:

| You add | On | Contract |
|---|---|---|
| a rail, Studio tab, inspector section, toolbar button, command, view, audit check or fix | the registry of that name, such as `builder:rails` | `MishkaCmsCore.Builder.Descriptor` |
| a block, an element, a page starter, a condition | `builder:blocks`, `builder:elements`, `builder:page_starters`, `builder:conditions` | the row of `MishkaCmsCore.Builder.Events` |
| an assistant | `builder:rails`, a descriptor of the kind `:ai_backend` | `MishkaCmsBuilder.Assistant` |
| a document of your own that opens in the editor | `builder:kinds` | the DSL `MishkaCmsCore.Builder.Kind` |
| a drawing surface for it | `builder:canvases` | `MishkaCmsBuilderWeb.Canvas` |
| the window that connects an agent | `builder:agent:connect` and its companions | `MishkaCmsBuilder.AgentConnect` |

What this package adds to the CMS itself (the address of the editor, the Activity source, settings, agent operations) is the table "How it
plugs into the core" of the README.

## The rules of a plugin

1. Pick the event, the place or the kind it joins: `usage-rules/events.md` says where every name is.
2. Write the module. The contract checks it as it compiles.
3. Prove it with a test that registers it with `MishkaCmsCore.Test.Installer.register!/2`; the kinds of `test/support/` here show how.
4. Let the application of the package supervise the module, as every mishka_installer plugin. That is the whole registration.

A descriptor names a `key`, a `label`, who may see it and what draws it. A kind of plugin with settings of its own asks the same
things everywhere (`mishka_commerce/lib/mishka_commerce/plugin/`):

| Option | What it is |
|---|---|
| `key:` | Its own name: the package, a dot and a word (`my_package.points`). It never changes: a site's switch is kept by it |
| `label:` | The name a page shows |
| `summary:` | One sentence on what it does |
| `plugin:` | The key of the plugin it is a part of, when several modules have one switch |
| `on_by_default:` | Whether a site that never touched the switch has it on |
| `priority:` | Where it comes among the plugins of its name, low first |
| `settings:` | The guarded_struct a site fills in on the plugin's page |
| `always_on:` | No site may turn it off: another part stands on it |
| `maker:` | Who made it |
| `mark:` | What it is drawn with: `image`, a path the site serves, before `icon` with its `colour` and `ink` |

The label and the summary are written as plain English texts and translated when drawn.

**Several modules, one plugin.** One module has the plugin's own `key`, with its `label`, `mark`, `maker` and `settings`. Every
other module has a key of its own and names the first with `plugin:`. They are one entry with one switch: off takes all of them away,
in that site alone.

## What a plugin is held to

- **It never acts for another site.** Every call, job and query carries the `site_id` it was given.
- **It never writes in a question.** That is asked before the change and may be refused by the next plugin. One that is late, raises
  or answers something else **refuses**.
- **It never counts on a notice to arrive.** It runs once, after commit, and is lost when the server stops. Queue a job in it
  when missing one matters, and make the job safe to run twice.
- **It never writes a person down.** No email, name, address or payload in a log, an error, telemetry or a job's arguments:
  carry ids and read the record again.
- **It never keeps a secret in the open**: it goes into `settings:`, is sealed, and no page shows it again.
- **It never calls a function without a `@doc`, or a resource with `authorize?: false`**, and listens to no Ash signal or internal
  hook of another extension: they change with no word.
- One that raises or is slow never takes a page down with it. It is left out, or refuses where it was asked first, and is counted
  with the name of the error.

## What another package reads

`usage-rules.md` says in its first lines what the package keeps; `usage-rules/` has its own events and settings and names the core's
catalogue for the rest.

## A plugin for another extension

This package has no such call and names no other extension. The rule for the day it does, and for the extension that calls this one:
the dependency is optional, and the package compiles and runs without it. One module holds every call to it, says
`@compile {:no_warn_undefined, TheirModule}` and asks `Code.ensure_loaded?/1` first:

```elixir
defmodule MyExtension.Tagging do
  @compile {:no_warn_undefined, MishkaAutomation.API}

  def available?(site_id),
    do: Code.ensure_loaded?(MishkaAutomation.API) and MishkaAutomation.API.available?(site_id)
end
```

Where it is absent or off for a site, `available?/1` is false and nothing of it shows: no button, no tab, no dead link. A module
that `use`s one of its contracts is compiled only when the package is there.

### What an agent and a workflow can do with an extension

Every action of a domain becomes a tool of an agent and a step of a workflow, with the policies of the resource, by one module:

```elixir
defmodule MyExtension.Hooks.AgentActions do
  use MishkaCmsCore.Agent.Actions,
    domains: [MyExtension],
    prefix: "my_extension",
    group: "content"
end
```

The action `:restore` of `MyExtension.Record` is then the tool `my_extension:record:restore`. This package's own are
`MishkaCmsBuilder.Plugins.AgentActions` and `AgentOperations` beside it. `skip:` keeps an action out, with its reason: a
`system_` action, one that writes a secret. `rules: [{Resource, :action, :person}]` keeps one for a person. A read runs at once; a change asks a person first until
the site sets it to run without asking.

A step type, a template, a check or a block of mishka_automation is a module of its contract and a hook that adds it to its
event:

```elixir
defmodule Steps do
  use MishkaInstaller.Event.Hook, event: "automation:step_types", initial: %{priority: 50}

  @impl true
  def call(%{modules: modules} = data),
    do: {:reply, %{data | modules: modules ++ [MyPackage.Send]}}
end
```

Say the `effect` of a step truthfully: a person is asked, or the step held, by it. A text goes to a model only through a job the
extension names, comes back as a draft, and a person accepts it. The whole small example is
`mishka_automation/test/support/outside_shop/`, explained in `mishka_automation/docs/plugin-in-one-page.md`.
