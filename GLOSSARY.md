# Glossary

One word for one thing. The words of a tenant are the host's.

| Word | Meaning |
|---|---|
| Site | a tenant of the CMS; its rows carry `site_id` |
| Master user | a user with no `site_id`: reaches every site, limited by permissions |
| Site user | a user of one site: reads and writes only that site |
| Global record | a row with no `site_id`, seen by every site and written only by a master |
| Section | what is edited: `page`, `layout`, `component` or `error-page` |
| Editor kind | a document of another extension that opens in this editor, such as a workflow (`MishkaCmsCore.Builder.Kind`) |
| Canvas | where the document is drawn and changed: the page in an iframe, or a graph |
| Element | one node of a page's tree, plain HTML |
| Component | a node drawn by a component of the site or its kit |
| Block | a whole section dropped in one click |
| Snippet | markup an author saved to use again |
| Session | one open editing of one document, with its undo steps |
| Studio | the sheet with design tokens, presets, kits and snippets |
| Rail | the panel at a side of the canvas; its tabs may come from plugins |
