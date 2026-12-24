# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.AssistantTabTest do
  @moduledoc """
  The Assistant tab with assistants installed (`MishkaCmsBuilder.Assistant`), in a kind's editor and
  in the page editor: the one the site uses draws the tab under the agents banner, a site picks one
  in Settings, and what it changes for the person on the page is theirs to undo.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.{AgentAccess, Assistant, DocumentSession, EditorSession}
  alias MishkaCmsBuilder.Test.{AgentKind, Assistants}
  alias MishkaCmsBuilderWeb.Live.{KindParts, KindSheet}
  alias MishkaCmsCore.Runtime.Authoring.Tree.Serializer
  alias MishkaCmsCore.Settings

  setup %{site: site} do
    register_plugin(AgentKind.Plugin, "builder:kinds")
    id = "asked-#{System.unique_integer([:positive])}"
    AgentKind.Document.put_site(id, site.id)

    on_exit(fn ->
      Assistants.forget()
      AgentKind.Document.forget(id)
      Settings.load_definitions()

      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    %{id: id}
  end

  defp install(modules), do: Enum.each(modules, &register_plugin(&1, "builder:rails"))

  defp opened(conn, id) do
    {:ok, view, _html} = live(conn, "/admin/dashboard/runtime/builder/test.agent/#{id}")
    render_click(view, "set_rail_tab", %{"tab" => "assistant"})
    view
  end

  defp person(who, conn, site) do
    case who do
      :master -> conn
      :site_admin -> narrow_conn(site, ["*"])
    end
  end

  defp page_session(page) do
    Enum.find_value(MishkaCmsBuilder.States.EditorSessionState.tokens(), :error, fn token ->
      with {:ok, %{resource_id: id} = session} when id == page.id <- EditorSession.fetch(token),
           do: {:ok, session},
           else: (_another -> nil)
    end)
  end

  defp published(page) do
    Ash.get!(MishkaCmsCore.Runtime.Page, page.id, action: :master_get, authorize?: false).template
  end

  defp ask(view), do: view |> element("#fake-assistant-ask") |> render_click()

  for who <- [:master, :site_admin] do
    describe "#{who}: a kind's editor" do
      setup %{conn: conn, site: site}, do: %{conn: person(unquote(who), conn, site)}

      test "the only assistant draws the tab, under the agents banner", %{conn: conn, id: id} do
        install([Assistants.Helper])
        html = conn |> opened(id) |> render()

        assert html =~ ~s(id="fake-assistant-helper")
        refute html =~ ~s(id="pb-kind-assistant")
        assert html =~ ~r/id="pb-agents".*id="fake-assistant-helper"/s
      end

      test "with two and no pick the tab says so and links to Settings, where one is picked", %{
        conn: conn,
        site: site,
        id: id
      } do
        install([Assistants.Helper, Assistants.Rival])
        view = opened(conn, id)

        assert has_element?(view, "#pb-kind-assistant", "This site has not picked an assistant")

        assert has_element?(
                 view,
                 ~s(#pb-kind-assistant-pick[href="#{Assistant.settings_path()}"])
               )

        {:ok, settings, _html} = live(conn, Assistant.settings_path())

        if unquote(who) == :master,
          do: render_click(settings, "switch_scope", %{"scope" => site.id})

        assert has_element?(settings, ~s(option[value="rival"]), "Rival")
        render_submit(settings, "save", %{"settings" => %{Assistant.setting() => "rival"}})
        assert Settings.get_own(Assistant.setting(), nil, site.id) == "rival"

        assert conn |> opened(id) |> has_element?("#fake-assistant-rival")
      end

      test "what it changes for the person lands with the switch off, and one Undo takes it back",
           %{conn: conn, id: id} do
        install([Assistants.Helper])
        view = opened(conn, id)
        ask(view)

        assert has_text?(view, "#fake-assistant-said", "Done")
        assert has_text?(view, "#pb-kind-center", "From helper")
        refute AgentAccess.on({:kind, "test.agent"}, id, nil)
        refute has_element?(view, "#pb-agents-activity [data-kind=agent]")

        render_click(view, "open_sheet", %{"tab" => "history"})
        assert has_text?(view, "[id$=-history-1]", "Assistant, asked by you")

        render_click(view, "undo")
        refute has_text?(view, "#pb-kind-center", "From helper")
      end

      test "turned off while the tab is open, it changes nothing and says why", %{
        conn: conn,
        site: site,
        id: id
      } do
        install([Assistants.Helper])
        view = opened(conn, id)
        Assistants.switch_off("helper", site.id)
        ask(view)

        assert has_text?(view, "#fake-assistant-said", "does not use that assistant now")
        refute has_text?(view, "#pb-kind-center", "From helper")
      end
    end
  end

  test "a master's pick is each site's own", %{conn: conn, site: site, id: id} do
    install([Assistants.Helper, Assistants.Rival])
    store = create_site!(host: "store#{System.unique_integer([:positive])}.test")
    other = "asked-#{System.unique_integer([:positive])}"
    AgentKind.Document.put_site(other, store.id)
    on_exit(fn -> AgentKind.Document.forget(other) end)

    {:ok, settings, _html} = live(conn, Assistant.settings_path())

    for {site_id, key} <- [{site.id, "helper"}, {store.id, "rival"}] do
      render_click(settings, "switch_scope", %{"scope" => site_id})
      render_submit(settings, "save", %{"settings" => %{Assistant.setting() => key}})
    end

    assert conn |> opened(id) |> has_element?("#fake-assistant-helper")
    assert conn |> opened(other) |> has_element?("#fake-assistant-rival")
  end

  test "an editor who may not change settings sees no link and no such tab", %{site: site, id: id} do
    install([Assistants.Helper, Assistants.Rival])
    conn = narrow_conn(site, ["admin:dashboard:runtime:page"])
    view = opened(conn, id)

    assert has_element?(view, "#pb-kind-assistant", "This site has not picked an assistant")
    refute has_element?(view, "#pb-kind-assistant-pick")

    {:ok, settings, _html} = live(conn, Assistant.settings_path())
    refute has_element?(settings, ~s(option[value="rival"]))
  end

  test "History names who asked to another reader as everywhere: a master only as Master", %{
    conn: conn,
    site: site,
    id: id
  } do
    install([Assistants.Helper])
    view = opened(conn, id)
    ask(view)
    {:ok, session} = DocumentSession.resume("test.agent", id, actor(view).id)

    sheet = fn reader ->
      (&KindSheet.sheet/1)
      |> render_component(
        tab: "history",
        tabs: KindParts.sheet_tabs(AgentKind, nil),
        entries: DocumentSession.entries(session),
        ctx: %{actor: reader},
        kind: AgentKind,
        session: session
      )
      |> String.replace(["\u2068", "\u2069"], "")
    end

    reader = %{id: "reader", site_id: site.id}
    assert sheet.(reader) =~ "Assistant, asked by Master"
    assert sheet.(%{id: "other", site_id: nil}) =~ "Assistant, asked by boss@example.com"
  end

  describe "the page editor" do
    test "the site's assistant draws the tab under the banner", %{conn: conn, page: page} do
      install([Assistants.Helper])
      {:ok, view, _html} = open_builder(conn, page)
      view |> element("#pb-rail-assistant") |> render_click()

      assert has_element?(view, "#pb-agents")
      assert has_element?(view, "#pb-assistant-body #fake-assistant-helper")
      refute has_element?(view, "#pb-ai-form")
      refute has_element?(view, "#pb-kind-assistant")
      refute has_element?(view, "#pb-rail-helper")
    end

    for who <- [:master, :site_admin] do
      test "#{who}: what it changes for the person lands in the draft, and one Undo takes it back",
           %{
             conn: conn,
             site: site,
             page: page
           } do
        install([Assistants.Helper])
        {:ok, view, _html} = unquote(who) |> person(conn, site) |> open_builder(page)
        view |> element("#pb-rail-assistant") |> render_click()
        ask(view)

        assert has_text?(view, "#fake-assistant-said", "Done")
        assert {:ok, session} = page_session(page)
        assert Serializer.serialize(session.tree) =~ "From helper"

        assert [%{author_type: :ai, backend: "Helper", label: "Added a line"}] = session.past

        refute AgentAccess.on(:page, page.id, nil)
        refute has_element?(view, "#pb-agents-activity [data-kind=agent]")
        refute published(page) =~ "From helper"

        render_click(view, "undo")
        assert {:ok, undone} = page_session(page)
        refute Serializer.serialize(undone.tree) =~ "From helper"
      end
    end

    test "with the editor on Published it changes nothing and says why", %{conn: conn, page: page} do
      install([Assistants.Helper])
      {:ok, view, _html} = open_builder(conn, page)
      view |> element("#pb-rail-assistant") |> render_click()
      {:ok, session} = page_session(page)
      {:ok, _session} = EditorSession.set_stage(session.token, :published)
      ask(view)

      assert has_text?(view, "#fake-assistant-said", "Switch to Draft")
      assert {:ok, %{past: []}} = page_session(page)
    end

    test "its tab hears what the page hears", %{conn: conn, page: page} do
      install([Assistants.Helper])
      {:ok, view, _html} = open_builder(conn, page)
      view |> element("#pb-rail-assistant") |> render_click()
      ask(view)
      send(view.pid, {:news, "Half way"})

      assert has_text?(view, "#fake-assistant-said", "Half way")
    end

    test "one that answers in the editor's chat is not asked once the site stopped using it", %{
      conn: conn,
      page: page,
      site: site
    } do
      stub_assistant(%{})
      {:ok, view, _html} = open_builder(conn, page)
      view |> element("#pb-rail-assistant") |> render_click()
      Settings.put(Assistant.setting(), "none", site_id: site.id)

      view |> form("#pb-ai-form", %{"prompt" => "Make it blue"}) |> render_submit()

      refute_received {:asked, _prompt, _opts}
      assert flashes(view) =~ "does not use that assistant now"
    end
  end
end
