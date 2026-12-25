# Events

## The editor's registries, gates and notices

Their names (`builder:*` and `page:form:submitted`) and payloads are the moduledoc of `MishkaCmsCore.Builder.Events`, in the core
(`usage-rules/events.md` of `mishka_cms_core` has the same table). This package is what fires them.

## Asked of the package that connects agents

Every payload has `section`, `resource_id`, `site_id` and `actor`; answer it with the empty key filled. An answer of another shape is
dropped. The moduledoc of `MishkaCmsBuilder.AgentConnect` has each shape in full.

| Event | Added to the payload | Answer |
|---|---|---|
| `builder:agent:connect` | `entries`, `guide: nil` | what the "Connect an agent" window shows |
| `builder:agent:key` | `agent`, `result: nil` | a key made for the person, or a refusal in a sentence |
| `builder:agent:cards` | `message`, `cards: []`, `reasons: []` | the decisions that wait for this person |
| `builder:agent:answer` | `card_id`, `answer`, `reason_kind`, `note`, `context`, `result: nil` | whether the answer was taken |
| `builder:agent:status` | `since`, `key_id`, `message`, `status: nil` | whether the person's agent has shown up |
| `builder:agent:about` | `agent`, `about: nil` | more of one agent at work here |

Asked of the package that brings an editor kind (`MishkaCmsBuilder.OpenToAgents`):

| Event | Payload | Answer |
|---|---|---|
| `builder:agent:documents` | `%{kind, actor, site_id, ids, search, noun: nil, documents: []}` | the word for one record, and the records the person may open |

## Writes of a resource

Told after the commit by the core's `PluginHook` notifier, with the record:

| Event | When |
|---|---|
| `cms_builder:page_comment:after_<action>`, `cms_builder:snippet:after_<action>` | each create, update and destroy of a review note or a snippet, such as `cms_builder:snippet:after_create` |
| `cms_builder:page_comment:after_save`, `cms_builder:snippet:after_save` | every create and update, whatever the action |
