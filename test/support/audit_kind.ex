# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.AuditKind.Document do
  @moduledoc """
  Test document for the Audit: the graph demo's, loaded with two groups that have no step
  ("Empty one", "Empty two") and two steps both named "Twin". Its findings carry every key the
  Audit reads:

    * `empty_group` (error, "Groups"), one per empty group, fixed by `remove`;
    * `twin` (warning, "Steps"), one per Twin step, about its `label` field, fixed by `rename`
      (each becomes "Named");
    * `trigger` (ok, "Before you publish"), passed;
    * `loose` (note, no group), about nothing.

  `fix/5` answers the ops of those two fixes and refuses any other.
  """
  @behaviour MishkaCmsCore.Builder.Kind.Document

  alias MishkaCmsBuilder.Dev.GraphDemo

  @impl true
  def load(ctx) do
    {:ok, %{document: document} = loaded} = GraphDemo.Document.load(ctx)

    grown = %{
      document
      | containers:
          document.containers ++
            [
              %{id: "empty1", label: "Empty one", x: 900, y: 40},
              %{id: "empty2", label: "Empty two", x: 900, y: 240}
            ],
        nodes:
          document.nodes ++
            [
              %{id: "twin1", container: "work", type: "log", label: "Twin", line: "Log"},
              %{id: "twin2", container: "check", type: "log", label: "Twin", line: "Log"}
            ]
    }

    {:ok, %{loaded | document: grown}}
  end

  @impl true
  def save(_document, _ctx), do: {:ok, %{saved_at: DateTime.utc_now(), problems: []}}

  @impl true
  defdelegate check(op, document, ctx), to: GraphDemo.Document

  @impl true
  def problems(%{nodes: nodes, containers: containers}, _ctx) do
    held = MapSet.new(nodes, & &1.container)

    empty =
      for %{id: id} <- containers, not MapSet.member?(held, id) do
        %{
          rule: "empty_group",
          level: :error,
          group: "Groups",
          message: "This group has no step.",
          detail: "A run that reaches it stops there.",
          suggestion: "Add a step to it, or remove it.",
          container: id,
          fixes: [%{fix: "remove", label: "Remove the group"}]
        }
      end

    twins =
      for %{id: id, label: "Twin"} <- nodes do
        %{
          rule: "twin",
          level: :warning,
          group: "Steps",
          message: "Two steps share a name.",
          node: id,
          field: "label",
          fixes: [%{fix: "rename", label: "Rename it"}]
        }
      end

    passed = [
      %{rule: "trigger", level: :ok, group: "Before you publish", message: "It has a trigger."}
    ]

    empty ++ twins ++ passed ++ [%{rule: "loose", level: :note, message: "A loose note."}]
  end

  @impl true
  def new_node(entry, document, ctx), do: GraphDemo.Document.new_node(entry, document, ctx)

  @impl true
  def fix("empty_group", "remove", targets, _document, _ctx) do
    ops = for {:container, id} <- targets, do: %{"kind" => "remove_container", "id" => id}
    {:ops, ops, "Fixed: removed #{length(ops)} empty groups"}
  end

  def fix("twin", "rename", targets, _document, _ctx) do
    ops = for {:node, id} <- targets, do: %{"kind" => "rename", "id" => id, "label" => "Named"}
    {:ops, ops, "Fixed: renamed the twins"}
  end

  def fix(_rule, _fix, _targets, _document, _ctx), do: {:error, "Not that one."}
end

defmodule MishkaCmsBuilder.Test.AuditKind do
  @moduledoc "Test editor kind for the Audit: `MishkaCmsBuilder.Test.AuditKind.Document`."
  use MishkaCmsCore.Builder.Kind

  editor do
    key "test.audit"
    label "Audit graph"
    canvas(:graph)
    persists(false)
    permissions(["admin:dashboard:runtime:page"])
    document(MishkaCmsBuilder.Test.AuditKind.Document)
  end
end

defmodule MishkaCmsBuilder.Test.AuditKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.AuditKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [MishkaCmsBuilder.Test.AuditKind]}}

  def call(payload), do: {:reply, payload}
end
