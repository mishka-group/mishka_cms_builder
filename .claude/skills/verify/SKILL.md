---
name: verify
description: See a change to Mishka CMS Builder working as a visitor, a site admin or a master would, in a running CMS. Use it after a change to a page, a component, an action, a permission or a plugin and before saying it works, or when someone asks to run, try, check or show it.
---

# See it work

A green suite says the code does what its tests ask. This says a person can use it. Test data only.

## 1. A CMS with Mishka CMS Builder in it

Mishka CMS Builder has no app of its own: it runs inside [Mishka CMS](https://github.com/mishka-group/mishka_cms). When a
CMS that loads this checkout is running already, and is yours to use, go to step 2. Otherwise:

1. Link this repo, and each Mishka repo you change, into `mishka_cms/__extensions/`.
2. The host already lists `MishkaCmsBuilderWeb` and `MishkaCmsBuilder`; a changed `mix.lock` there is not committed.
3. In `mishka_cms`, with a database name and a port nobody else uses:

```bash
export DB_NAME=<a name of your own> PORT=<a free port>
mix deps.get && mix assets.setup
mix dev_reset                        # drops and remakes $DB_NAME, never on a database somebody uses
mix copy_js_assets
mix run priv/repo/dev_seeds.exs
mix phx.server
```

4. Open `/admin/dashboard/runtime/pages` and press the editor button of a page. After a change under `assets/js/`, restart the server
   and see that the served `app.js` has it.

## 2. Sign in

| Who | Where |
|---|---|
| owner of a site | `http://localhost:<port>/auth` |
| somebody with no permission | the site's `/auth` |
| a master | `http://localhost:<port>/auth?master_user=true` |

Their accounts and password are those of the dev seed, `mishka_cms_core/lib/mishka_cms_core/dev/generator.ex`. Write the
password nowhere.

## 3. Use what you changed

- A page: open it from `/admin/dashboard/runtime/pages`, drag a block and a component in, edit a text in place, undo, redo, save a draft,
  publish, and look at the page on the site.
- A layout, a component and an error page: the same from their lists; a component has examples and a wizard.
- Studio: change a design token and see the canvas; save a snippet and insert it.
- Review: leave a note with an `@name`, and see the notification as that person. History: restore an older step.
- An editor kind on a graph canvas: a workflow of `mishka_automation`, when it is in the host.
- Two people: open one page in two browsers, and see the faces and what a save does to the other.
- Do it wrong: an empty form, a bad value, the same link twice, a link changed by hand.
- Do it as a master on All sites and as a site admin, on a phone's width, on a second site.

## 4. One thing that must be refused

| Try | The answer |
|---|---|
| open `/admin/dashboard/runtime/builder/page` as somebody with no permission | the page does not open |
| open `/admin/dashboard/runtime/builder/page/<id>` of another site as a site admin | refused, and nothing of the page shown |
| open the canvas address of a session of another site as a site admin | the canvas says no |
| let an agent work on a document whose switch is off | refused |

## 5. Show it

What you did and saw (a picture with its address), what was refused and with what sentence, the errors of the browser
console and server log or that there were none, and what you did not try. A wrong page is a finding even if your change
did not cause it: name it, fix it only when it is part of the task.
