# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindAgentsTest do
  @moduledoc """
  People and an agent on an editor kind's record (`MishkaCmsBuilder.AgentKindDocument`), on a
  `:shared` kind and a `:single` one: the Assistant tab's switch, an agent's change landing in the
  editor everyone has open and a person's in what the agent reads, Undo taking the agent's step
  back, and the agent watching a hold it never takes.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.{AgentAccess, AgentKindDocument, DocumentSession, Hold, Presence}
  alias MishkaCmsBuilder.Test.{AgentKind, HeldKind}
  alias MishkaCmsBuilder.Test.Plugins.AgentGuide

  @agent %{shared: %{hub: %{client_name: "Claude Code", group: "content"}}}

  setup do
    register_plugin(AgentKind.Plugin, "builder:kinds")
    register_plugin(HeldKind.Plugin, "builder:kinds")

    id = "flow-#{System.unique_integer([:positive])}"

    on_exit(fn ->
      AgentKind.Document.forget(id)
      HeldKind.Document.forget(id)

      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    %{id: id}
  end

  defp path(kind, id), do: "/admin/dashboard/runtime/builder/#{kind}/#{id}"

  defp agent(action, args, actor, tenant) do
    AgentKindDocument
    |> Ash.ActionInput.for_action(action, args, actor: actor, tenant: tenant, context: @agent)
    |> Ash.run_action()
  end

  # THE SESSION A PERSON'S EDITOR WRITES, as stored: the one everyone with the record open follows.
  defp stored(kind, id, person) do
    {:ok, session} = DocumentSession.resume(kind, id, person.id)
    session
  end

  defp label(%DocumentSession{document: document}, id),
    do: document |> MishkaCmsBuilder.Graph.get(id) |> Map.fetch!(:label)

  defp ids(view, selector) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query(selector)
    |> LazyHTML.attribute("id")
  end

  defp shows?(view, text), do: has_text?(view, "#pb-kind-center", text)

  defp switch_on!(view) do
    render_click(view, "set_rail_tab", %{"tab" => "assistant"})
    view |> element("#pb-agents-switch") |> render_click()
    assert has_element?(view, ~s(#pb-agents-switch[aria-checked="true"]))
  end

  defp rename(kind, id, label),
    do: %{
      kind: kind,
      id: id,
      label: "Rename",
      ops: [%{"kind" => "rename", "id" => "fetch", "label" => label}]
    }

  describe "a master on another site's record" do
    test "the switch is stored on the record's site and the connect entries are that site's",
         %{conn: conn, id: id} do
      register_plugin(MishkaCmsBuilder.Test.Plugins.AgentConnectPlugin, "builder:agent:connect")
      store = create_site!(host: "store#{System.unique_integer([:positive])}.test")
      AgentKind.Document.put_site(id, store.id)

      {:ok, view, _html} = live(conn, path("test.agent", id))
      render_click(view, "set_rail_tab", %{"tab" => "assistant"})
      assert has_element?(view, "#pb-agents-connect", store.id)

      view |> element("#pb-agents-switch") |> render_click()

      assert has_element?(view, ~s(#pb-agents-switch[aria-checked="true"]))
      assert %AgentAccess{site_id: site_id} = AgentAccess.on({:kind, "test.agent"}, id, nil)
      assert site_id == store.id
      assert has_element?(view, "#pb-agents-connect", store.id)
    end
  end

  describe "the Connect an agent row on a kind's record" do
    for who <- [:master, :site_admin] do
      test "#{who}: closed at first, with a chip per agent and the address whole",
           %{conn: conn, site: site, id: id} do
        register_plugin(MishkaCmsBuilder.Test.Plugins.AgentConnectPlugin, "builder:agent:connect")
        AgentKind.Document.put_site(id, site.id)

        conn =
          case unquote(who) do
            :master -> conn
            :site_admin -> narrow_conn(site, ["*"])
          end

        {:ok, view, _html} = live(conn, path("test.agent", id))
        render_click(view, "set_rail_tab", %{"tab" => "assistant"})

        assert has_element?(view, ~s(#pb-agents-more[aria-expanded="false"]))
        assert has_element?(view, "#pb-agents-details[inert] #pb-agents-connect")

        assert has_element?(
                 view,
                 ~s([data-role=pb-connect-chip][aria-checked="true"]),
                 "Claude Code"
               )

        assert has_element?(view, ~s([data-role=pb-connect-chip][aria-checked="false"]), "Codex")

        for command <- Map.values(MishkaCmsBuilder.Test.Plugins.AgentConnectPlugin.commands()) do
          assert has_text?(
                   view,
                   "[data-role=pb-connect-choice] [data-role=pb-connect-text]",
                   String.replace(command, ~r/\s+/, " ")
                 )
        end

        assert has_element?(view, "[data-role=pb-connect-text]", "https://hub.example/mcp")
        assert has_element?(view, "#pb-agents-connect", site.id)
      end
    end
  end

  describe "the Connect an agent dialog on a kind's record" do
    setup %{site: site, id: id} do
      AgentGuide.put(test: self(), cards: [%{id: "card-1", title: "Run workflows.apply"}])
      on_exit(&AgentGuide.forget/0)

      Enum.each(AgentGuide.plugins(), fn {module, event} -> register_plugin(module, event) end)
      AgentKind.Document.put_site(id, site.id)
      :ok
    end

    for who <- [:master, :site_admin] do
      test "#{who}: opens on the first switch, makes a key, and answers a card in place",
           %{conn: conn, site: site, id: id} do
        conn =
          case unquote(who) do
            :master -> conn
            :site_admin -> narrow_conn(site, ["*"])
          end

        {:ok, view, _html} = live(conn, path("test.agent", id))
        switch_on!(view)

        assert %AgentAccess{turned_on_by_id: person} =
                 AgentAccess.on({:kind, "test.agent"}, id, nil)

        assert has_element?(view, ~s(#pb-connect[data-step="2"]))
        render_click(view, "agent_connect", %{"do" => "step", "to" => "3"})
        view |> element("#pb-connect-way-key") |> render_click()
        view |> element("#pb-connect-make-key") |> render_click()

        assert_receive {:agent_key, ^person, "claude_code"}
        assert has_text?(view, "#pb-connect-key-token", "mhub_test_claude_code")

        assert_receive {:agent_cards, ^id}
        view |> element("#pb-agent-card-approve-card-1") |> render_click()

        assert_receive {:agent_answer, %{card_id: "card-1", answer: :approve, context: %{}}}
        assert has_element?(view, ~s(#pb-agent-card-card-1[data-state="answered"]))
        send(view.pid, {:agent_card_settled, "card-1"})
        refute has_element?(view, "#pb-agent-card-card-1")
      end
    end

    test "a card broadcast on the guide's topic is read in the kind's editor", %{
      conn: conn,
      site: site,
      id: id
    } do
      {:ok, view, _html} = live(conn, path("test.agent", id))
      switch_on!(view)
      assert_receive {:agent_cards, ^id}

      AgentGuide.put(cards: [%{id: "card-2", title: "Another"}])

      send(view.pid, %Phoenix.Socket.Broadcast{
        topic: AgentGuide.topic(:cards, site.id),
        event: "changed",
        payload: %Ash.Notifier.Notification{data: %{id: "card-2"}}
      })

      render(view)
      assert has_element?(view, "#pb-agent-card-card-2")
      refute has_element?(view, "#pb-agent-card-card-1")
    end
  end

  for kind <- ["test.agent", "test.held"] do
    describe "#{kind}: the Assistant tab's switch" do
      test "is off at first; turned on it is stored, says who, and is turned off again", %{
        conn: conn,
        site: site,
        id: id
      } do
        {:ok, view, _html} = live(conn, path(unquote(kind), id))
        render_click(view, "set_rail_tab", %{"tab" => "assistant"})

        assert has_element?(view, ~s(#pb-agents-switch[aria-checked="false"]))
        refute AgentAccess.on({:kind, unquote(kind)}, id, site.id)

        view |> element("#pb-agents-switch") |> render_click()

        assert has_element?(view, ~s(#pb-agents-switch[aria-checked="true"]))
        assert %AgentAccess{turned_on_by_id: by} = AgentAccess.on({:kind, unquote(kind)}, id, nil)
        assert by == actor(view).id
        assert has_element?(view, "#pb-agents-none")

        view |> element("#pb-agents-switch") |> render_click()
        refute AgentAccess.on({:kind, unquote(kind)}, id, nil)
      end

      test "while it is off the agent is refused, and nothing changes", %{
        conn: conn,
        site: site,
        id: id
      } do
        {:ok, view, _html} = live(conn, path(unquote(kind), id))

        assert {:error, %Ash.Error.Forbidden{} = refused} =
                 agent(:apply_ops, rename(unquote(kind), id, "Fetch it"), actor(view), site.id)

        assert Exception.message(refused) =~ "Agents are off for this document"
        assert label(stored(unquote(kind), id, actor(view)), "fetch") == "Fetch the order"
        refute shows?(view, "Fetch it")
      end
    end

    describe "#{kind}: a person and an agent" do
      test "each sees the other's change, the agent is in the top bar, and Undo takes its step back",
           %{conn: conn, site: site, id: id} do
        {:ok, view, _html} = live(conn, path(unquote(kind), id))
        switch_on!(view)
        person = actor(view)
        token = stored(unquote(kind), id, person).token

        :ok = DocumentSession.subscribe(token)
        :ok = EditorSession.subscribe("#{unquote(kind)}:#{id}")

        assert {:ok, %{step_id: step_id}} =
                 agent(:apply_ops, rename(unquote(kind), id, "Fetch it"), person, site.id)

        assert_receive {:builder_session, ^token, {:op_applied, :run}}
        assert [%{id: ^step_id, agent: "Claude Code"}] = stored(unquote(kind), id, person).past
        assert shows?(view, "Fetch it")

        assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff", payload: %{joins: joins}}
        assert Enum.any?(Map.keys(joins), &String.starts_with?(&1, "agent:"))
        render(view)
        assert has_text?(view, "#pb-agents-connected [data-role=pb-agent]", "Claude Code, as")

        render_hook(view, "tree_rename", %{"type" => "node", "id" => "save", "value" => "Keep it"})

        assert {:ok, %{document: document}} =
                 agent(:read_kind, %{kind: unquote(kind), id: id}, person, site.id)

        assert Enum.find_value(document.nodes, &(&1.id == "save" && &1.label)) == "Keep it"

        render_click(view, "undo")
        render_click(view, "undo")
        assert shows?(view, "Fetch the order")
        refute shows?(view, "Fetch it")
        assert label(stored(unquote(kind), id, person), "fetch") == "Fetch the order"
      end

      test "the activity line names the agent, its MCP and its change, and opens History", %{
        conn: conn,
        site: site,
        id: id
      } do
        {:ok, view, _html} = live(conn, path(unquote(kind), id))
        switch_on!(view)
        person = actor(view)
        key = "#{unquote(kind)}:#{id}"
        agent_id = "agent:#{person.id}:Claude Code"
        :ok = EditorSession.subscribe(key)

        {:ok, _applied} =
          agent(:apply_ops, rename(unquote(kind), id, "Fetch it"), person, site.id)

        assert_receive %Phoenix.Socket.Broadcast{
          event: "presence_diff",
          payload: %{joins: %{^agent_id => %{metas: [%{last: %{label: "Rename"}} | _older]}}}
        }

        row = "#pb-agents-activity [data-kind=agent][data-state=working]"
        assert has_text?(view, row <> " [data-role=pb-activity-agent]", "Claude Code")
        assert has_text?(view, row <> " [data-role=pb-activity-via]", "content")
        assert has_text?(view, row <> " [data-role=pb-activity-label]", "Rename")
        assert has_element?(view, ~s(#pb-avatars [data-working="true"]))

        view |> element(row <> " [id^=pb-activity-open-]") |> render_click()
        view |> element("[id^=pb-activity-history-]") |> render_click()
        assert has_text?(view, "[id$=-history-1]", "Claude Code, as you")
      end

      test "a Recent line marks its own step in History, also on a page opened later", %{
        conn: conn,
        site: site,
        id: id
      } do
        {:ok, view, _html} = live(conn, path(unquote(kind), id))
        switch_on!(view)
        person = actor(view)
        agent_id = "agent:#{person.id}:Claude Code"
        :ok = EditorSession.subscribe("#{unquote(kind)}:#{id}")

        for name <- ["Fetch it", "Fetch it all"] do
          {:ok, %{step_id: step_id}} =
            agent(:apply_ops, rename(unquote(kind), id, name), person, site.id)

          assert_receive %Phoenix.Socket.Broadcast{
            event: "presence_diff",
            payload: %{joins: %{^agent_id => %{metas: [%{last: %{entry: ^step_id}} | _older]}}}
          }

          # The page draws one change before the next is made.
          render(view)
        end

        {:ok, later, _html} = live(conn, path(unquote(kind), id))
        render_click(later, "set_rail_tab", %{"tab" => "assistant"})

        for page <- [view, later] do
          assert [newer, older] = ids(page, "[data-role=pb-activity-recent]")

          for {line, index} <- [{older, "1"}, {newer, "2"}] do
            page |> element("#" <> line) |> render_click()
            assert ["pb-kind-sheet-history-" <> ^index] = ids(page, "[data-marked]")
            render_click(page, "close_sheet")
          end

          render_click(page, "open_sheet", %{"tab" => "history"})
          assert ids(page, "[data-marked]") == []
        end
      end

      test "the History sheet names the agent as the person it works for", %{
        conn: conn,
        site: site,
        id: id
      } do
        {:ok, view, _html} = live(conn, path(unquote(kind), id))
        switch_on!(view)
        token = stored(unquote(kind), id, actor(view)).token
        :ok = DocumentSession.subscribe(token)

        {:ok, _applied} =
          agent(:apply_ops, rename(unquote(kind), id, "Fetch it"), actor(view), site.id)

        assert_receive {:builder_session, ^token, {:op_applied, :run}}

        render_click(view, "open_sheet", %{"tab" => "history"})
        assert has_text?(view, "[id$=-history-1]", "Claude Code, as you")
      end

      test "an agent's HEEx is held to the core's rule, and the editor keeps what it had", %{
        conn: conn,
        site: site,
        id: id
      } do
        {:ok, view, _html} = live(conn, path(unquote(kind), id))
        switch_on!(view)

        ops = [
          %{
            "kind" => "set_data",
            "id" => "mail",
            "path" => ["template"],
            "value" => ~S|<p>{System.cmd("id", [])}</p>|
          }
        ]

        answer =
          agent(
            :apply_ops,
            %{kind: unquote(kind), id: id, label: "Code", ops: ops},
            actor(view),
            site.id
          )

        case unquote(kind) do
          "test.agent" ->
            assert {:error, error} = answer
            assert Exception.message(error) =~ "System.cmd"
            assert stored(unquote(kind), id, actor(view)).past == []

          "test.held" ->
            assert {:ok, _applied} = answer
        end
      end
    end
  end

  describe "a :single kind held by a person" do
    test "the agent works in the holder's session, the watcher follows, and the hold stays the holder's",
         %{conn: conn, site: site, id: id} do
      :ok = Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, Hold.topic("test.held", id))
      :ok = EditorSession.subscribe(Presence.record("test.held", id))

      {:ok, holder, _html} = live(conn, path("test.held", id))
      assert_receive {:builder_hold, %{reason: :claimed}}
      assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff"}

      {:ok, watcher, _html} =
        live(narrow_conn(site, ["admin:dashboard:runtime:page"]), path("test.held", id))

      assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff"}

      switch_on!(holder)
      {holder_pid, %{token: token}} = Hold.holder("test.held", id)
      :ok = DocumentSession.subscribe(token)

      assert {:ok, %{step_id: step_id}} =
               agent(:apply_ops, rename("test.held", id, "Fetch it"), actor(watcher), site.id)

      assert_receive {:builder_session, ^token, {:op_applied, :run}}
      assert shows?(holder, "Fetch it")
      assert shows?(watcher, "Fetch it")
      assert {^holder_pid, %{token: ^token}} = Hold.holder("test.held", id)

      assert {:ok, %{past: [%{id: ^step_id, agent: "Claude Code"}]}} =
               DocumentSession.fetch(token)

      render_click(holder, "undo")
      assert_receive {:builder_session, ^token, {:history, :undo}}
      assert shows?(holder, "Fetch the order")
      assert shows?(watcher, "Fetch the order")
      refute shows?(watcher, "Fetch it")
    end
  end
end
