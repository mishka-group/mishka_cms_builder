# Shared modules and routes

A module that is not here and has `@moduledoc false`, or a name that starts with `_`, is internal.

## What the host adds

`MishkaCmsBuilderWeb` in `config :mishka_cms_core, extensions:`, `MishkaCmsBuilder` in `config :mishka_cms, ash_domains:`, and the hooks of
`assets/js` in the admin's `app.js`. The README has each step and every config key.

## Functions

| For | Module |
|---|---|
| an open document of a kind | `MishkaCmsBuilder.DocumentSession`: `fetch/1`, `apply_op/3`, `apply_ops/4`, `undo/2`, `subscribe/1` |
| a graph drawn on a page of your own | `MishkaCmsBuilderWeb.Live.GraphCanvas.canvas/1`: `ends` (`:arrow`, `:dots`), `pan_event` (pushed when the person drags the view), `csp_nonce` (lets the dashes of a `:now` line move); its overlay's `walked` is `true`, `false` or `:now` |
| a document type the canvas edits | the behaviour `MishkaCmsBuilder.Document`; the one of a graph is `MishkaCmsBuilder.Document.Graph` |
| a canvas type | the behaviour `MishkaCmsBuilderWeb.Canvas` |
| an assistant in the editor | `MishkaCmsBuilder.Assistant`: how it is named, what it is handed, and the one way it changes a document |
| what Studio shows | the behaviour `MishkaCmsBuilder.Marketplace`, picked with `config :mishka_cms_builder, marketplace:` |
| a policy by the section of a row | the check `MishkaCmsBuilder.BuilderAccess` |
| snippets, notes, history, the agent switch | the domain `MishkaCmsBuilder` |

## Routes

`/admin/dashboard/runtime/builder/<page, layout, error-page, component or a kind's key>`, with an id to open a record. The canvas, under
`/admin/dashboard/runtime/builder-canvas/`, is for the editor alone.
