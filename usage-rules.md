# Mishka CMS Builder usage rules

For who builds on Mishka CMS Builder: a host, a plugin or an extension.

It is the visual editor of Mishka CMS. It keeps snippets, review notes, the history of edits and the switch that lets agents work on a
document. The pages and their drafts are the core's.

## Rules

- Add to the editor by the events of `MishkaCmsCore.Builder.Events` and the shapes of `MishkaCmsCore.Builder.Descriptor`. Both are in the
  core, so your extension needs no dependency on this package.
- A document of your own opens in this editor through the DSL `MishkaCmsCore.Builder.Kind`. Do not build a second editor.
- Give the whole payload back, with your entry added. An entry of another shape is dropped.
- A handler of your tab is handed the session and the person. Check what they may do again there: a button that is not drawn is no gate.
- Change an open document through its session (`MishkaCmsBuilder.DocumentSession.apply_op/3` for a kind), never by writing the row under
  it: the session is what has undo, history and the other people on the page.
- An agent works on a document only while a person has it switched on (`MishkaCmsBuilder.AgentAccess`).
- Reach a snippet, a note or a history row through its actions, with an `actor` and a `tenant`.
- A link to the editor is asked of the core (`MishkaCmsCore.Runtime.Authoring.Section`), which answers nothing where no editor is installed.

## More

- [usage-rules/events.md](usage-rules/events.md): the events and what a plugin is handed.
- [usage-rules/settings.md](usage-rules/settings.md): the settings.
- [usage-rules/api.md](usage-rules/api.md): what the host adds, the shared modules, routes.
