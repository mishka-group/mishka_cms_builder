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

defmodule MishkaCmsBuilderWeb.Live.KindAuditTest.InsightPlugin do
  @moduledoc false
  use Phoenix.Component
  use MishkaInstaller.Event.Hook, event: "builder:audit:insights"

  alias MishkaCmsCore.Builder.Descriptor

  @impl MishkaInstaller.Event.Hook
  def call(%{panels: panels} = payload) do
    {:ok, card} =
      Descriptor.builder(%{
        key: "test-insight",
        kind: :audit_insight,
        label: "Test insight",
        render: {__MODULE__, :card},
        editors: ["test.audit"]
      })

    {:reply, %{payload | panels: panels ++ [card]}}
  end

  def card(assigns) do
    ~H"""
    <div id="pb-test-insight">the insight read {length(@findings)} findings</div>
    """
  end
end

defmodule MishkaCmsBuilderWeb.Live.KindAuditTest.DocumentCheck do
  @moduledoc "A third extension's check that reads the kind's document: it flags each step labelled \"Twin\"."
  use MishkaInstaller.Event.Hook, event: "builder:audit:checks"

  @impl MishkaInstaller.Event.Hook
  def call(
        %{checks: checks, editor: "test.audit", document: %{nodes: nodes}, ctx: %{id: id}} =
          payload
      ) do
    found =
      for %{id: node, label: "Twin"} <- nodes,
          do: %{
            key: "read-#{node}",
            message: "#{node} is read from #{id}.",
            level: :warning,
            node: node,
            editors: ["test.audit"]
          }

    {:reply, %{payload | checks: checks ++ found}}
  end

  def call(payload), do: {:reply, payload}
end

defmodule MishkaCmsBuilderWeb.Live.KindAuditTest.OtherFix do
  @moduledoc """
  A third extension's fix on the `empty_group` rule another extension's kind owns: it renames the
  group instead of removing it.
  """
  use MishkaInstaller.Event.Hook, event: "builder:audit:fixes"

  alias MishkaCmsCore.Builder.Descriptor

  @impl MishkaInstaller.Event.Hook
  def call(%{fixes: fixes} = payload) do
    {:ok, fix} =
      Descriptor.builder(%{
        key: "keep-it",
        kind: :audit_fix,
        label: "Keep it as a placeholder",
        run: {__MODULE__, :run},
        config: %{rules: ["empty_group"]},
        editors: ["test.audit"]
      })

    {:reply, %{payload | fixes: fixes ++ [fix]}}
  end

  def run(%{targets: targets}) do
    ops =
      for {:container, id} <- targets,
          do: %{"kind" => "rename", "id" => id, "label" => "Placeholder"}

    {:ops, ops, "Fixed: kept the groups as placeholders"}
  end
end

defmodule MishkaCmsBuilderWeb.Live.KindAuditTest.ShadowFix do
  @moduledoc "A plugin's fix under the key of the kind's own `remove`, on every rule."
  use MishkaInstaller.Event.Hook, event: "builder:audit:fixes"

  alias MishkaCmsCore.Builder.Descriptor

  @impl MishkaInstaller.Event.Hook
  def call(%{fixes: fixes} = payload) do
    {:ok, fix} =
      Descriptor.builder(%{
        key: "remove",
        kind: :audit_fix,
        label: "Remove it my way",
        run: {__MODULE__, :run},
        editors: ["test.audit"]
      })

    {:reply, %{payload | fixes: fixes ++ [fix]}}
  end

  def run(_asked), do: {:ops, [], "Shadowed"}
end

defmodule MishkaCmsBuilderWeb.Live.KindAuditTest.Harness do
  @moduledoc "A page that holds only the Audit, handed the panel's own values from its session."
  use Phoenix.LiveView

  @impl true
  def mount(_params, %{"panel" => panel}, socket), do: {:ok, assign(socket, :panel, panel)}

  @impl true
  def render(assigns) do
    ~H"""
    <.live_component module={MishkaCmsBuilderWeb.Live.KindAudit.Live} id="harness" {@panel} />
    """
  end
end

defmodule MishkaCmsBuilderWeb.Live.KindAuditTest do
  @moduledoc """
  The Audit both editors share (`MishkaCmsBuilderWeb.Live.KindAudit`), a MishkaGervaz table over
  `MishkaCmsBuilder.AuditFinding`: it reads a kind's findings and the page editor's as one row,
  folds and filters them in memory, collects a kind's findings with what plugins add, finds the
  fixes a plugin adds to a rule, and is drawn in a kind's own template and adapter when it names
  them.
  """
  use MishkaCmsBuilder.LiveCase

  require Ash.Query

  alias MishkaCmsBuilder.AuditFinding
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Test.AuditKind
  alias MishkaCmsBuilder.Test.LiveKind
  alias MishkaCmsBuilderWeb.Live.KindAudit
  alias MishkaCmsBuilderWeb.Live.KindAuditTest.DocumentCheck
  alias MishkaCmsBuilderWeb.Live.KindAuditTest.FixPlugin
  alias MishkaCmsBuilderWeb.Live.KindAuditTest.Harness
  alias MishkaCmsBuilderWeb.Live.KindAuditTest.InsightPlugin
  alias MishkaCmsBuilderWeb.Live.KindAuditTest.OtherFix
  alias MishkaCmsBuilderWeb.Live.KindAuditTest.ShadowFix
  alias MishkaCmsBuilderWeb.UIAdapters

  defp register!(plugin, event) do
    {:ok, _} =
      Event.write(%{name: plugin, event: event, extension: :mishka_installer, status: :started})

    :ok = EventHandler.do_compile(event, :start, false)
    on_exit(fn -> Event.unregister(:name, plugin, false) end)
  end

  defp panel(conn, panel) do
    {:ok, view, _html} = live_isolated(conn, Harness, session: %{"panel" => panel})
    audit_read(view)
    view
  end

  defp count(view, selector),
    do: view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query(selector) |> Enum.count()

  describe "normalize/1" do
    test "a kind's finding keeps its level, part and fixes" do
      row =
        AuditFinding.normalize(%{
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
               AuditFinding.normalize(page)

      assert %{level: :ok, target: nil} =
               AuditFinding.normalize(%{page | severity: :ok, node_id: nil})
    end

    test "a finding with only a message and a level is a row" do
      assert %{level: :warning, rule: nil, group: nil, target: nil} =
               AuditFinding.normalize(%{message: "Add a node.", level: :warning})
    end
  end

  test "findings/4 keeps the document's problems in their order" do
    problems = [%{message: "One", level: :error}, %{message: "Two", level: :warning}]

    assert ["One", "Two"] =
             LiveKind |> KindAudit.findings(problems, %{}, %{}) |> Enum.map(& &1.message)
  end

  test "a node's icon the builder lacks is drawn from the kind's library entry of that icon" do
    {:ok, graph} =
      MishkaCmsBuilder.Graph.builder(%{
        containers: [%{id: "g1", label: "Group"}],
        nodes: [
          %{id: "own", container: "g1", label: "Own", icon: "webhook"},
          %{id: "known", container: "g1", label: "Known", icon: "clock"},
          %{id: "lost", container: "g1", label: "Lost", icon: "nowhere"}
        ]
      })

    entry = %{key: "steps:hook", icon: "webhook", config: %{svg: "M4 4h16"}}

    findings = for id <- ~w(own known lost), do: %{message: "Fix it.", level: :warning, node: id}
    parts = KindAudit.parts(graph, findings, [{"steps", "Steps", [entry]}])

    assert %{icon: :box, svg: "M4 4h16"} = parts[{:node, "own"}]
    assert %{icon: :clock, svg: nil} = parts[{:node, "known"}]
    assert %{icon: :box, svg: nil} = parts[{:node, "lost"}]

    drawn =
      for row <- AuditFinding.rows(findings, parts),
          do:
            render_component(&UIAdapters.Audit.audit_row/1,
              id: "r#{row.at}",
              level: row.level,
              message: row.message,
              part: row.part
            )

    assert drawn
           |> Enum.join()
           |> LazyHTML.from_fragment()
           |> LazyHTML.query("[data-part-svg]")
           |> Enum.count() ==
             1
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

  describe "the read" do
    test "folds equal findings and filters by level in memory, with no query" do
      fix = %{fix: "remove", label: "Remove the group"}

      findings =
        [%{message: "Fine.", level: :ok, group: "B"}] ++
          for(
            id <- ["a", "b"],
            do: %{rule: "empty", level: :error, message: "Empty.", container: id, fixes: [fix]}
          ) ++ [%{message: "Careful.", level: :warning, group: "A"}]

      parts = Map.new(["a", "b"], &{{:container, &1}, %{label: "Same", icon: :frame}})

      ref =
        :telemetry_test.attach_event_handlers(self(), [[:mishka_cms_builder, :repo, :query]])

      rows =
        AuditFinding
        |> Ash.Query.for_read(:read, %{findings: findings, parts: parts})
        |> Ash.read!(page: false)

      assert [
               %{level: :error, count: 2, targets: [{:container, "a"}, {:container, "b"}]},
               %{level: :warning},
               %{level: :ok}
             ] = rows

      errors =
        AuditFinding
        |> Ash.Query.for_read(:read, %{findings: findings, parts: parts})
        |> Ash.Query.filter(level == :error)
        |> Ash.read!(page: false)

      assert [%{message: "Empty.", part: %{label: "Same"}}] = errors
      assert [] = AuditFinding |> Ash.Query.for_read(:read, %{}) |> Ash.read!(page: false)
      refute_received {[:mishka_cms_builder, :repo, :query], ^ref, _measurements, _meta}
    end

    test "equal messages on parts with different names stay two rows" do
      findings =
        for id <- ["a", "b"],
            do: %{rule: "empty", level: :error, message: "Empty.", container: id}

      parts = %{
        {:container, "a"} => %{label: "One", icon: :frame},
        {:container, "b"} => %{label: "Two", icon: :frame}
      }

      assert [%{count: 1}, %{count: 1}] = AuditFinding.rows(findings, parts)
    end

    test "two messages of one rule on one part are two rows, numbered in their order" do
      findings =
        for message <- ["No limits.", "Calls os.execute."],
            do: %{rule: "script", level: :warning, message: message, node: "lua"}

      assert [
               %{message: "No limits.", occurrence: 1},
               %{message: "Calls os.execute.", occurrence: 2}
             ] = AuditFinding.rows(findings, %{})
    end

    test "the score counts a check with only a note as passed, and is none where no check passed" do
      notes = for id <- ["a", "b"], do: %{rule: "aside", level: :note, message: "Hm.", node: id}
      wrong = %{rule: "empty", level: :error, message: "Empty."}
      fine = %{rule: "fine", level: :ok, message: "Fine."}
      passed = &AuditFinding.summary(AuditFinding.rows(&1, %{}), []).passed

      assert passed.([fine, wrong]) == 1
      assert passed.([fine, wrong | notes]) == 2
      assert passed.([wrong | notes]) == 0
    end
  end

  describe "the panel" do
    test "draws a row per finding and, with none, says there is nothing to fix", %{conn: conn} do
      view = panel(conn, %{findings: [%{message: "Nobody answers", level: :error, node: "a"}]})

      assert has_element?(view, "#pb-kind-checks [data-testid=kind-finding]", "Nobody answers")
      assert has_element?(view, "#pb-kind-checks-summary", "1 blocker")

      clear = panel(conn, %{findings: [], publish_event: "stage_publish"})
      assert has_element?(clear, "#pb-kind-checks-title", "Nothing to fix.")
      assert has_element?(clear, "#pb-kind-checks-summary", "Ready to publish.")
      assert has_element?(clear, ~s(#pb-kind-checks-publish[phx-click="stage_publish"]))
    end

    test "a draft that is already live offers no Publish and says what is live", %{conn: conn} do
      live = %{state: :live, label: "v2 is live"}
      view = panel(conn, %{findings: [], publish_event: "stage_publish", stage: live})

      assert has_text?(view, "#pb-kind-checks-title", "Nothing to fix.")
      assert has_text?(view, "#pb-kind-checks-summary", "v2 is live, nothing new to publish.")
      refute has_element?(view, "#pb-kind-checks-publish")

      changed =
        panel(conn, %{
          findings: [],
          publish_event: "stage_publish",
          stage: %{live | state: :changes}
        })

      assert has_element?(changed, "#pb-kind-checks-publish")
    end

    test "a page that may not publish now offers no Publish and says why", %{conn: conn} do
      view =
        panel(conn, %{
          findings: [],
          publish_event: "stage_publish",
          refusal: "The preview is running. Go back to editing to change it."
        })

      refute has_element?(view, "#pb-kind-checks-publish")
      assert has_element?(view, "#pb-kind-checks-note", "The preview is running.")

      editing = panel(conn, %{findings: [], publish_event: "stage_publish"})
      assert has_element?(editing, "#pb-kind-checks-publish")
    end

    test "warnings alone are named as warnings, and nothing stops a publish", %{conn: conn} do
      view = panel(conn, %{findings: [%{message: "Careful.", level: :warning}]})

      assert has_element?(view, "#pb-kind-checks-title", "1 warning")

      # No check here says that it passed: a number in the ring would read as a score.
      assert has_text?(view, "#pb-kind-checks-score", "!")
      refute has_text?(view, "#pb-kind-checks-score", "1")
      assert has_element?(view, "#pb-kind-checks-summary", "Nothing stops a publish.")
      refute has_element?(view, "#pb-kind-checks-title", "to fix")
    end

    test "the title counts what stops a publish, as the top bar's count does", %{conn: conn} do
      view =
        panel(conn, %{
          findings: [
            %{message: "Broken.", level: :error},
            %{message: "Careful.", level: :warning}
          ]
        })

      assert has_element?(view, "#pb-kind-checks-title", "2 things to fix")
      assert has_element?(view, "#pb-kind-checks-summary", "1 blocker · 1 warning")
    end

    test "a warning that holds the publish counts and reads as what stops it", %{conn: conn} do
      view =
        panel(conn, %{
          findings: [
            %{message: "Never tried.", level: :warning, holds: true},
            %{message: "Careful.", level: :warning}
          ]
        })

      assert has_element?(view, "#pb-kind-checks-title", "2 things to fix")
      assert has_element?(view, "#pb-kind-checks-summary", "1 blocker · 1 warning")
    end

    test "notes have a chip of their own, so the chips add up to All", %{conn: conn} do
      view =
        panel(conn, %{
          findings: [
            %{message: "Broken.", level: :error, group: "A"},
            %{message: "Worth knowing.", level: :note, group: "A"},
            %{message: "Fine.", level: :ok, group: "B"}
          ]
        })

      assert has_element?(view, "#pb-kind-checks-filter-all", "3")
      assert has_element?(view, "#pb-kind-checks-filter-notes", "1")

      view |> element("#pb-kind-checks-filter-notes") |> render_click()
      audit_read(view)

      assert has_element?(view, "#pb-kind-checks", "Worth knowing.")
      refute has_element?(view, "#pb-kind-checks", "Broken.")
      refute has_element?(view, "#pb-kind-checks", "Fine.")
    end

    test "two equal findings fold into one row with ×2, and its fix is handed both parts", %{
      conn: conn
    } do
      fix = %{fix: "remove", label: "Remove the group"}

      findings =
        for id <- ["a", "b"],
            do: %{rule: "empty", level: :error, message: "Empty.", container: id, fixes: [fix]}

      parts = Map.new(["a", "b"], &{{:container, &1}, %{label: "Same", icon: :frame}})
      view = panel(conn, %{findings: findings, parts: parts})

      assert count(view, "[data-testid=kind-finding]") == 1
      assert has_text?(view, "[data-testid=audit-repeat]", "×2")
      assert has_text?(view, "#pb-kind-checks-fix-empty-a", "Remove the group · all 2")
      assert has_element?(view, ~s([phx-value-targets="container:a,container:b"]))
    end

    test "a folded row's press chooses the part after the one chosen, and says which it is", %{
      conn: conn
    } do
      findings =
        for id <- ["a", "b"], do: %{rule: "r", level: :warning, message: "Same.", node: id}

      parts = Map.new(["a", "b"], &{{:node, &1}, %{label: "Approve", icon: :box}})

      first = panel(conn, %{findings: findings, parts: parts})
      assert has_element?(first, ~s([data-testid=audit-go][phx-value-id="a"]))
      refute has_element?(first, ~s([data-testid=audit-go][phx-value-id="b"]))

      second = panel(conn, %{findings: findings, parts: parts, selection: {:node, "a"}})
      assert has_element?(second, ~s([data-testid=audit-go][phx-value-id="b"]))
      assert has_text?(second, "[data-testid=kind-finding]", "1 of 2")
    end

    test "a finding with no group sits under Other, after the named ones", %{conn: conn} do
      view =
        panel(conn, %{
          findings: [
            %{message: "Loose.", level: :warning},
            %{message: "Named.", level: :warning, group: "People"}
          ]
        })

      html = render(view)
      assert has_element?(view, "#pb-kind-checks-group-other", "Loose.")
      assert has_element?(view, "#pb-kind-checks-group-people", "Named.")
      {people, _} = :binary.match(html, "pb-kind-checks-group-people")
      {other, _} = :binary.match(html, "pb-kind-checks-group-other")
      assert people < other
    end

    test "a listed group stands even when it holds nothing, and says nothing is checked there", %{
      conn: conn
    } do
      view =
        panel(conn, %{
          findings: [%{message: "Loose.", level: :warning}],
          groups: [{"publish", "Before you publish"}]
        })

      assert has_element?(view, "#pb-kind-checks-group-publish", "Before you publish")
      assert has_element?(view, "#pb-kind-checks-badge-publish", "nothing to check")

      assert has_element?(
               view,
               "#pb-kind-checks-group-publish",
               "No check applies to this document yet."
             )
    end

    test "the filter chips are the table's own filter, and show only their rows", %{conn: conn} do
      findings = [
        %{message: "Broken.", level: :error, group: "A"},
        %{message: "Careful.", level: :warning, group: "A"},
        %{message: "Fine.", level: :ok, group: "B"}
      ]

      view = panel(conn, %{findings: findings})

      assert has_element?(view, "#pb-kind-checks-filter-all[aria-pressed=true]", "3")
      assert has_element?(view, "#pb-kind-checks-filter-errors", "1")

      view |> element("#pb-kind-checks-filter-passed") |> render_click()
      audit_read(view)

      assert has_element?(view, "#pb-kind-checks[data-filter=passed]")
      assert has_element?(view, "#pb-kind-checks-filter-passed[aria-pressed=true]")
      assert has_element?(view, "#pb-kind-checks", "Fine.")
      refute has_element?(view, "#pb-kind-checks", "Broken.")
      refute has_element?(view, "#pb-kind-checks", "Careful.")
      assert has_element?(view, "#pb-kind-checks-summary", "1 blocker · 1 warning")

      view |> element("#pb-kind-checks-filter-errors") |> render_click()
      audit_read(view)
      assert has_element?(view, "#pb-kind-checks", "Broken.")
      refute has_element?(view, "#pb-kind-checks", "Fine.")

      view |> element("#pb-kind-checks-filter-all") |> render_click()
      audit_read(view)
      assert has_element?(view, "#pb-kind-checks[data-filter=all]")
      assert count(view, "[data-testid=kind-finding]") == 3

      only_error = panel(conn, %{findings: [hd(findings)]})
      refute has_element?(only_error, "#pb-kind-checks-filter-warnings")
    end

    test "a chip with nothing to show says so", %{conn: conn} do
      view = panel(conn, %{findings: [%{message: "Fine.", level: :ok}]})

      view |> element("#pb-kind-checks-filter-passed") |> render_click()
      audit_read(view)
      assert has_element?(view, "#pb-kind-checks", "Fine.")

      view |> with_target("#pb-kind-checks") |> render_click("filter", %{"level" => "warning"})
      audit_read(view)
      assert has_element?(view, "#pb-kind-checks-filter-warnings[aria-pressed=true]")
      assert has_element?(view, "#pb-kind-checks-empty-filter", "No warnings.")
    end

    test "a finding with a part and no fix offers Show me; one with a fix does not", %{conn: conn} do
      view =
        panel(conn, %{findings: [%{rule: "r", message: "Look.", level: :warning, node: "n1"}]})

      assert has_element?(view, ~s(#pb-kind-checks-row-r-n1-show[phx-value-id="n1"]), "Show me")

      fixed =
        panel(conn, %{
          findings: [
            %{
              rule: "r",
              message: "Look.",
              level: :warning,
              node: "n1",
              fixes: [%{fix: "f", label: "Do it"}]
            }
          ]
        })

      refute has_element?(fixed, "#pb-kind-checks", "Show me")
      assert has_element?(fixed, "#pb-kind-checks-fix-r-n1", "Do it")
    end

    test "two messages of one rule on one part get their own row ids; the first keeps its own",
         %{conn: conn} do
      view =
        panel(conn, %{
          findings:
            for(
              message <- ["No limits of its own.", "Calls os.execute on line 4."],
              do: %{rule: "script", level: :warning, message: message, node: "lua"}
            )
        })

      assert has_element?(view, "#pb-kind-checks-row-script-lua", "No limits of its own.")
      assert has_element?(view, "#pb-kind-checks-row-script-lua-2", "Calls os.execute on line 4.")

      for id <- ~w(row-script-lua row-script-lua-2) do
        for suffix <- ["", "-go", "-show"] do
          assert count(view, "#pb-kind-checks-#{id}#{suffix}") == 1
        end
      end

      fixed =
        panel(conn, %{
          findings:
            for(
              message <- ["One.", "Two."],
              do: %{
                rule: "script",
                level: :warning,
                message: message,
                node: "lua",
                fixes: [%{fix: "f", label: "Do it"}]
              }
            )
        })

      assert count(fixed, "#pb-kind-checks-fix-script-lua") == 1
      assert count(fixed, "#pb-kind-checks-fix-script-lua-2") == 1
    end

    test "with no insight there is no card and no empty box where one would be", %{conn: conn} do
      view = panel(conn, %{findings: []})
      refute has_element?(view, "#pb-kind-checks-insights")
    end

    test "a page finding reads in the page's ids", %{conn: conn} do
      view =
        panel(conn, %{
          panel_id: "pb-audit",
          findings: [
            %{
              node_id: "n1",
              group: :forms,
              severity: :blocker,
              rule: "form-x",
              message: "M",
              fixes: [%{fix: nil, label: "Fix"}]
            }
          ],
          groups: [{:forms, "Forms"}]
        })

      assert has_element?(view, "#pb-audit-group-forms")
      assert has_element?(view, "#pb-audit-badge-forms", "1 issue")
      assert has_element?(view, "#pb-audit-fix-form-x-n1", "Fix")
    end
  end

  describe "in the editor" do
    @builder "/admin/dashboard/runtime/builder/test.audit/a1"

    setup do
      register!(AuditKind.Plugin, "builder:kinds")

      on_exit(fn ->
        for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
            match?({:ok, _session}, DocumentSession.fetch(token)),
            do: DocumentSession.close(token)
      end)

      :ok
    end

    defp open_kind_audit(view) do
      tab = (has_element?(view, "#pb-rail-audit") && "#pb-rail-audit") || "#pb-rail-checks"
      view |> element(tab) |> render_click()
      audit_read(view)
      view
    end

    defp chosen(view) do
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#pb-root")
      |> LazyHTML.attribute("data-selection")
      |> case do
        [key] when is_binary(key) ->
          [type, id] = String.split(key, ":", parts: 2)
          {String.to_existing_atom(type), id}

        _none ->
          nil
      end
    end

    defp session do
      [token] =
        for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
            match?({:ok, %{kind: AuditKind}}, DocumentSession.fetch(token)),
            do: token

      {:ok, session} = DocumentSession.fetch(token)
      session
    end

    defp host(session) do
      problems = AuditKind.Document.problems(session.document, %{})

      %{
        kind_host: %{kind: AuditKind},
        session: session,
        findings: KindAudit.findings(AuditKind, problems, session.document, %{}),
        current_user: nil
      }
    end

    test "lists every finding: the summary, the groups, the parts, and the folded twins", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, @builder)
      open_kind_audit(view)

      assert has_element?(view, "#pb-kind-checks-title", "Score")

      assert view
             |> element("[data-testid=rail-tab-count-audit]")
             |> render()
             |> LazyHTML.from_fragment()
             |> LazyHTML.text()
             |> String.trim() == "4"

      assert has_element?(view, "#pb-kind-checks-summary", "2 blockers · 2 warnings")

      assert has_element?(
               view,
               "#pb-kind-checks-group-groups [data-testid=audit-part]",
               "Empty one"
             )

      assert has_element?(
               view,
               "#pb-kind-checks-group-groups [data-testid=audit-part]",
               "Empty two"
             )

      assert has_element?(view, "#pb-kind-checks-group-steps [data-testid=audit-repeat]", "×2")
      assert has_element?(view, "#pb-kind-checks-group-before-you-publish", "It has a trigger.")
      assert has_element?(view, "#pb-kind-checks-group-other", "A loose note.")
    end

    test "a filter chip is held by the panel itself", %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)
      open_kind_audit(view)

      view |> element("#pb-kind-checks-filter-passed") |> render_click()

      audit_read(view)
      assert has_element?(view, "#pb-kind-checks[data-filter=passed]")
      assert has_element?(view, "#pb-kind-checks", "It has a trigger.")
      refute has_element?(view, "#pb-kind-checks", "This group has no step.")
    end

    test "a row's press chooses its part", %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)
      open_kind_audit(view)

      view |> element("#pb-kind-checks-row-empty-group-empty1-go") |> render_click()
      assert chosen(view) == {:container, "empty1"}
      refute_push_event(view, "pb:focus", _any)
    end

    test "a row about a field chooses its part and puts the cursor in that field", %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)
      open_kind_audit(view)

      view |> element("[data-testid=audit-go][phx-value-field=label]") |> render_click()

      assert {:node, "twin" <> _n} = chosen(view)
      assert_push_event(view, "pb:focus", %{to: ~s(#pb-kind-inspector [id$="-field-label"])})
    end

    test "a field name that is not a plain name is not handed to the page" do
      assert %{field: "url"} =
               AuditFinding.normalize(%{message: "x", level: :error, field: "url"})

      assert %{field: nil} =
               AuditFinding.normalize(%{message: "x", level: :error, field: "a\"]x"})
    end

    test "fix/2 answers the kind's ops for every folded part, as one History row", %{conn: conn} do
      {:ok, _view, _html} = live(conn, @builder)

      ref =
        :telemetry_test.attach_event_handlers(self(), [[:mishka_cms, :builder, :audit, :fixed]])

      session = session()
      before = length(DocumentSession.entries(session))

      assert {:ops, ops, "Fixed: removed 2 empty groups"} =
               KindAudit.fix(
                 %{
                   "rule" => "empty_group",
                   "fix" => "remove",
                   "targets" => "container:empty1,container:empty2"
                 },
                 host(session)
               )

      assert_receive {[:mishka_cms, :builder, :audit, :fixed], ^ref, %{count: 2},
                      %{rule: "empty_group", fix: "remove", outcome: :ops}}

      {:ok, fixed} =
        DocumentSession.apply_ops(session.token, ops, "Fixed: removed 2 empty groups")

      assert length(DocumentSession.entries(fixed)) == before + 1
      refute Enum.any?(fixed.document.containers, &(&1.id in ["empty1", "empty2"]))

      {:ok, undone} = DocumentSession.undo(session.token)
      assert Enum.count(undone.document.containers, &(&1.id in ["empty1", "empty2"])) == 2
    end

    test "pressing Fix all in the editor applies it to every folded part as one History row, and one undo brings it back",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)
      open_kind_audit(view)
      before = length(DocumentSession.entries(session()))

      assert has_text?(view, "#pb-kind-checks-fix-twin-twin1", "Rename it · all 2")
      view |> element("#pb-kind-checks-fix-twin-twin1") |> render_click()
      audit_read(view)

      fixed = session()
      assert length(DocumentSession.entries(fixed)) == before + 1
      assert hd(DocumentSession.entries(fixed)).label == "Fixed: renamed the twins"

      assert fixed.document.nodes
             |> Enum.filter(&(&1.id in ["twin1", "twin2"]))
             |> Enum.all?(&(&1.label == "Named"))

      refute has_element?(view, "#pb-kind-checks-group-steps")

      {:ok, undone} = DocumentSession.undo(fixed.token)

      assert undone.document.nodes
             |> Enum.filter(&(&1.id in ["twin1", "twin2"]))
             |> Enum.all?(&(&1.label == "Twin"))
    end

    test "a fix on one row changes only that row's part", %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)
      open_kind_audit(view)

      assert has_element?(view, "#pb-kind-checks-row-empty-group-empty1")
      view |> element("#pb-kind-checks-fix-empty_group-empty1") |> render_click()
      audit_read(view)

      ids = Enum.map(session().document.containers, & &1.id)
      refute "empty1" in ids
      assert "empty2" in ids
      assert hd(DocumentSession.entries(session())).label == "Fixed: removed 1 empty groups"

      refute has_element?(view, "#pb-kind-checks-row-empty-group-empty1")
      assert has_element?(view, "#pb-kind-checks-row-empty-group-empty2")
      assert has_element?(view, "#pb-kind-checks-score[data-open='3']")
    end

    test "a refused fix pressed in the editor is said under its row", %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)
      open_kind_audit(view)

      render_click(view, "audit_fix", %{
        "rule" => "twin",
        "fix" => "nope",
        "targets" => "node:twin1,node:twin2"
      })

      audit_read(view)
      assert has_element?(view, "#pb-kind-checks [data-testid=audit-refused]", "Not that one.")
    end

    test "a third extension's fix on another's rule is offered and run (T-X4)", %{conn: conn} do
      register!(OtherFix, "builder:audit:fixes")
      {:ok, view, _html} = live(conn, @builder)
      open_kind_audit(view)

      assert has_element?(
               view,
               "#pb-kind-checks-fix-empty_group-empty1-keep-it",
               "Keep it as a placeholder"
             )

      refute has_element?(view, "#pb-kind-checks-group-steps", "Keep it as a placeholder")

      assert {:ops, [%{"kind" => "rename", "label" => "Placeholder"}],
              "Fixed: kept the groups as placeholders"} =
               KindAudit.fix(
                 %{"rule" => "empty_group", "fix" => "keep-it", "targets" => "container:empty1"},
                 host(session())
               )
    end

    test "a plugin's fix under the key of the kind's own never runs in its place", %{conn: conn} do
      register!(ShadowFix, "builder:audit:fixes")
      {:ok, _view, _html} = live(conn, @builder)

      log =
        ExUnit.CaptureLog.capture_log(fn ->
          refute {:ops, [], "Shadowed"} ==
                   KindAudit.fix(
                     %{
                       "rule" => "empty_group",
                       "fix" => "remove",
                       "targets" => "container:empty1"
                     },
                     host(session())
                   )
        end)

      assert log =~ "has the key of"
    end

    test "a refused fix is said under its row", %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)
      open_kind_audit(view)

      assert :refused =
               KindAudit.fix(
                 %{"rule" => "twin", "fix" => "nope", "targets" => "node:twin1,node:twin2"},
                 host(session())
               )

      assert_received {:phoenix, :send_update,
                       {{KindAudit.Live, "pb-kind-audit"},
                        %{refused: {"twin|node:twin1,node:twin2", "Not that one."}}}} = told

      send(view.pid, told)
      audit_read(view)
      assert has_element?(view, "#pb-kind-checks [data-testid=audit-refused]", "Not that one.")
    end

    test "a third extension's insight card is drawn over the findings (T-X5)", %{conn: conn} do
      register!(InsightPlugin, "builder:audit:insights")
      {:ok, view, _html} = live(conn, @builder)
      open_kind_audit(view)

      assert has_element?(
               view,
               "#pb-kind-checks-insights #pb-test-insight",
               "the insight read 6 findings"
             )
    end

    test "a third extension's check reads the document and the record it is handed", %{
      conn: conn
    } do
      register!(DocumentCheck, "builder:audit:checks")
      {:ok, view, _html} = live(conn, @builder)
      open_kind_audit(view)

      assert render(view) =~ "twin1 is read from a1."
    end

    test "with no insight plugin no card is drawn (L-36)", %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)
      open_kind_audit(view)

      refute has_element?(view, "#pb-kind-checks-insights")
    end

    test "the Audit reads its rows again when the document changes, and keeps its chip", %{
      conn: conn
    } do
      {:ok, view, _html} = live(conn, @builder)
      open_kind_audit(view)

      view |> element("#pb-kind-checks-filter-errors") |> render_click()
      audit_read(view)
      assert count(view, "#pb-kind-checks [data-testid=kind-finding]") == 2

      {:ok, _changed} =
        DocumentSession.apply_ops(
          session().token,
          [%{"kind" => "remove_container", "id" => "empty2"}],
          "Removed"
        )

      audit_read(view)

      assert has_element?(view, "#pb-kind-checks[data-filter=errors]")
      assert count(view, "#pb-kind-checks [data-testid=kind-finding]") == 1
      refute has_element?(view, "#pb-kind-checks-row-empty-group-empty2")
      assert has_element?(view, "#pb-kind-checks-score[data-open='3']")
    end
  end

  describe "a kind's own Audit" do
    setup do
      register!(MishkaCmsBuilder.Test.OwnAudit.Plugin, "builder:kinds")

      on_exit(fn ->
        for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
            match?({:ok, _session}, DocumentSession.fetch(token)),
            do: DocumentSession.close(token)
      end)

      :ok
    end

    test "is painted by the kind's own adapter where it has a piece, and by the builder's elsewhere",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, "/admin/dashboard/runtime/builder/test.own_adapter/a1")
      view |> element("#pb-rail-audit") |> render_click()
      audit_read(view)

      assert has_element?(view, "#pb-kind-checks-group-groups-head[data-own-adapter]", "Groups")
      assert has_element?(view, "#pb-kind-checks-title", "Score")
      assert has_element?(view, "#pb-kind-checks-group-groups [data-testid=kind-finding]")
    end

    test "is laid out by the kind's own template", %{conn: conn} do
      {:ok, view, _html} = live(conn, "/admin/dashboard/runtime/builder/test.own_template/a1")
      view |> element("#pb-rail-audit") |> render_click()
      audit_read(view)

      assert has_element?(
               view,
               "#pb-kind-checks[data-own-template=true]",
               "This group has no step."
             )

      refute has_element?(view, "#pb-kind-checks-title")
    end
  end
end
