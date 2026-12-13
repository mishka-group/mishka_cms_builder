# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Plugins.AgentActionsTest do
  @moduledoc """
  The editor's `"agent:actions"` plugin, `MishkaCmsBuilder.Plugins.AgentActions`: every action of
  the `MishkaCmsBuilder` domain is declared or skipped with a reason, each with a description of
  its own, under the `builder:` names of the editor's operations, and what only a person may do
  waits for one.
  """
  use MishkaCmsCore.Test.AgentActionsCase,
    plugin: MishkaCmsBuilder.Plugins.AgentActions,
    summaries: :required

  alias MishkaCmsBuilder.Plugins.{AgentActions, AgentOperations}
  alias MishkaCmsCore.Agent.Actions

  defp served, do: Map.new(Actions.actions(AgentActions), &{&1.name, &1})

  test "the builder supervises it beside its operations" do
    plugins = MishkaCmsBuilder.Application.plugins()

    assert AgentActions in plugins
    assert AgentOperations in plugins
  end

  test "every name is the editor's, in the content group" do
    for {name, map} <- served() do
      assert "builder:" <> _rest = name
      assert map.group == "content"
      assert map.app == :mishka_cms_builder
    end
  end

  test "snippets, notes, history, the switch, tokens and SEO reach an agent" do
    for name <- ~w(builder:snippet:create builder:snippet:read builder:snippet:for_editor
                   builder:page_comment:create builder:page_comment:resolve
                   builder:history_event:for_anchor builder:history_event:annotate
                   builder:agent_access:turn_on builder:agent_access:turn_off
                   builder:agent_access:read builder:design_token:read
                   builder:seo_settings:read builder:seo_settings:update),
        do: assert(Map.has_key?(served(), name), name)

    assert %{action: :create, master_action: :master_create, open_to: :staff} =
             served()["builder:snippet:create"]

    assert %{action: :turn_on, master_action: :master_turn_on} =
             served()["builder:agent_access:turn_on"]
  end

  test "the editor's own tools, its session's writes and the system's reads are left out" do
    names = Map.keys(served())

    for prefix <- ~w(builder:agent_document: builder:history_snapshot: builder:kind_draft_name:
                     builder:audit_finding: builder:library_entry: builder:palette_card:),
        do: refute(Enum.any?(names, &String.starts_with?(&1, prefix)), prefix)

    for action <- ~w(create adopt_draft release_draft destroy read_any),
        do: refute(Map.has_key?(served(), "builder:history_event:" <> action), action)

    refute Enum.any?(names, &String.ends_with?(&1, [":read_any", ":get_any"]))
  end

  test "turning agents on and deleting for good wait for a person, SEO asks first" do
    rules = Map.new(served(), fn {name, map} -> {name, map.rule} end)

    assert rules["builder:agent_access:turn_on"] == :person
    assert rules["builder:snippet:destroy"] == :person
    assert rules["builder:page_comment:destroy"] == :person
    assert rules["builder:seo_settings:update"] == :ask
    assert rules["builder:agent_access:turn_off"] == nil
    assert rules["builder:snippet:create"] == nil
    assert rules["builder:snippet:read"] == nil
  end
end
