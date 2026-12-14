# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BuilderLive.AgentsTest do
  @moduledoc """
  People and agents on one page: the Assistant tab's switch, an agent's change landing in the
  editor of the person who turned agents on and its History row written for the person the agent
  acts as, the agent in the top bar, two people who opened the page apart seeing each other, and
  the line that tells one of them the other's draft moved.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.{AgentAccess, AgentDocument, HistoryEvent, Presence}

  require Ash.Query

  @agent %{shared: %{hub: %{client_name: "Claude Code"}}}

  setup do
    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          do: EditorSession.close(token)
    end)
  end

  defp agent(action, args, actor, tenant) do
    AgentDocument
    |> Ash.ActionInput.for_action(action, args, actor: actor, tenant: tenant, context: @agent)
    |> Ash.run_action()
  end

  defp open_assistant(view), do: render_click(view, "set_right_tab", %{"tab" => "assistant"})

  defp switch_on!(view) do
    open_assistant(view)
    view |> element("#pb-agents-switch") |> render_click()
    assert has_element?(view, ~s(#pb-agents-switch[aria-checked="true"]))
  end

  defp text_id(document, text),
    do: Enum.find_value(document.texts, &(String.trim(&1.text) == text && &1.node_id))

  describe "the switch in the Assistant tab" do
    test "is off at first, and turning it on and off is stored and said", %{
      conn: conn,
      page: page,
      site: site
    } do
      {:ok, view, _html} = open_builder(conn, page)
      open_assistant(view)

      assert has_element?(view, ~s(#pb-agents-switch[aria-checked="false"]))
      refute AgentAccess.on(:page, page.id, site.id)

      view |> element("#pb-agents-switch") |> render_click()

      assert has_element?(view, ~s(#pb-agents-switch[aria-checked="true"]))
      assert %AgentAccess{turned_on_by_id: by} = AgentAccess.on(:page, page.id, site.id)
      assert by == actor(view).id
      assert has_element?(view, "#pb-agents-none")

      view |> element("#pb-agents-switch") |> render_click()

      assert has_element?(view, ~s(#pb-agents-switch[aria-checked="false"]))
      refute AgentAccess.on(:page, page.id, site.id)
    end

    test "draws what a package adds on builder:agent:connect", %{conn: conn, page: page} do
      register_plugin(MishkaCmsBuilder.Test.Plugins.AgentConnectPlugin, "builder:agent:connect")

      {:ok, view, _html} = open_builder(conn, page)
      open_assistant(view)

      assert has_element?(view, "#pb-agents-connect", "https://hub.example/mcp")
    end
  end

  describe "the Connect an agent row" do
    setup %{site: site} do
      register_plugin(MishkaCmsBuilder.Test.Plugins.AgentConnectPlugin, "builder:agent:connect")

      site_admin =
        log_in(
          build_conn_for_host(),
          create_admin("site-#{System.unique_integer([:positive])}@example.com", site.id)
        )

      %{site_admin: site_admin}
    end

    for who <- [:master, :site_admin] do
      test "#{who}: the banner is closed at first, and its row opens and closes the details",
           context do
        {:ok, view, _html} = open_builder(conn_of(context, unquote(who)), context.page)
        open_assistant(view)

        assert actor(view).site_id == site_of(context, unquote(who))
        assert has_element?(view, ~s(#pb-agents[data-state="off"]))
        assert has_element?(view, ~s(#pb-agents-more[aria-expanded="false"]))
        assert has_element?(view, "#pb-agents-details[inert] #pb-agents-connect")
        assert has_element?(view, "#pb-agents-details[inert] #pb-agents-by")
        refute has_element?(view, "#pb-agents-details[data-open]")

        assert [
                 {"toggle_attr", %{"attr" => ["data-open", ""], "to" => "#pb-agents-details"}},
                 {"toggle_attr", %{"attr" => ["inert", ""], "to" => "#pb-agents-details"}},
                 {"toggle_attr", %{"attr" => ["aria-expanded", "true", "false"]}}
               ] = click_ops(view, "#pb-agents-more")

        close = click_ops(view, "#pb-agents-close")
        assert {"remove_attr", %{"attr" => "data-open", "to" => "#pb-agents-details"}} in close
        assert {"set_attr", %{"attr" => ["inert", ""], "to" => "#pb-agents-details"}} in close

        assert {"set_attr", %{"attr" => ["aria-expanded", "false"], "to" => "#pb-agents-more"}} in close
      end

      test "#{who}: the switch works from the banner and the details stay closed", context do
        {:ok, view, _html} = open_builder(conn_of(context, unquote(who)), context.page)
        open_assistant(view)

        view |> element("#pb-agents #pb-agents-switch") |> render_click()

        assert has_element?(view, ~s(#pb-agents[data-state="on"]))
        assert has_text?(view, "#pb-agents-status", "On")
        assert has_element?(view, "#pb-agents-details[inert]")
        assert has_text?(view, "#pb-agents-by", "Turned on by")
        assert AgentAccess.on(:page, context.page.id, context.site.id)

        view |> element("#pb-agents #pb-agents-switch") |> render_click()

        assert has_element?(view, ~s(#pb-agents[data-state="off"]))
        refute AgentAccess.on(:page, context.page.id, context.site.id)
      end

      test "#{who}: chips name every agent, the first picked, and a chip shows its full command",
           context do
        {:ok, view, _html} = open_builder(conn_of(context, unquote(who)), context.page)
        open_assistant(view)

        chips = "#pb-agents-connect [data-role=pb-connect-chip]"
        assert labels(view, chips) == ["Claude Code", "Codex"]
        assert has_element?(view, ~s(#{chips}[aria-checked="true"]), "Claude Code")
        assert has_element?(view, ~s([data-choice=codex][hidden]))

        commands = MishkaCmsBuilder.Test.Plugins.AgentConnectPlugin.commands()

        for {key, command} <- commands do
          ops = click_ops(view, ~s(#{chips}[id$="-chip-#{key}"]))
          assert {"remove_attr", %{"attr" => "hidden", "to" => to}} = List.last(ops)
          assert labels(view, to <> " [data-role=pb-connect-text]") == [command]
          assert copies(view, to) == [command]
        end

        assert has_text?(view, ~s([data-choice=claude_code]), "A browser opens on this site.")
        refute has_element?(view, "#pb-agents-connect", "Dropped")
      end

      test "#{who}: the address is shown whole, with Copy", context do
        {:ok, view, _html} = open_builder(conn_of(context, unquote(who)), context.page)
        open_assistant(view)

        assert has_element?(view, "#pb-agents-connect p", "Address")

        assert "https://hub.example/mcp" in labels(
                 view,
                 "#pb-agents-connect-1 [data-role=pb-connect-text]"
               )

        assert copies(view, "#pb-agents-connect-1") == ["https://hub.example/mcp"]
        refute has_element?(view, "#pb-agents-connect", "Broken")
      end
    end
  end

  defp conn_of(%{conn: conn}, :master), do: conn
  defp conn_of(%{site_admin: conn}, :site_admin), do: conn

  defp site_of(_context, :master), do: nil
  defp site_of(%{site: site}, :site_admin), do: site.id

  defp labels(view, selector) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(selector)
    |> Enum.map(&(&1 |> LazyHTML.text() |> String.trim()))
  end

  # What each Copy under `selector` hands the browser's `mishka:copy`.
  defp copies(view, selector) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(selector <> " [data-role=pb-connect-copy]")
    |> LazyHTML.attribute("phx-click")
    |> Enum.map(fn js ->
      js
      |> JSON.decode!()
      |> Enum.find_value(fn [name, args] -> name == "dispatch" && args["detail"]["text"] end)
    end)
  end

  describe "a person and an agent" do
    test "the agent's change lands in the open editor, the agent is in the top bar, and Undo takes it back",
         %{conn: conn, page: page, site: site} do
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)
      person = actor(view)
      token = token(view)

      :ok = EditorSession.subscribe(token)
      :ok = EditorSession.subscribe(Presence.record("page", page.id))

      {:ok, document} = agent(:read_document, %{source: :page, id: page.id}, person, site.id)

      ops = [
        %{"kind" => "set_text", "node_id" => text_id(document, "Contact Us"), "text" => "Hi"}
      ]

      assert {:ok, %{history_id: history_id}} =
               agent(
                 :apply_ops,
                 %{source: :page, id: page.id, label: "Greeting", ops: ops},
                 person,
                 site.id
               )

      assert {:ok, _uuid} = Ecto.UUID.cast(history_id)
      assert_receive {:builder_session, ^token, {:op_applied, :run}}
      assert editor_html(view) =~ "<h1>Hi</h1>"

      assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff", payload: %{joins: joins}}
      assert Enum.any?(Map.keys(joins), &String.starts_with?(&1, "agent:"))

      # The page has heard the diff once the test has: a render is answered after it.
      render(view)
      assert has_element?(view, ~s(#pb-avatars [data-agent="true"]))
      assert has_text?(view, "#pb-agents-connected [data-role=pb-agent]", "Claude Code, as")
      assert has_element?(view, ~s(#pb-agents[data-state="working"]))
      assert has_text?(view, "#pb-agents-status", "agent here now")

      render_click(view, "undo")
      assert editor_html(view) =~ "Contact Us"
    end

    test "its History row is the person's it acts as, though another person's editor writes it",
         %{conn: conn, page: page, site: site} do
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)
      admin = create_admin("acting.admin@example.com", site.id)
      args = %{source: :page, id: page.id}

      {:ok, document} = agent(:read_document, args, admin, site.id)

      ops = [
        %{"kind" => "set_text", "node_id" => text_id(document, "Contact Us"), "text" => "Hi"}
      ]

      assert {:ok, _applied} =
               agent(:apply_ops, Map.merge(args, %{label: "Greeting", ops: ops}), admin, site.id)

      render_async(view)

      assert [row] =
               HistoryEvent
               |> Ash.Query.filter(source_id == ^page.id and author_type == :agent)
               |> Ash.read!(authorize?: false)

      assert row.author_id == admin.id
      assert row.backend == "Claude Code"

      render_click(view, "open_sheet", %{"sheet" => "history"})
      render_async(view)

      assert has_text?(view, "#pb-sheet", "Claude Code, as acting.admin@example.com")
      refute has_text?(view, "#pb-sheet", "Claude Code for")
    end

    test "turned off from the editor, the agent's next call is refused", %{
      conn: conn,
      page: page,
      site: site
    } do
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)
      person = actor(view)

      assert {:ok, _document} =
               agent(:read_document, %{source: :page, id: page.id}, person, site.id)

      view |> element("#pb-agents-switch") |> render_click()

      assert {:error, %Ash.Error.Forbidden{} = refused} =
               agent(:read_document, %{source: :page, id: page.id}, person, site.id)

      assert Exception.message(refused) =~ "Agents are off for this page"
    end

    test "another editor open on the page redraws its switch when it moves", %{
      conn: conn,
      page: page,
      site: site
    } do
      {:ok, first, _html} = open_builder(conn, page)
      colleague = narrow_conn(site, ["admin:dashboard:runtime:page"])
      {:ok, second, _html} = open_builder(colleague, page)
      open_assistant(second)

      :ok = Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, AgentAccess.topic(page.id))
      switch_on!(first)
      assert_receive %Phoenix.Socket.Broadcast{payload: %Ash.Notifier.Notification{}}

      render(second)
      assert has_element?(second, ~s(#pb-agents-switch[aria-checked="true"]))
    end
  end

  for section <- [:layout, :error_page] do
    describe "#{section}: a person and an agent" do
      test "each sees the other's change in one session, and Undo takes the agent's step back",
           %{conn: conn, site: site} do
        record = section_record!(unquote(section), site)
        {:ok, view, _html} = live(conn, section_path(unquote(section), record))
        render_async(view)
        switch_on!(view)
        person = actor(view)
        token = token(view)
        :ok = EditorSession.subscribe(token)

        args = %{source: unquote(section), id: record.id}
        {:ok, document} = agent(:read_document, args, person, site.id)

        ops = [
          %{"kind" => "set_text", "node_id" => text_id(document, "Contact Us"), "text" => "Hi"}
        ]

        assert {:ok, %{history_id: history_id}} =
                 agent(
                   :apply_ops,
                   Map.merge(args, %{label: "Greeting", ops: ops}),
                   person,
                   site.id
                 )

        assert {:ok, _uuid} = Ecto.UUID.cast(history_id)
        assert_receive {:builder_session, ^token, {:op_applied, :run}}
        assert editor_html(view) =~ "<h1>Hi</h1>"

        render_click(view, "op", %{
          "kind" => "set_attr",
          "node_id" => node_with_tag(view, "h1").id,
          "name" => "class",
          "value" => "by-the-person"
        })

        {:ok, again} = agent(:read_document, args, person, site.id)
        assert again.heex =~ "by-the-person"

        render_click(view, "undo")
        render_click(view, "undo")
        assert editor_html(view) =~ "Contact Us"
      end
    end
  end

  describe "component: two people's editors and an agent" do
    test "both see the agent's change land unsaved, Undo takes it back, and a person's Publish saves it",
         %{
           conn: conn,
           site: site
         } do
      component = create_component!(site_id: site.id, template: ~s(<div><b>Card</b></div>))
      path = "/admin/dashboard/runtime/builder/component/#{component.id}"
      {:ok, first, _html} = live(conn, path)
      render_async(first)
      switch_on!(first)
      person = actor(first)
      token = token(first)
      :ok = EditorSession.subscribe(token)

      {:ok, second, _html} = live(conn, path <> "?session=#{token}")
      render_async(second)
      assert token(second) == token

      args = %{source: :component, id: component.id}
      {:ok, document} = agent(:read_document, args, person, site.id)

      ops = [
        %{
          "kind" => "set_text",
          "node_id" => text_id(document, "Card"),
          "text" => "Agent greeting"
        }
      ]

      assert {:ok, %{saved: false, note: note, history_id: history_id}} =
               agent(:apply_ops, Map.merge(args, %{label: "Greeting", ops: ops}), person, site.id)

      assert note =~ "Publish"
      assert_receive {:builder_session, ^token, {:op_applied, :run}}
      assert drawn(first) =~ "Agent greeting"
      assert drawn(second) =~ "Agent greeting"

      assert {:ok, %{saved: false}} =
               agent(:undo, Map.put(args, :history_id, history_id), person, site.id)

      refute drawn(first) =~ "Agent greeting"
      refute drawn(second) =~ "Agent greeting"
      assert drawn(first) =~ "Card"

      refute stored_template(component) =~ "Agent greeting"

      {:ok, again} = agent(:read_document, args, person, site.id)
      again_ops = [%{hd(ops) | "node_id" => text_id(again, "Card")}]

      assert {:ok, %{saved: false}} =
               agent(
                 :apply_ops,
                 Map.merge(args, %{label: "Greeting", ops: again_ops}),
                 person,
                 site.id
               )

      refute stored_template(component) =~ "Agent greeting"
      publish!(first)
      assert stored_template(component) =~ "Agent greeting"
    end
  end

  # WHAT THE PAGE ITSELF HOLDS, once it has answered every message before this call: the tree its
  # own editor assign carries, not the session's.
  defp drawn(view) do
    render(view)

    view
    |> live_assigns()
    |> Map.fetch!(:editor)
    |> Map.fetch!(:tree)
    |> MishkaCmsCore.Runtime.Authoring.Tree.Serializer.serialize()
  end

  defp stored_template(component),
    do:
      Ash.get!(MishkaCmsCore.Runtime.Component, component.id,
        action: :master_get,
        authorize?: false
      ).template

  defp section_record!(:layout, site),
    do:
      create_layout!(
        site_id: site.id,
        template: ~s(<main><h1>Contact Us</h1><div>{@inner_content}</div></main>)
      )

  defp section_record!(:error_page, site),
    do:
      create_error_page!(
        site_id: site.id,
        error_pages: [%{"status" => 404, "template" => @template, "layout" => %{}}]
      )

  defp section_path(:layout, record), do: "/admin/dashboard/runtime/builder/layout/#{record.id}"

  defp section_path(:error_page, record),
    do: "/admin/dashboard/runtime/builder/error-page/#{record.id}"

  describe "two people on the same page" do
    setup %{conn: conn, page: page, site: site} do
      :ok = EditorSession.subscribe(Presence.record("page", page.id))
      {:ok, first, _html} = open_builder(conn, page)
      assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff"}

      colleague = create_admin("colleague.two@example.com", site.id)
      {:ok, second, _html} = open_builder(log_in(build_conn_for_host(), colleague), page)
      assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff"}

      render(first)
      render(second)
      %{first: first, second: second}
    end

    test "opened apart, they are two sessions and see each other", %{
      first: first,
      second: second
    } do
      refute token(first) == token(second)
      assert "CT" in avatars(first)
      assert length(avatars(second)) == 2
    end

    test "the second is told when the first one's draft changes, and joins that session", %{
      first: first,
      second: second,
      page: page
    } do
      refute has_element?(second, "#pb-elsewhere-bar")

      draft_id = autosave!(first)
      render(second)

      assert has_element?(second, "#pb-elsewhere-bar")
      refute has_element?(first, "#pb-elsewhere-bar")

      second |> element("#pb-elsewhere-join") |> render_click()

      assert_redirect(
        second,
        "/admin/dashboard/runtime/builder/page/#{page.id}?session=#{token(first)}"
      )

      assert {:ok, _uuid} = Ecto.UUID.cast(draft_id)
    end

    test "the line goes when dismissed", %{first: first, second: second} do
      autosave!(first)
      render(second)

      second |> element("#pb-elsewhere-dismiss") |> render_click()
      refute has_element?(second, "#pb-elsewhere-bar")
    end
  end
end
