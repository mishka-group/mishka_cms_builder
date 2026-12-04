# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindAuditTest.FixPlugin do
  @moduledoc false
  use MishkaInstaller.Event.Hook, event: "builder:audit:fixes"

  alias MishkaCmsCore.Builder.Descriptor

  @impl MishkaInstaller.Event.Hook
  def call(%{fixes: fixes} = payload) do
    built =
      for {key, config} <- [{"on-answers", %{rules: ["answers"]}}, {"on-any", %{}}] do
        {:ok, fix} =
          Descriptor.builder(%{
            key: key,
            kind: :audit_fix,
            label: key,
            run: {__MODULE__, :call},
            config: config,
            editors: ["test.live"]
          })

        fix
      end

    {:reply, %{payload | fixes: fixes ++ built}}
  end
end

defmodule MishkaCmsBuilderWeb.Live.KindAuditTest do
  @moduledoc """
  The Audit panel both editors share (`MishkaCmsBuilderWeb.Live.KindAudit`) reads a kind's
  findings and the page editor's as one row, collects a kind's findings with what plugins add,
  and finds the fixes a plugin adds to a rule.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Test.LiveKind
  alias MishkaCmsBuilderWeb.Live.KindAudit
  alias MishkaCmsBuilderWeb.Live.KindAuditTest.FixPlugin

  defp register!(plugin, event) do
    {:ok, _} =
      Event.write(%{name: plugin, event: event, extension: :mishka_installer, status: :started})

    :ok = EventHandler.do_compile(event, :start, false)
    on_exit(fn -> Event.unregister(:name, plugin, false) end)
  end

  describe "normalize/1" do
    test "a kind's finding keeps its level, part and fixes" do
      row =
        KindAudit.normalize(%{
          rule: "answers",
          level: :error,
          group: "People",
          message: "Nobody answers its cards",
          suggestion: "Name a person.",
          container: "decide",
          fixes: [%{fix: "me", label: "Make me the answerer"}]
        })

      assert %{level: :error, target: {:container, "decide"}, group: "People"} = row
      assert row.suggestion == "Name a person."
      assert [%{fix: "me"}] = row.fixes
    end

    test "a page finding reads as the same row" do
      page = %{
        node_id: "n1",
        group: :accessibility,
        severity: :blocker,
        rule: :img_alt,
        message: "An image has no alt text",
        detail: "Screen readers say nothing."
      }

      assert %{level: :error, target: {:node, "n1"}, rule: "img_alt", fixes: []} =
               KindAudit.normalize(page)

      assert %{level: :ok, target: nil} =
               KindAudit.normalize(%{page | severity: :ok, node_id: nil})
    end

    test "a finding with only a message and a level is a row" do
      assert %{level: :warning, rule: nil, group: nil, target: nil} =
               KindAudit.normalize(%{message: "Add a node.", level: :warning})
    end
  end

  test "findings/2 keeps the document's problems in their order" do
    problems = [%{message: "One", level: :error}, %{message: "Two", level: :warning}]

    assert ["One", "Two"] = LiveKind |> KindAudit.findings(problems) |> Enum.map(& &1.message)
  end

  test "with no plugin there are no insights and no plugin fixes" do
    assert KindAudit.insights("test.live", nil) == []
    assert KindAudit.fixes("test.live", nil, "answers") == []
  end

  test "a plugin's fix shows on the rules it names, and one naming none on every rule" do
    register!(FixPlugin, "builder:audit:fixes")

    assert ["on-answers", "on-any"] ==
             "test.live" |> KindAudit.fixes(nil, "answers") |> Enum.map(& &1.key) |> Enum.sort()

    assert ["on-any"] == "test.live" |> KindAudit.fixes(nil, "loop_cap") |> Enum.map(& &1.key)
    assert KindAudit.fixes("page", nil, "answers") == []
  end

  test "panel/1 draws a row per finding and says when there is nothing to fix" do
    html =
      render_component(&KindAudit.panel/1,
        findings: [%{message: "Nobody answers", level: :error, node: "a"}]
      )

    assert html =~ "Nobody answers"
    assert render_component(&KindAudit.panel/1, findings: []) =~ "Nothing to fix."
  end
end
