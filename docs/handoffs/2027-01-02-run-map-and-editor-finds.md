# Handoff: pieces for a map of a run, and finds in the page editor

[#133](https://github.com/mishka-group/mishka_cms_builder/issues/133) and the additive canvas pieces of
[mishka_automation#443](https://github.com/mishka-group/mishka_automation/issues/443).

## Done

- `GraphCanvas.canvas/1` takes `ends`, `pan_event` and `csp_nonce`; the overlay's `walked` takes `:now`. `PbGraph` pushes
  `pan_event` on a drag of the stage or the minimap, not on the wheel or the zoom buttons.
- `MediaForm` carries `#media-upload-card`, which core's Edit action focuses, so the sheet scrolls to the form.
- A library picture fills an empty `alt` with the file's `description`, in the same history entry.
- The SEO tab shows a chosen share image in place of the drawn card.
- The lost draft bar says "You deleted" to the one who did (`deleted_by` in the draft's metadata).
- `PbScale` writes how large the single frame is really drawn.
- The editor hears `component:*` and reads its palette again, one read at a time.
- The Audit warns of a switched off layout (`layout-off`), memoised through `ComponentNotes.kept/2`.
- Publish of a draft reads the live document again and, when it changed after the draft was made, asks once
  (`Ask`): "Publish mine" or "See the live page". Who is the newest version's user, read through `User.related` as the
  person looking: their name, never an address; unreadable or unnamed, no name.
- `Panels.undrawable/2` names components the site cannot load: an Audit warning (`component-undrawable`) and one
  log warning at publish.

## Not done

- The right rail's open tab is kept by the LiveView alone, so a reload or remount opens on Layers.
- The collaborators' chips and review notes still name by address to who may read it (`Presence.name/2`).
- An error page's publish is not asked about: its fingerprint covers every status, and a publish writes one.

## Checks

The results are in the pull request. The whole suite runs on GitHub. Not opened in a browser.

## Files for agents

- `CHANGELOG.md`, `usage-rules/api.md`, `docs/INDEX.md`: updated.
- Skill, shapes, guide, `GLOSSARY.md`, ADR, `FRICTION.md`, `TODO.md`: not needed, since no setting or resource is new.
