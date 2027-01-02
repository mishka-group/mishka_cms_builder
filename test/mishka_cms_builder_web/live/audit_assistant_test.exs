# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.AuditAssistantTest.Checks do
  @moduledoc "A check without a fix on each step labelled \"Twin\" and on each empty group, and a note, in the kind `test.audit`."
  use MishkaInstaller.Event.Hook, event: "builder:audit:checks"

  @impl true
  def call(%{checks: checks, editor: "test.audit", document: document} = payload) do
    %{nodes: nodes, containers: containers} = document

    wordy =
      for %{id: id, label: "Twin"} <- nodes,
          do: %{
            rule: "wordy",
            message: "The name says nothing",
            suggestion: "Say what it does.",
            level: :warning,
            node: id,
            editors: ["test.audit"]
          }

    unsaid =
      for %{id: "empty" <> _n = id} <- containers,
          do: %{
            rule: "unsaid",
            message: "Nobody knows what it is for.",
            level: :warning,
            container: id,
            editors: ["test.audit"]
          }

    note = %{rule: "aside", message: "By the way.", level: :note, editors: ["test.audit"]}
    {:reply, %{payload | checks: checks ++ [note | wordy ++ unsaid]}}
  end

  def call(payload), do: {:reply, payload}
end

defmodule MishkaCmsBuilderWeb.Live.AuditAssistantTest do
  @moduledoc """
  The Audit's Fix through the site's assistant (`MishkaCmsBuilder.Assistant.take/4`), in a kind's editor
  and in the page editor: which findings offer it, what the assistant is handed, where the work shows,
  and what the person reads when it is refused.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.{Assistant, DocumentSession, EditorSession}
  alias MishkaCmsBuilder.States.EditorSessionState
  alias MishkaCmsBuilder.Test.{Assistants, AuditKind}
  alias MishkaCmsBuilderWeb.Live.AuditAssistantTest.Checks
  alias MishkaCmsCore.Runtime.Authoring.Tree
  alias MishkaCmsCore.Runtime.Authoring.Tree.Serializer
  alias MishkaCmsCore.Settings

  @kind "/admin/dashboard/runtime/builder/test.audit/a1"
  @page ~s(<main><h1>Studio</h1><a href="/pricing"></a><img src="/a.jpg" /></main>)
  @link ~s|#pb-audit button[data-rule="link-text"]|
  @wordy ~s|#pb-kind-checks button[data-rule="wordy"]|

  setup do
    register_plugin(AuditKind.Plugin, "builder:kinds")
    register_plugin(Checks, "builder:audit:checks")

    on_exit(fn ->
      Assistants.forget()
      Settings.load_definitions()

      for token <- EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)
  end

  defp install(module), do: register_plugin(module, "builder:rails")

  defp kind_audit(conn) do
    {:ok, view, _html} = live(conn, @kind)
    open_audit(view)
    view
  end

  defp page_audit(conn, site) do
    page = create_page!(site_id: site.id, template: @page)
    {:ok, view, _html} = open_builder(conn, page)
    open_audit(view)
    {view, page}
  end

  defp session(id) do
    Enum.find_value(EditorSessionState.tokens(), fn token ->
      case fetched(token) do
        {:ok, %{resource_id: ^id} = session} -> session
        _other -> nil
      end
    end)
  end

  defp fetched(token) do
    with :error <- DocumentSession.fetch(token), do: EditorSession.fetch(token)
  end

  defp labels(session), do: Map.new(session.document.nodes, &{&1.id, &1.label})

  describe "a kind's editor" do
    test "a finding nobody has a fix for offers Fix, and only that one", %{conn: conn} do
      install(Assistants.Helper)
      view = kind_audit(conn)

      assert has_element?(view, "#{@wordy}[data-fix=assistant]", "Fix")
      refute has_element?(view, ~s|#pb-kind-checks button[data-rule="aside"]|)
      assert has_element?(view, ~s|#pb-kind-checks button[data-rule="twin"][data-fix=rename]|)
      refute has_element?(view, ~s|#pb-kind-checks button[data-rule="twin"][data-fix=assistant]|)
    end

    test "Fix hands the finding over, and its work shows in the Assistant tab", %{conn: conn} do
      install(Assistants.Helper)
      view = kind_audit(conn)
      view |> element(@wordy) |> render_click()

      assert has_element?(view, "#pb-rail-assistant[aria-selected=true]")
      assert has_element?(view, "#fake-assistant-helper")

      assert %{
               "twin1" => "wordy: Fix this: The name says nothing. Say what it does." <> more,
               "twin2" => "wordy: Fix this:" <> _both
             } = labels(session("a1"))

      assert more == " It is so in 2 places: fix each of them."
    end

    test "Fix names the group a finding is about, and its rule", %{conn: conn} do
      install(Assistants.Helper)
      view = kind_audit(conn)
      view |> element("#pb-kind-checks-fix-unsaid-empty2") |> render_click()

      assert ["empty2"] =
               for(
                 %{label: "unsaid: Fix this: Nobody knows" <> _more, id: id} <-
                   session("a1").document.containers,
                 do: id
               )
    end

    test "an assistant that takes no wish leaves it at Show me", %{conn: conn} do
      install(Assistants.Rival)
      view = kind_audit(conn)

      refute has_element?(view, "#pb-kind-checks [data-fix=assistant]")
      assert has_element?(view, "#pb-kind-checks [id^=pb-kind-checks-row-wordy][id$=-show]")
    end

    test "with no assistant it stays at Show me", %{conn: conn} do
      view = kind_audit(conn)

      refute has_element?(view, "#pb-kind-checks [data-fix=assistant]")
      assert has_element?(view, "#pb-kind-checks [id^=pb-kind-checks-row-wordy][id$=-show]")
    end

    test "turned off in between, it changes nothing and says why under the row", %{
      conn: conn,
      site: site
    } do
      install(Assistants.Helper)
      view = kind_audit(conn)
      before = labels(session("a1"))
      Settings.put(Assistant.setting(), "none", site_id: session("a1").site_id || site.id)
      Assistants.switch_off("helper", DocumentSession.record_site(session("a1")))
      view |> element(@wordy) |> render_click()
      audit_read(view)

      assert has_element?(
               view,
               "#pb-kind-checks [data-testid=audit-refused]",
               "does not use that assistant now"
             )

      assert has_element?(view, "#pb-rail-audit[aria-selected=true]")
      assert labels(session("a1")) == before
    end

    test "a finding that went in between changes nothing", %{conn: conn} do
      install(Assistants.Helper)
      view = kind_audit(conn)
      before = labels(session("a1"))
      pressed = %{"rule" => "gone", "fix" => "assistant", "targets" => "node:twin1"}
      render_click(view, "audit_fix", pressed)

      assert labels(session("a1")) == before
      assert has_element?(view, "#pb-rail-audit[aria-selected=true]")
    end
  end

  describe "the page editor" do
    test "Fix hands the finding and its element over, and opens the Assistant tab", %{
      conn: conn,
      site: site
    } do
      install(Assistants.Helper)
      {view, page} = page_audit(conn, site)
      assert has_element?(view, "#{@link}[data-fix=assistant]", "Fix")
      view |> element(@link) |> render_click()

      assert has_element?(view, "#pb-assistant-body #fake-assistant-helper")
      %{tree: tree} = session(page.id)
      link = Enum.find(Tree.walk(tree), &(&1.tag == "a"))
      html = Serializer.serialize(tree)
      assert html =~ "Give this link visible text."
      assert html =~ ~s(data-about="#{link.id}")
    end

    test "refused, it says why under the row and stays in the Audit", %{conn: conn, site: site} do
      install(Assistants.Helper)
      {view, page} = page_audit(conn, site)
      {:ok, _session} = EditorSession.set_stage(session(page.id).token, :published)
      view |> element(@link) |> render_click()
      audit_read(view)

      assert has_element?(view, "#pb-audit [data-testid=audit-refused]", "Switch to Draft")
      refute has_element?(view, "#fake-assistant-helper")
      assert %{past: []} = session(page.id)
    end

    test "what the settings hold is fixed there, with an assistant or none", %{
      conn: conn,
      site: site
    } do
      {view, _page} = page_audit(conn, site)
      fix = ~s|#pb-audit button[data-rule="og-image"]|
      assert has_element?(view, "#{fix}[data-fix=settings]", "Fix")
      view |> element(fix) |> render_click()

      assert has_element?(view, "#pb-settings-tab-seo[aria-selected=true]")
    end
  end
end
