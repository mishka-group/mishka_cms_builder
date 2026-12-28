# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BuilderLive.AgentActivityTest do
  @moduledoc """
  The agents banner's activity line: each agent here named with the MCP it came through and its
  last change, working while it changes and idle after its settle message, two rows and then
  "+N", a person by the part they have selected, and a site user never reading the name of an
  agent whose person they may not see.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.{AgentDocument, AgentPresence, Presence}
  alias MishkaCmsBuilder.Test.Plugins.AgentGuide
  alias MishkaCmsBuilderWeb.Live.PageAgents

  setup do
    on_exit(fn ->
      AgentGuide.forget()

      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          do: EditorSession.close(token)
    end)
  end

  defp hub(name, group, app, client_id),
    do: %{
      shared: %{
        hub: %{client_name: name, group: group, client_app: app, client_id: client_id}
      }
    }

  defp agent(action, args, actor, tenant, context) do
    AgentDocument
    |> Ash.ActionInput.for_action(action, args, actor: actor, tenant: tenant, context: context)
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

  # One change by the agent `name` through the MCP `group`, then the presence diff that carries
  # it: the page has heard that diff once the test has, so a render after it draws the change.
  defp change!(page, person, site, agent, label)

  defp change!(page, person, site, {name, group}, label),
    do: change!(page, person, site, {name, group, nil, nil}, label)

  defp change!(page, person, site, {name, group, app, client_id}, label) do
    context = hub(name, group, app, client_id)

    {:ok, document} =
      agent(:read_document, %{source: :page, id: page.id}, person, site.id, context)

    {node_id, text} =
      Enum.find_value([{"Contact Us", "Hi"}, {"Hi", "Hello"}, {"Hello", "Hi"}], fn {was, now} ->
        (id = text_id(document, was)) && {id, now}
      end)

    ops = [%{"kind" => "set_text", "node_id" => node_id, "text" => text}]
    args = %{source: :page, id: page.id, label: label, ops: ops}

    assert {:ok, %{history_id: _id}} = agent(:apply_ops, args, person, site.id, context)
    id = "agent:#{person.id}:#{name}"

    assert_receive %Phoenix.Socket.Broadcast{
      event: "presence_diff",
      payload: %{joins: %{^id => %{metas: [%{last: %{label: ^label}} | _older]}}}
    }
  end

  # The agent's key taken away, so the next page's Recent is read from History alone.
  defp gone!(client_id) do
    AgentPresence.forget_client(client_id)

    assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff", payload: %{leaves: leaves}}
                   when map_size(leaves) == 1
  end

  defp agent_rows(page), do: page |> history_rows() |> Enum.filter(&(&1.author_type == :agent))

  defp rows(view, selector \\ "[data-role=pb-activity]") do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#pb-agents-activity " <> selector)
    |> Enum.map(&(&1 |> LazyHTML.text() |> String.split() |> Enum.join(" ")))
  end

  defp scoped(view, selector), do: view |> element(selector) |> render()

  describe "an agent's change" do
    setup %{conn: conn, page: page} do
      :ok = EditorSession.subscribe(Presence.record("page", page.id))
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)
      %{view: view, person: actor(view)}
    end

    test "shows the line with the agent's name, its MCP and what it did, working now", %{
      view: view,
      person: person,
      page: page,
      site: site
    } do
      refute has_element?(view, "#pb-agents-activity")

      change!(page, person, site, {"Claude Code", "content"}, "Add hero")
      render(view)

      row = ~s(#pb-agents-activity [data-role=pb-activity][data-kind=agent][data-state=working])
      assert has_text?(view, row <> " [data-role=pb-activity-agent]", "Claude Code")
      assert has_text?(view, row <> " [data-role=pb-activity-via]", "content")
      assert has_text?(view, row <> " [data-role=pb-activity-label]", "Add hero")
      assert has_text?(view, row <> " [data-role=pb-activity-when]", "now")
      assert has_element?(view, row <> " [data-role=pb-activity-pulse]")
      assert has_element?(view, ~s(#pb-avatars [data-agent="true"][data-working="true"]))
    end

    test "pressing an agent's row opens History", %{
      view: view,
      person: person,
      page: page,
      site: site
    } do
      change!(page, person, site, {"Claude Code", "content"}, "Add hero")

      view
      |> element("#pb-agents-activity [data-kind=agent] [id^=pb-activity-open-]")
      |> render_click()

      view |> element("[id^=pb-activity-history-]") |> render_click()
      settled(view)

      assert has_text?(view, "#pb-sheet", "Add hero")
    end

    test "goes idle after its settle message, and keeps what it did with how long ago", %{
      view: view,
      person: person,
      page: page,
      site: site
    } do
      change!(page, person, site, {"Claude Code", "content"}, "Add hero")
      render(view)

      [%{id: id, last: %{at: at}}] =
        "page" |> Presence.record(page.id) |> Presence.editors() |> Presence.agents()

      send(view.pid, {:agent_activity, {:settle, id, at}})

      row = "#pb-agents-activity [data-kind=agent]"
      assert has_element?(view, row <> "[data-state=idle]")
      assert has_text?(view, row <> " [data-role=pb-activity-label]", "Add hero")
      refute has_text?(view, row <> " [data-role=pb-activity-when]", "now")
      refute has_element?(view, row <> " [data-role=pb-activity-pulse]")
      refute has_element?(view, ~s(#pb-avatars [data-working="true"]))
    end

    test "a settle message for an older change leaves a newer one working", %{
      view: view,
      person: person,
      page: page,
      site: site
    } do
      change!(page, person, site, {"Claude Code", "content"}, "Add hero")
      render(view)
      [%{id: id}] = "page" |> Presence.record(page.id) |> Presence.editors() |> Presence.agents()

      send(view.pid, {:agent_activity, {:settle, id, ~U[2026-01-01 00:00:00Z]}})

      assert has_element?(view, "#pb-agents-activity [data-kind=agent][data-state=working]")
    end

    test "two agents stack, and a third is counted as +1", %{
      view: view,
      person: person,
      page: page,
      site: site
    } do
      change!(page, person, site, {"Claude Code", "content"}, "Add hero")
      change!(page, person, site, {"Codex", "design"}, "Tighten spacing")
      render(view)

      assert [first, second] = rows(view)
      assert first =~ "Codex" and first =~ "design" and first =~ "Tighten spacing"
      assert second =~ "Claude Code" and second =~ "content" and second =~ "Add hero"
      refute has_element?(view, "#pb-activity-more")

      change!(page, person, site, {"Cursor", "content"}, "Add footer")
      render(view)

      assert [_first, _second, _third] = rows(view)
      assert hd(rows(view)) =~ "Cursor"
      assert [_hidden] = rows(view, "#pb-activity-rest[inert] [data-role=pb-activity]")
      assert has_text?(view, "#pb-activity-more", "+1 more")
      assert has_text?(view, "#pb-activity-more", "Show less")

      assert has_element?(
               view,
               ~s(#pb-activity-more[aria-expanded="false"][aria-controls="pb-activity-rest"])
             )
    end
  end

  describe "a person's activity" do
    test "the other person sees which part each one has selected", %{
      conn: conn,
      page: page,
      site: site
    } do
      :ok = EditorSession.subscribe(Presence.record("page", page.id))
      {:ok, first, _html} = open_builder(conn, page)
      open_assistant(first)

      colleague = create_admin("colleague.two@example.com", site.id)
      {:ok, second, _html} = open_builder(log_in(build_conn_for_host(), colleague), page)
      assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff"}

      render_click(second, "select", %{"id" => node_with_tag(second, "h1").id})

      id = colleague.id

      assert_receive %Phoenix.Socket.Broadcast{
        event: "presence_diff",
        payload: %{joins: %{^id => %{metas: [%{on: "<h1>"} | _older]}}}
      }

      assert [line] = rows(first, "[data-kind=person]")
      assert line =~ "colleague.two@example.com"
      assert line =~ "<h1>"
    end
  end

  describe "another person's agent" do
    test "a site user reads a master's agent as Agent, with no MCP", %{
      conn: conn,
      page: page,
      site: site
    } do
      :ok = EditorSession.subscribe(Presence.record("page", page.id))
      {:ok, master_view, _html} = open_builder(conn, page)
      switch_on!(master_view)
      master = actor(master_view)

      site_admin = create_admin("site.reader@example.com", site.id)
      {:ok, view, _html} = open_builder(log_in(build_conn_for_host(), site_admin), page)
      open_assistant(view)

      change!(page, master, site, {"Secret Key Name", "secret-mcp"}, "Add hero")
      render(view)
      html = scoped(view, "#pb-agents") <> scoped(view, "#pb-avatars")

      assert has_text?(view, "#pb-agents-activity [data-role=pb-activity-agent]", "Agent")
      refute has_element?(view, "#pb-agents-activity [data-role=pb-activity-via]")
      refute html =~ "Secret Key Name"
      refute html =~ "secret-mcp"
      assert scoped(master_view, "#pb-agents-activity") =~ "Secret Key Name"
    end

    test "a site user never reads the name or MCP of another site's person's agent", %{
      site: site
    } do
      other = create_site!()
      stranger = create_admin("stranger@example.com", other.id)
      reader = create_admin("reader@example.com", site.id)
      key = "page:#{Ecto.UUID.generate()}"
      :ok = EditorSession.subscribe(key)

      AgentPresence.did(key, "Their Agent", stranger, "their-mcp", "Add hero")
      assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff"}

      assert [%{agent: "Agent", via: nil, shown?: false, name: name, last: %{label: "Add hero"}}] =
               Presence.others(key, reader)

      refute name =~ "Their Agent"

      assert [%{agent: "Their Agent", via: "their-mcp"}] =
               Presence.others(key, %{reader | site_id: nil, id: Ecto.UUID.generate()})
    end
  end

  test "an entry the last answer named is named again without reading an account", %{
    site: site
  } do
    person = create_admin("named.once@example.com", site.id)
    key = "page:#{Ecto.UUID.generate()}"
    :ok = EditorSession.subscribe(key)
    AgentPresence.did(key, "Claude Code", person, "content", "Add hero")
    assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff"}

    [known] = Presence.others(key, %{person | id: Ecto.UUID.generate()})
    renamed = %{known | name: "kept from before"}

    assert [%{name: "kept from before", last: %{label: "Add hero"}}] =
             Presence.others(key, %{person | id: Ecto.UUID.generate()}, [renamed])
  end

  describe "the live rows" do
    setup %{conn: conn, page: page} do
      :ok = EditorSession.subscribe(Presence.record("page", page.id))
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)
      %{view: view, person: actor(view)}
    end

    test "say the app first, the key's name after it, then what it does, working", %{
      view: view,
      person: person,
      page: page,
      site: site
    } do
      client_id = Ecto.UUID.generate()
      key = {"claude-code-builder-8e86", "content", "Claude Code", client_id}
      change!(page, person, site, key, "Add hero")
      render(view)

      row = "#pb-agents-activity [data-kind=agent][data-state=working]"
      assert has_text?(view, row <> " [data-role=pb-activity-agent]", "Claude Code")
      assert has_text?(view, row <> " [data-role=pb-activity-key]", "claude-code-builder-8e86")
      assert has_text?(view, row <> " [data-role=pb-activity-working]", "working…")
      assert has_element?(view, row <> " [data-role=pb-activity-pulse]")

      [%{id: id, last: %{at: at}}] =
        "page" |> Presence.record(page.id) |> Presence.editors() |> Presence.agents()

      send(view.pid, {:agent_activity, {:settle, id, at}})
      refute has_element?(view, "[data-role=pb-activity-working]")
      refute has_element?(view, "[data-role=pb-activity-pulse]")
    end

    test "fold away after a minute with nothing new, and the change waits under Earlier", %{
      view: view,
      person: person,
      page: page,
      site: site
    } do
      change!(page, person, site, {"Claude Code", "content"}, "Add hero")
      render(view)
      assert has_element?(view, "#pb-agents-activity [data-kind=agent][phx-remove]")
      assert has_text?(view, "#pb-activity-recent-more", "Recent")

      [%{id: id} = agent] =
        "page" |> Presence.record(page.id) |> Presence.editors() |> Presence.agents()

      at = Enum.max([agent.busy_at, agent.last.at], DateTime)
      send(view.pid, {:agent_activity, {:expire, id, ~U[2026-01-01 00:00:00Z]}})
      assert has_element?(view, "#pb-agents-activity [data-kind=agent]")

      send(view.pid, {:agent_activity, {:expire, id, at}})
      refute has_element?(view, "#pb-agents-activity [data-kind=agent]")
      assert has_text?(view, "#pb-agents-status", "1 agent here now")

      assert has_text?(view, "#pb-activity-recent-more", "Earlier")
      assert has_text?(view, "#pb-activity-recent-more", "Show less")

      assert has_element?(
               view,
               ~s(#pb-activity-recent-more[aria-expanded="false"][aria-controls="pb-activity-recent"])
             )

      assert has_element?(view, "#pb-activity-recent[inert]")
      assert [line] = rows(view, "[data-role=pb-activity-recent]")
      assert line =~ "Claude Code" and line =~ "content" and line =~ "Add hero"
      assert PageAgents.live_for() == 60_000
    end

    test "a change's Recent line opens History on its own entry", %{
      view: view,
      person: person,
      page: page,
      site: site
    } do
      change!(page, person, site, {"Claude Code", "content"}, "Add hero")
      render(view)

      [%{last: %{entry: entry}}] =
        "page" |> Presence.record(page.id) |> Presence.editors() |> Presence.agents()

      assert [%{id: ^entry}] = agent_rows(page)

      view |> element("[data-role=pb-activity-recent]", "Add hero") |> render_click()
      settled(view)

      assert has_element?(view, "#pb-history-entry")
      assert has_text?(view, "#pb-sheet", "Add hero")
    end

    test "a revoked key's agent goes at once", %{
      view: view,
      person: person,
      page: page,
      site: site
    } do
      client_id = Ecto.UUID.generate()
      change!(page, person, site, {"key-one", "content", "Claude Code", client_id}, "Add hero")
      render(view)
      assert has_element?(view, "#pb-agents-activity [data-kind=agent]")

      AgentPresence.forget_client(client_id)

      assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff", payload: %{leaves: leaves}}
                     when map_size(leaves) == 1

      refute has_element?(view, "#pb-agents-activity [data-kind=agent]")
      refute has_text?(view, "#pb-agents-status", "agent here now")
    end

    test "pressing a row opens its details, and pressing it again closes them", %{
      view: view,
      person: person,
      page: page,
      site: site
    } do
      AgentGuide.put(test: self())
      register_plugin(AgentGuide.About, "builder:agent:about")
      client_id = Ecto.UUID.generate()
      change!(page, person, site, {"key-one", "content", "Claude Code", client_id}, "Add hero")
      render(view)

      open = "#pb-agents-activity [id^=pb-activity-open-]"
      refute render(view) =~ "agent:#{person.id}"
      view |> element(open) |> render_click()
      assert_receive {:agent_about, %{client_id: ^client_id, name: "key-one", app: "Claude Code"}}

      about = "[id^=pb-activity-about-][role=dialog]"
      assert has_text?(view, about, "Key key-one")
      assert has_text?(view, about <> " [data-role=pb-activity-about-mcp]", "Content")
      assert has_text?(view, about, "https://site.test/mcp/content")
      assert has_text?(view, about <> " [data-role=pb-activity-about-calls]", "7 calls")
      assert has_text?(view, about, "Add hero")

      assert has_element?(
               view,
               ~s([id^=pb-activity-hub-][target="_blank"][aria-label="Open on the hub"][href="/admin/hub/clients/#{client_id}"])
             )

      wrapper = "#pb-agents-activity [data-kind=agent]"
      assert has_element?(view, wrapper <> "[phx-click-away][phx-window-keydown][phx-key=Escape]")
      assert has_element?(view, open <> ~s([aria-expanded="true"]))

      view |> element(open) |> render_click()
      refute has_element?(view, about)
      refute has_element?(view, wrapper <> "[phx-click-away]")
    end

    test "with no package the details say what presence knows", %{
      view: view,
      person: person,
      page: page,
      site: site
    } do
      change!(page, person, site, {"Claude Code", "content"}, "Add hero")
      view |> element("#pb-agents-activity [id^=pb-activity-open-]") |> render_click()

      about = "[id^=pb-activity-about-][role=dialog]"
      assert has_text?(view, about <> " [data-role=pb-activity-about-mcp]", "content")
      assert has_text?(view, about, "Claude Code")
      refute has_element?(view, "[id^=pb-activity-hub-]")
      refute has_element?(view, "[data-role=pb-activity-about-calls]")

      render_click(view, "agent_about", %{"do" => "close"})
      refute has_element?(view, about)
    end
  end

  describe "on a reload" do
    test "an agent idle for over a minute shows no live row, and History fills Recent", %{
      conn: conn,
      page: page,
      site: site
    } do
      :ok = EditorSession.subscribe(Presence.record("page", page.id))
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)
      person = actor(view)
      change!(page, person, site, {"Claude Code", "content"}, "Add hero")

      old = DateTime.add(DateTime.utc_now(), -120, :second)
      key = Presence.record("page", page.id)

      stale =
        "Old Key"
        |> Presence.agent_entry(person, "content")
        |> Map.merge(%{busy_at: old, last: %{label: "Old change", at: old}})

      {:ok, _ref} = Presence.track_agent(self(), key, stale)
      assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff"}

      {:ok, again, _html} = open_builder(conn, page)
      open_assistant(again)

      assert [live] = rows(again)
      assert live =~ "Claude Code"
      refute live =~ "Old Key"
      assert has_text?(again, "#pb-agents-status", "2 agents here now")

      assert [recent] = rows(again, "[data-role=pb-activity-recent]")
      assert recent =~ "Claude Code" and recent =~ "Add hero", recent
    end

    test "History's Recent names the app and the MCP, as a live row does", %{
      conn: conn,
      page: page,
      site: site
    } do
      :ok = EditorSession.subscribe(Presence.record("page", page.id))
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)
      client_id = Ecto.UUID.generate()
      key = {"claude-code-builder-8e86", "content", "Claude Code", client_id}
      change!(page, actor(view), site, key, "Add hero")
      gone!(client_id)

      assert [%{app: "Claude Code", via: "content", backend: "claude-code-builder-8e86"}] =
               agent_rows(page)

      again = reopen(view, conn, page)
      open_assistant(again)

      assert [] = rows(again)
      assert [recent] = rows(again, "[data-role=pb-activity-recent]")
      assert recent =~ "Claude Code" and recent =~ "content" and recent =~ "Add hero"
      refute recent =~ "claude-code-builder-8e86"
    end

    test "a Recent change opens History on that change alone, and the rest is one press away", %{
      conn: conn,
      page: page,
      site: site
    } do
      :ok = EditorSession.subscribe(Presence.record("page", page.id))
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)
      person = actor(view)
      client_id = Ecto.UUID.generate()
      change!(page, person, site, {"Claude Code", "content", nil, client_id}, "Add hero")
      change!(page, person, site, {"Claude Code", "content", nil, client_id}, "Undo words")
      gone!(client_id)
      # The first draft of the sitting takes in every change made on the live page until then.
      settled(view)
      record_change(page, person, "A person's change")

      again = reopen(view, conn, page)
      open_assistant(again)
      assert [_newer, _older] = rows(again, "[data-role=pb-activity-recent]")

      again |> element("[data-role=pb-activity-recent]", "Add hero") |> render_click()
      settled(again)

      assert has_element?(again, "#pb-history-entry")
      assert has_text?(again, "#pb-sheet", "Add hero")
      refute has_text?(again, "#pb-sheet", "Undo words")
      refute has_text?(again, "#pb-sheet", "A person's change")

      again |> element("#pb-history-every") |> render_click()
      settled(again)

      refute has_element?(again, "#pb-history-entry")
      assert has_text?(again, "#pb-sheet", "A person's change")
    end

    test "an entry of another document opens none of its rows", %{
      conn: conn,
      page: page,
      site: site
    } do
      other = create_page!(site_id: site.id)
      {:ok, view, _html} = open_builder(conn, page)

      row = record_change(other, actor(view), "Another page's change")

      render_click(view, "open_sheet", %{"sheet" => "history", "entry" => row.id})
      settled(view)

      assert has_element?(view, "#pb-history-entry")
      refute has_text?(view, "#pb-sheet", "Another page's change")
    end

    test "nothing is drawn when nobody is active and nothing is recent", %{
      conn: conn,
      page: page
    } do
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)
      refute has_element?(view, "#pb-agents-activity")
    end
  end
end
