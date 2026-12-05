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

defmodule MishkaCmsBuilderWeb.Live.KindAuditTest do
  @moduledoc """
  The Audit panel both editors share (`MishkaCmsBuilderWeb.Live.KindAudit`) reads a kind's
  findings and the page editor's as one row, collects a kind's findings with what plugins add,
  and finds the fixes a plugin adds to a rule.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Test.AuditKind
  alias MishkaCmsBuilder.Test.LiveKind
  alias MishkaCmsBuilderWeb.Live.KindAudit
  alias MishkaCmsBuilderWeb.Live.KindAuditTest.DocumentCheck
  alias MishkaCmsBuilderWeb.Live.KindAuditTest.FixPlugin
  alias MishkaCmsBuilderWeb.Live.KindAuditTest.InsightPlugin
  alias MishkaCmsBuilderWeb.Live.KindAuditTest.OtherFix
  alias MishkaCmsBuilderWeb.Live.KindAuditTest.ShadowFix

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

    html = render_component(&KindAudit.panel/1, findings: findings, parts: parts)

    assert html |> LazyHTML.from_fragment() |> LazyHTML.query("[data-part-svg]") |> Enum.count() ==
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

  describe "panel/1" do
    test "draws a row per finding and, with none, says there is nothing to fix" do
      html =
        render_component(&KindAudit.panel/1,
          findings: [%{message: "Nobody answers", level: :error, node: "a"}]
        )

      assert html =~ "Nobody answers"
      assert html =~ "1 stops a publish"

      clear = render_component(&KindAudit.panel/1, findings: [], publish_event: "stage_publish")
      assert clear =~ "Nothing to fix."
      assert clear =~ "Ready to publish."
      assert clear =~ ~s(phx-click="stage_publish")
    end

    test "two equal findings fold into one row with ×2, and its fix is handed both parts" do
      fix = %{fix: "remove", label: "Remove the group"}

      findings =
        for id <- ["a", "b"],
            do: %{rule: "empty", level: :error, message: "Empty.", container: id, fixes: [fix]}

      parts = %{{:container, "a"} => %{label: "Same", icon: :frame}}
      parts = Map.put(parts, {:container, "b"}, %{label: "Same", icon: :frame})

      assert [%{count: 2, targets: [{:container, "a"}, {:container, "b"}]}] =
               KindAudit.folded(findings, parts)

      html = render_component(&KindAudit.panel/1, findings: findings, parts: parts)
      doc = LazyHTML.from_fragment(html)

      assert doc |> LazyHTML.query("[data-testid=kind-finding]") |> Enum.count() == 1
      assert html =~ "×2"
      assert html =~ "Remove the group · all 2"

      assert doc
             |> LazyHTML.query(~s([phx-value-targets="container:a,container:b"]))
             |> Enum.any?()
    end

    test "equal messages on parts with different names stay two rows" do
      findings =
        for id <- ["a", "b"],
            do: %{rule: "empty", level: :error, message: "Empty.", container: id}

      parts = %{
        {:container, "a"} => %{label: "One", icon: :frame},
        {:container, "b"} => %{label: "Two", icon: :frame}
      }

      assert [%{count: 1}, %{count: 1}] = KindAudit.folded(findings, parts)
    end

    test "a folded row's press chooses the part after the one chosen, and says which it is" do
      findings =
        for id <- ["a", "b"], do: %{rule: "r", level: :warning, message: "Same.", node: id}

      parts = Map.new(["a", "b"], &{{:node, &1}, %{label: "Approve", icon: :box}})

      first = render_component(&KindAudit.panel/1, findings: findings, parts: parts)
      assert first =~ ~s(phx-value-id="a")
      refute first =~ ~s(phx-value-id="b")

      second =
        render_component(&KindAudit.panel/1,
          findings: findings,
          parts: parts,
          selection: {:node, "a"}
        )

      assert second =~ ~s(phx-value-id="b")
      assert second =~ "1 of 2"
    end

    test "a finding with no group sits under Other, after the named ones" do
      html =
        render_component(&KindAudit.panel/1,
          findings: [
            %{message: "Loose.", level: :warning},
            %{message: "Named.", level: :warning, group: "People"}
          ]
        )

      assert html =~ ~s(id="pb-kind-checks-group-other")
      assert html =~ ~s(id="pb-kind-checks-group-people")
      {people, _} = :binary.match(html, "pb-kind-checks-group-people")
      {other, _} = :binary.match(html, "pb-kind-checks-group-other")
      assert people < other
    end

    test "a listed group stands even when it holds nothing, and is healthy" do
      html =
        render_component(&KindAudit.panel/1,
          findings: [%{message: "Loose.", level: :warning}],
          groups: [{"publish", "Before you publish"}]
        )

      assert html =~ "Before you publish"
      assert html =~ "healthy"
    end

    test "the filter chips show only their rows" do
      findings = [
        %{message: "Broken.", level: :error, group: "A"},
        %{message: "Careful.", level: :warning, group: "A"},
        %{message: "Fine.", level: :ok, group: "B"}
      ]

      passed = render_component(&KindAudit.panel/1, findings: findings, filter: "passed")
      assert passed =~ "Fine."
      refute passed =~ "Broken."
      refute passed =~ "Careful."

      errors = render_component(&KindAudit.panel/1, findings: findings, filter: "errors")
      assert errors =~ "Broken."
      refute errors =~ "Fine."

      warnings =
        render_component(&KindAudit.panel/1, findings: [hd(findings)], filter: "warnings")

      assert warnings =~ "No warnings."
    end

    test "a finding with a part and no fix offers Show me; one with a fix does not" do
      html =
        render_component(&KindAudit.panel/1,
          findings: [%{rule: "r", message: "Look.", level: :warning, node: "n1"}]
        )

      assert html =~ "Show me"
      assert html =~ ~s(id="pb-kind-checks-row-r-n1-show")
      assert html =~ ~s(phx-value-id="n1")

      fixed =
        render_component(&KindAudit.panel/1,
          findings: [
            %{
              rule: "r",
              message: "Look.",
              level: :warning,
              node: "n1",
              fixes: [%{fix: "f", label: "Do it"}]
            }
          ]
        )

      refute fixed =~ "Show me"
      assert fixed =~ ~s(id="pb-kind-checks-fix-r-n1")
    end

    test "with no insight there is no card and no empty box where one would be" do
      html = render_component(&KindAudit.panel/1, findings: [])
      refute html =~ "pb-kind-checks-insights"
    end

    test "a page finding reads in the page's ids" do
      html =
        render_component(&KindAudit.panel/1,
          id: "pb-audit",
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
        )

      assert html =~ ~s(id="pb-audit-group-forms")
      assert html =~ ~s(id="pb-audit-badge-forms")
      assert html =~ ~s(id="pb-audit-fix-form-x-n1")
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

      assert has_element?(view, "#pb-kind-checks-title", "4 things to fix")

      assert view
             |> element("[data-testid=rail-tab-count-audit]")
             |> render()
             |> LazyHTML.from_fragment()
             |> LazyHTML.text()
             |> String.trim() == "4"

      assert has_element?(view, "#pb-kind-checks-summary", "2 stop a publish · 2 warnings")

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
      assert %{field: "url"} = KindAudit.normalize(%{message: "x", level: :error, field: "url"})
      assert %{field: nil} = KindAudit.normalize(%{message: "x", level: :error, field: "a\"]x"})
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

      assert has_element?(view, "#pb-kind-checks-fix-twin-twin1", "Rename it · all 2")
      view |> element("#pb-kind-checks-fix-twin-twin1") |> render_click()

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

      view |> element("#pb-kind-checks-fix-empty_group-empty1") |> render_click()

      ids = Enum.map(session().document.containers, & &1.id)
      refute "empty1" in ids
      assert "empty2" in ids
      assert hd(DocumentSession.entries(session())).label == "Fixed: removed 1 empty groups"
    end

    test "a refused fix pressed in the editor is said under its row", %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)
      open_kind_audit(view)

      render_click(view, "audit_fix", %{
        "rule" => "twin",
        "fix" => "nope",
        "targets" => "node:twin1,node:twin2"
      })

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
  end
end
