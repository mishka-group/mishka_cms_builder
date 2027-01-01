# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BuilderLive.AgentConnectTest do
  @moduledoc """
  The "Connect an agent" dialog and the document's decision cards on a page, for a master and a
  site admin: what it says with no package that connects agents, the first switch opening it on
  its second step, every step, a key made in it and one refused, the test turning "Connected" on a
  broadcast or the person's agent showing up, and a card approved and rejected in place by the
  person at the editor (`MishkaCmsBuilder.Test.Plugins.AgentGuide` plays the package).
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Presence
  alias MishkaCmsBuilder.Test.Plugins.AgentGuide
  alias MishkaCmsBuilderWeb.Live.PageAgents

  setup %{site: site} do
    on_exit(fn ->
      AgentGuide.forget()

      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          do: EditorSession.close(token)
    end)

    site_admin =
      log_in(
        build_conn_for_host(),
        create_admin("connect-#{System.unique_integer([:positive])}@example.com", site.id)
      )

    %{site_admin: site_admin}
  end

  defp plugins! do
    AgentGuide.put(test: self())
    Enum.each(AgentGuide.plugins(), fn {module, event} -> register_plugin(module, event) end)
  end

  defp conn_of(%{conn: conn}, :master), do: conn
  defp conn_of(%{site_admin: conn}, :site_admin), do: conn

  defp open_assistant(view), do: render_click(view, "set_right_tab", %{"tab" => "assistant"})

  defp switch_on!(view) do
    open_assistant(view)
    view |> element("#pb-agents-switch") |> render_click()
    assert has_element?(view, ~s(#pb-agents-switch[aria-checked="true"]))
  end

  # THE PERSON'S OWN AGENT JOINS THE PAGE, and the page has heard it once the test has seen the
  # diff that carries it: a render is answered after it.
  defp agent_joins!(view, page) do
    key = Presence.record("page", page.id)
    :ok = EditorSession.subscribe(key)
    {:ok, _ref} = Presence.track_agent(self(), key, Presence.agent_entry("Codex", actor(view)))
    agent_diff!()
    render(view)
  end

  defp agent_diff! do
    assert_receive %Phoenix.Socket.Broadcast{event: "presence_diff", payload: %{joins: joins}}

    case Enum.any?(Map.keys(joins), &String.starts_with?(&1, "agent:")) do
      true -> :ok
      false -> agent_diff!()
    end
  end

  # Every read of the cards so far, so the next one the test looks for is a new one.
  defp reads(view) do
    render(view)

    receive do
      {:agent_cards, _id} -> reads(view)
    after
      0 -> :ok
    end
  end

  defp press(view, selector), do: view |> element(selector) |> render_click()

  defp broadcast(view, topic, data) do
    send(view.pid, %Phoenix.Socket.Broadcast{
      topic: topic,
      event: "created",
      payload: %Ash.Notifier.Notification{data: data}
    })

    render(view)
  end

  describe "with no package that connects agents" do
    test "the Start button opens a dialog that says so, and closes on its button", %{
      conn: conn,
      page: page
    } do
      {:ok, view, _html} = open_builder(conn, page)
      open_assistant(view)

      assert has_element?(view, "#pb-agents-connect-body[inert] #pb-agents-connect-start")
      press(view, "#pb-agents-connect-start")

      assert has_element?(view, "#pb-connect #pb-connect-none")
      refute has_element?(view, "#pb-connect-steps")

      render_click(view, "agent_connect", %{"do" => "close"})
      refute has_element?(view, "#pb-connect")
    end

    test "turning agents on opens nothing, and no cards are drawn", %{conn: conn, page: page} do
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)

      refute has_element?(view, "#pb-connect")
      refute has_element?(view, "#pb-agent-cards")
    end
  end

  describe "the dialog's steps" do
    setup do
      plugins!()
      :ok
    end

    for who <- [:master, :site_admin] do
      test "#{who}: the first switch opens it on step 2, and each step draws its part", context do
        {:ok, view, _html} = open_builder(conn_of(context, unquote(who)), context.page)
        switch_on!(view)

        assert has_element?(view, ~s(#pb-connect[data-step="2"]))
        assert has_element?(view, ~s(#pb-connect-agent-claude_code[aria-checked="true"]))
        assert has_element?(view, "#pb-connect-agent-codex")
        refute has_element?(view, "#pb-connect-agent-Bad")
        assert has_element?(view, "#pb-connect-tip-acts_as_you")

        press(view, "#pb-connect-agent-codex")
        assert has_element?(view, ~s(#pb-connect-agent-codex[aria-checked="true"]))

        press(view, "#pb-connect-back")
        assert has_element?(view, ~s(#pb-connect[data-step="1"]))
        assert has_element?(view, ~s(#pb-connect-switch[aria-checked="true"]))
        assert has_element?(view, ~s(#pb-connect-tip-asks_first[data-tone="warn"]))
        refute has_element?(view, "#pb-connect-tip-broken")

        render_click(view, "agent_connect", %{"do" => "step", "to" => "3"})
        assert has_element?(view, ~s(#pb-connect-way-browser[aria-checked="true"]))
        refute has_element?(view, "#pb-connect-way-key[disabled]")

        press(view, "#pb-connect-next")
        assert has_element?(view, ~s(#pb-connect[data-step="4"]))
        assert has_text?(view, "#pb-connect-setup", "codex mcp login mishka-content")
        assert has_element?(view, "#pb-connect-done")
      end
    end

    test "a step out of range or an agent the guide does not name changes nothing", %{
      conn: conn,
      page: page
    } do
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)

      render_click(view, "agent_connect", %{"do" => "step", "to" => "9"})
      render_click(view, "agent_connect", %{"do" => "agent", "key" => "Bad Key"})
      render_click(view, "agent_connect", %{"do" => "way", "way" => "evil"})

      assert has_element?(view, ~s(#pb-connect[data-step="2"]))
      assert has_element?(view, ~s(#pb-connect-agent-claude_code[aria-checked="true"]))
    end

    test "turned on a second time, it does not open by itself", %{conn: conn, page: page} do
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)
      render_click(view, "agent_connect", %{"do" => "close"})

      press(view, "#pb-agents-switch")
      press(view, "#pb-agents-switch")

      refute has_element?(view, "#pb-connect")
    end

    test "the person's own agent already on the page keeps it closed", %{conn: conn, page: page} do
      {:ok, view, _html} = open_builder(conn, page)
      agent_joins!(view, page)

      switch_on!(view)
      refute has_element?(view, "#pb-connect")
    end

    test "the dialog is a full-screen sheet on a phone and its moves stop for reduced motion",
         %{conn: conn, page: page} do
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)

      assert has_element?(view, ~s(#pb-connect-box[role="dialog"][aria-modal="true"]))
      assert view |> element("#pb-connect-box") |> render() =~ "max-[640px]:w-full"
      assert view |> element("#pb-connect-box") |> render() =~ "motion-reduce:transition-none"
      assert view |> element("#pb-agents-details") |> render() =~ "motion-reduce:transition-none"
    end
  end

  describe "a key made in the dialog" do
    setup do
      plugins!()
      :ok
    end

    test "a press beside the dialog closes it until a key is shown, which it keeps", context do
      {:ok, view, _html} = open_builder(conn_of(context, :master), context.page)
      switch_on!(view)

      press_outside(view, "#pb-connect-box")
      refute has_element?(view, "#pb-connect")

      press(view, "#pb-agents-connect-start")
      render_click(view, "agent_connect", %{"do" => "step", "to" => "3"})
      press(view, "#pb-connect-way-key")
      press(view, "#pb-connect-make-key")

      press_outside(view, "#pb-connect-box")
      assert has_element?(view, "#pb-connect-key-token"), "a key is shown once"
    end

    for who <- [:master, :site_admin] do
      test "#{who}: is made for the person and the agent, shown once, and its lines are step 4's",
           context do
        {:ok, view, _html} = open_builder(conn_of(context, unquote(who)), context.page)
        switch_on!(view)
        person = actor(view).id

        render_click(view, "agent_connect", %{"do" => "step", "to" => "3"})
        press(view, "#pb-connect-way-key")
        press(view, "#pb-connect-make-key")

        assert_receive {:agent_key, ^person, "claude_code"}
        assert has_text?(view, "#pb-connect-key-token", "mhub_test_claude_code")
        assert has_element?(view, ~s(#pb-connect-tip-never_in_repo[data-tone="warn"]))
        assert has_element?(view, "#pb-connect-tip-key_acts_as_you")
        refute has_element?(view, "#pb-connect-make-key")

        press(view, "#pb-connect-next")
        assert has_text?(view, "#pb-connect-setup", "Bearer mhub_test_claude_code")

        render_click(view, "agent_connect", %{"do" => "close"})
        press(view, "#pb-agents-connect-start")
        render_click(view, "agent_connect", %{"do" => "step", "to" => "3"})
        refute has_element?(view, "#pb-connect-key-token")
      end
    end

    test "a refusal from the package is said in place", %{conn: conn, page: page} do
      AgentGuide.put(make: :refused)
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)

      render_click(view, "agent_connect", %{"do" => "step", "to" => "3"})
      press(view, "#pb-connect-way-key")
      press(view, "#pb-connect-make-key")

      assert has_text?(view, "#pb-connect-key-error", "Keys are not made here.")
      refute has_element?(view, "#pb-connect-key-token")
    end

    test "a guide that says keys may not be made disables the way", %{conn: conn, page: page} do
      AgentGuide.put(key: :refused)
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)

      render_click(view, "agent_connect", %{"do" => "step", "to" => "3"})
      assert has_element?(view, "#pb-connect-way-key[disabled]", "You may not make keys.")
      refute has_element?(view, "#pb-connect-make-key")
    end
  end

  describe "testing the connection" do
    setup do
      plugins!()
      :ok
    end

    test "waits, ignores somebody else's call, and turns Connected on the person's own", %{
      conn: conn,
      page: page
    } do
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)
      render_click(view, "agent_connect", %{"do" => "step", "to" => "4"})
      render_click(view, "agent_connect", %{"do" => "test"})

      assert has_element?(view, ~s(#pb-connect-status[data-state="waiting"]))
      topic = AgentGuide.topic(:connect, page.site_id)

      broadcast(view, topic, %{user_id: Ash.UUID.generate()})
      assert has_element?(view, ~s(#pb-connect-status[data-state="waiting"]))

      broadcast(view, topic, %{user_id: actor(view).id})
      assert has_element?(view, ~s(#pb-connect-status[data-state="called"]))
      assert has_text?(view, "#pb-connect-steps", "Connected")
    end

    test "the person's agent showing up on the page is Connected too", %{conn: conn, page: page} do
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)
      render_click(view, "agent_connect", %{"do" => "step", "to" => "4"})
      render_click(view, "agent_connect", %{"do" => "test"})

      agent_joins!(view, page)

      assert has_element?(view, ~s(#pb-connect-status[data-state="working"]))
      assert has_text?(view, "#pb-connect-status", "Codex")
    end

    test "a broadcast while no test waits changes nothing", %{conn: conn, page: page} do
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)
      render_click(view, "agent_connect", %{"do" => "step", "to" => "4"})

      broadcast(view, AgentGuide.topic(:connect, page.site_id), %{user_id: actor(view).id})
      refute has_element?(view, "#pb-connect-status")
    end
  end

  describe "decision cards on the document" do
    setup do
      plugins!()

      AgentGuide.put(
        cards: [
          %{
            id: "card-1",
            title: "Run builder:document:apply",
            said: "Claude Code wants to change this draft: Add hero",
            who: "Claude Code · key claude-code-builder-9f71",
            agent: "claude-code-builder-9f71",
            tool: "builder:document:apply",
            body: "id: page-1\nsource: page",
            asked_at: DateTime.add(DateTime.utc_now(), -120, :second),
            open: %{
              href: "/admin/dashboard/automation/decisions?card=card-1",
              label: "Open in Decisions"
            }
          },
          %{id: "card-2", title: "Run it again", agent: "Codex"},
          %{id: 42, title: "dropped"}
        ]
      )

      :ok
    end

    for who <- [:master, :site_admin] do
      test "#{who}: Approve answers as the person, in the editor's own context", context do
        {:ok, view, _html} = open_builder(conn_of(context, unquote(who)), context.page)
        switch_on!(view)
        person = actor(view).id
        page_id = context.page.id

        assert_receive {:agent_cards, ^page_id}

        assert has_element?(
                 view,
                 "#pb-agent-card-card-1 [data-role=pb-agent-card-said]",
                 "Claude Code wants to change this draft: Add hero"
               )

        assert has_element?(
                 view,
                 "#pb-agent-card-card-1 [data-role=pb-agent-card-who]",
                 "Claude Code · key claude-code-builder-9f71"
               )

        assert has_element?(view, "#pb-agent-card-card-1 [data-role=pb-agent-card-asked]")

        assert has_element?(
                 view,
                 "#pb-agent-card-card-2 [data-role=pb-agent-card-said]",
                 "Run it again"
               )

        assert has_element?(view, "#pb-agent-card-card-2 [data-role=pb-agent-card-who]", "Codex")

        assert has_element?(
                 view,
                 ~s(#pb-agent-card-open-card-1[target="_blank"][aria-label="Open in Decisions"][href="/admin/dashboard/automation/decisions?card=card-1"])
               )

        refute has_element?(view, "#pb-agent-card-open-card-2")
        assert has_element?(view, "#pb-agent-card-details-card-1[inert]:not([data-open])")
        assert has_element?(view, ~s(#pb-agent-card-details-more-card-1[aria-expanded="false"]))

        assert ["tool: builder:document:apply", "id: page-1", "source: page"] ==
                 view
                 |> element("#pb-agent-card-card-1 [data-role=pb-agent-card-body]")
                 |> render()
                 |> LazyHTML.from_fragment()
                 |> LazyHTML.query("span")
                 |> Enum.map(&(&1 |> LazyHTML.text() |> String.trim()))

        press(view, "#pb-agent-card-approve-card-1")

        assert_receive {:agent_answer,
                        %{
                          card_id: "card-1",
                          answer: :approve,
                          context: context,
                          actor: %{id: ^person}
                        }}

        assert context == %{}

        assert has_element?(
                 view,
                 ~s(#pb-agent-card-card-1[data-state="answered"] #pb-agent-card-said-card-1[data-tone="ok"]),
                 "Answered."
               )

        refute has_element?(view, "#pb-agent-card-approve-card-1")
        assert has_element?(view, "#pb-agent-cards-title span", "1")

        send(view.pid, {:agent_card_settled, "card-1"})
        refute has_element?(view, "#pb-agent-card-card-1")
        assert has_element?(view, "#pb-agent-card-card-2")
      end
    end

    test "the last answered card takes the whole block with it when it settles", %{
      conn: conn,
      page: page
    } do
      AgentGuide.put(cards: [%{id: "card-1", title: "Run it"}])
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)

      assert has_element?(view, "#pb-agent-cards[phx-remove]")
      assert has_element?(view, "#pb-agent-card-card-1[phx-remove]")
      press(view, "#pb-agent-card-approve-card-1")
      assert has_element?(view, "#pb-agent-card-said-card-1", "Answered.")
      refute has_element?(view, "#pb-agent-cards-title span")

      send(view.pid, {:agent_card_settled, "someone-else"})
      assert has_element?(view, "#pb-agent-card-card-1")

      send(view.pid, {:agent_card_settled, "card-1"})
      refute has_element?(view, "#pb-agent-cards")
      assert PageAgents.settle_ms() == 3_000
    end

    test "a card's own page that would leave the site is not linked", %{conn: conn, page: page} do
      AgentGuide.put(
        cards: [
          %{id: "card-1", title: "One", open: %{href: "//evil.example/x", label: "Open"}},
          %{id: "card-2", title: "Two", open: %{href: "https://evil.example", label: "Open"}},
          %{id: "card-3", title: "Three", open: %{href: "/\\evil.example", label: "Open"}}
        ]
      )

      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)

      assert has_element?(view, "#pb-agent-card-card-3")
      refute has_element?(view, "[id^=pb-agent-card-open-]")
    end

    test "Reject sends the reason and the person's words", %{conn: conn, page: page} do
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)

      assert has_element?(view, ~s(#pb-agent-card-refusal-card-2 textarea[required]))
      assert has_element?(view, "#pb-agent-card-refuse-card-2[disabled]")

      view
      |> form("#pb-agent-card-refusal-card-2", %{"note" => "   "})
      |> render_change()

      assert has_element?(view, "#pb-agent-card-refuse-card-2[disabled]")

      view
      |> form("#pb-agent-card-refusal-card-2", %{"reason_kind" => "not_now", "note" => "L"})
      |> render_change()

      view
      |> form("#pb-agent-card-refusal-card-2", %{"reason_kind" => "not_now", "note" => "Later"})
      |> render_change()

      refute has_element?(view, "#pb-agent-card-refuse-card-2[disabled]")
      assert has_element?(view, ~s(#pb-agent-card-refusal-card-2 input[value="not_now"][checked]))
      refute has_element?(view, ~s(#pb-agent-card-refusal-card-2 input[value="wrong"][checked]))

      view
      |> form("#pb-agent-card-refusal-card-2", %{"reason_kind" => "not_now", "note" => "Later"})
      |> render_submit()

      assert_receive {:agent_answer,
                      %{card_id: "card-2", answer: :reject, reason_kind: "not_now", note: "Later"}}

      assert has_element?(view, ~s(#pb-agent-card-card-2[data-state="answered"]))
      send(view.pid, {:agent_card_settled, "card-2"})
      refute has_element?(view, "#pb-agent-card-card-2")
    end

    test "a refused answer is said and keeps the card", %{conn: conn, page: page} do
      AgentGuide.put(answer: {:error, "This card is answered or gone."})
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)

      press(view, "#pb-agent-card-approve-card-1")

      assert has_element?(
               view,
               ~s(#pb-agent-card-said-card-1[data-tone="bad"]),
               "answered or gone"
             )

      send(view.pid, {:agent_card_settled, "card-1"})
      assert has_element?(view, "#pb-agent-card-approve-card-1")
    end

    test "a locked card shows its sentence and no buttons, and still counts as waiting", %{
      conn: conn,
      page: page
    } do
      AgentGuide.put(
        cards: [
          %{
            id: "card-1",
            title: "Run it",
            locked: "Only a master can answer this one.",
            open: %{href: "/admin/dashboard/automation/decisions?card=card-1", label: "Open"}
          },
          %{id: "card-2", title: "Run it again", locked: ""}
        ]
      )

      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)

      assert has_element?(
               view,
               "#pb-agent-card-locked-card-1",
               "Only a master can answer this one."
             )

      assert has_element?(view, "#pb-agent-card-locked-card-1 svg")

      refute has_element?(view, "#pb-agent-card-approve-card-1")
      refute has_element?(view, "#pb-agent-card-reject-card-1")
      refute has_element?(view, "#pb-agent-card-refusal-card-1")
      assert has_element?(view, "#pb-agent-card-open-card-1")
      assert has_element?(view, "#pb-agent-cards-title", "2")

      refute has_element?(view, "#pb-agent-card-locked-card-2")
      assert has_element?(view, "#pb-agent-card-approve-card-2")
    end

    test "a forced answer on a locked card shows the refusal and keeps the card", %{
      conn: conn,
      page: page
    } do
      AgentGuide.put(
        cards: [%{id: "card-1", title: "Run it", locked: "Only a master can answer this one."}]
      )

      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)

      render_click(view, "agent_card_answer", %{"card" => "card-1", "answer" => "approve"})

      assert has_element?(
               view,
               ~s(#pb-agent-card-said-card-1[data-tone="bad"]),
               "Only a master"
             )

      send(view.pid, {:agent_card_settled, "card-1"})

      assert has_element?(view, "#pb-agent-card-locked-card-1")
      refute has_element?(view, "#pb-agent-card-approve-card-1")
    end

    test "a card broadcast reads them again, unless the package says nothing changed", %{
      conn: conn,
      page: page
    } do
      {:ok, view, _html} = open_builder(conn, page)
      switch_on!(view)
      page_id = page.id
      assert_receive {:agent_cards, ^page_id}
      reads(view)

      topic = AgentGuide.topic(:cards, page.site_id)
      AgentGuide.put(cards: [%{id: "card-3", title: "A new one"}])

      broadcast(view, topic, :skip)
      refute_received {:agent_cards, _id}
      assert has_element?(view, "#pb-agent-card-card-1")

      broadcast(view, topic, %{id: "card-3"})
      assert_received {:agent_cards, ^page_id}
      assert has_element?(view, "#pb-agent-card-card-3")
      refute has_element?(view, "#pb-agent-card-card-1")
    end

    test "agents off draws no cards and reads none", %{conn: conn, page: page} do
      {:ok, view, _html} = open_builder(conn, page)
      open_assistant(view)

      refute_received {:agent_cards, _id}
      refute has_element?(view, "#pb-agent-cards")
    end
  end
end
