# Settings

Written by the editor itself, by whoever may open one of its sections, except where the table says otherwise. Read one with
`MishkaCmsCore.Settings.get/3`.

| Key | Type | Default | What it holds |
|---|---|---|---|
| `cms_builder.studio.registry_source`, `cms_builder.studio.sync_tokens`, `cms_builder.studio.lock_tokens`, `cms_builder.studio.license_token`, `cms_builder.studio.dark_pair`, `cms_builder.studio.applied_preset` | the prefix `cms_builder.` | none | the switches of Studio |
| `cms_builder.preset.<component>` | the same prefix | none | the presets of one component on one site |
| `editor.assistant` | select | empty: the only one installed | which assistant the editor uses, on the CMS's Settings page |
| `notify.cms_builder.page_comment.mentioned` | boolean | true | whether a site tells the people named in a review note |
| `notify.pref.cms_builder.page_comment.mentioned` | boolean | true | the same, for one person |
