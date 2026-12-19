# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Plugins.AgentActions do
  @moduledoc """
  The editor's actions an agent may call, on the core's `"agent:actions"` event
  (`MishkaCmsCore.Agent.Actions`): every action of the `MishkaCmsBuilder` domain, less the ones
  below, each skipped with its reason. Every name starts `builder:`, as the hand-written operations
  of `MishkaCmsBuilder.Plugins.AgentOperations` do, and every map is in the `content` group.

  An agent reaches here the editor's snippets (the templates it offers to place), review notes,
  change history, the switch that lets agents work on a document, the design tokens, a page's or
  a layout's SEO and the Studio's package registry (`builder:registry_package:install`, which
  installs a kit component with what it depends on, as the Install button does). A site user runs an action on its own site; a master runs its `master_` twin on
  any site. The resources' own policies decide the rest, as they do in the editor.

  ## Left out

    * `MishkaCmsBuilder.AgentDocument`, whole: its four tools are the hand-written operations
      `builder:document:read`, `:apply`, `:undo` and `builder:template:create`, each with the
      receipt that checks it. An agent changes a page through their ops, never by writing rows.
    * `MishkaCmsBuilder.AgentKindDocument`, whole, for the same reason: its tools are the
      hand-written `builder:kind:read`, `:apply`, `:undo` and `:check`.
    * the snapshots of the history and the history rows' own writes (`create`, `adopt_draft`,
      `release_draft`, `destroy`): the editor session writes them as it records and releases a
      change. An agent's change is recorded the same way, by the session its apply runs in.
    * the system's reads across every site (`read_any`, `get_any`).
    * `MishkaCmsBuilder.KindDraftName`, a form of a kind editor's top bar that keeps nothing.
    * `MishkaCmsBuilder.AuditFinding`, `MishkaCmsBuilder.LibraryEntry` and
      `MishkaCmsBuilder.PaletteCard`: each folds what the editor page hands it in memory and reads
      nothing on its own. An agent reads the audit's findings from a dry run of
      `builder:document:apply`.

  ## Rules

    * `:person` — turning agents on for a document (`builder:agent_access:turn_on`), so an agent
      never turns itself on; and deleting a snippet or a note for good, a note with its replies.
    * `:ask` — writing a page's or a layout's SEO, which visitors and search engines see. A page's
      SEO is also written only while a person has turned agents on for that page
      (`MishkaCmsBuilder.SeoSettings.agents_on/2`); a layout's, which every page drawn in it
      shows, keeps the `:ask` rule alone.
    * none — everything else. Turning agents off is left free: stopping agents is the safe way, and
      only a person turns them on again.
  """

  alias MishkaCmsBuilder.{
    AgentAccess,
    AgentDocument,
    AgentKindDocument,
    AuditFinding,
    HistoryEvent,
    HistorySnapshot,
    KindDraftName,
    LibraryEntry,
    PageComment,
    PaletteCard,
    SeoSettings,
    Snippet
  }

  @in_memory "folds what the editor page hands it in memory and reads nothing on its own; an agent reads the audit's findings from a dry run of builder:document:apply"
  @across_sites "the system's read across every site, for caches, retention and the activity feed"

  @skip [
    {AgentDocument, :all,
     "reached through the hand-written operations builder:document:* and builder:template:create (MishkaCmsBuilder.Plugins.AgentOperations), each with its receipt"},
    {AgentKindDocument, :all,
     "reached through the hand-written operations builder:kind:* (MishkaCmsBuilder.Plugins.AgentOperations)"},
    {HistorySnapshot, :all,
     "written by the editor session's flush and read by its revert, never by a person"},
    {HistoryEvent, [:create, :adopt_draft, :release_draft, :destroy],
     "written by the editor session as it records, moves and clears a change; an agent's change is recorded by the session its apply runs in"},
    {HistoryEvent, [:read_any], @across_sites},
    {Snippet, [:read_any, :get_any], @across_sites},
    {PageComment, [:read_any, :get_any], @across_sites},
    {KindDraftName, :all, "a form of a kind editor's top bar; nothing is kept"},
    {AuditFinding, :all, @in_memory},
    {LibraryEntry, :all, @in_memory},
    {PaletteCard, :all, @in_memory}
  ]

  @rules [
    {AgentAccess, :turn_on, :person},
    {Snippet, :destroy, :person},
    {PageComment, :destroy, :person},
    {SeoSettings, :update, :ask}
  ]

  use MishkaCmsCore.Agent.Actions,
    domains: [MishkaCmsBuilder],
    prefix: "builder",
    group: "content",
    skip: @skip,
    rules: @rules
end
