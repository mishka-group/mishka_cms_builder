# TODO

- [ ] A component is read by an agent but not changed: it keeps no draft, so every save is what visitors see. An agent changes one once the core keeps component drafts (`MishkaCmsCore.Runtime.Authoring.Drafts`). [#81](https://github.com/mishka-group/mishka_cms_builder/issues/81)
- [ ] `heex_fields/0`, the data keys of a kind's document that hold HEEx, is read by the builder alone (`MishkaCmsBuilder.AgentKindDocument`). Move it into the core's `MishkaCmsCore.Builder.Kind.Document` callbacks, so a kind's author finds it in the contract. [#81](https://github.com/mishka-group/mishka_cms_builder/issues/81)
