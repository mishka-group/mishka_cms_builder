# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.AssistantPageTest do
  @moduledoc """
  What the site's assistant may change on a page, a layout, an error page and a component for the
  person who asked it (`MishkaCmsBuilder.Assistant`): with the agents' switch off, only in the editor
  that person has open, only what they may edit, one undo step a message, and never what visitors see.
  """
  use MishkaCmsCore.DataCase
  use ExUnit.Case, async: false

  import MishkaCmsCore.Test.Factory

  alias MishkaCmsBuilder.{AgentAccess, AgentDocument, Assistant, EditorSession}
  alias MishkaCmsBuilder.States.EditorSessionState
  alias MishkaCmsBuilder.Test.Assistants
  alias MishkaCmsCore.Runtime.Authoring.{Section, Tree}
  alias MishkaCmsCore.Runtime.Authoring.Tree.Serializer
  alias MishkaCmsCore.Runtime.Page
  alias MishkaCmsCore.Test.Installer

  @moduletag :capture_log

  @permission "admin:dashboard:runtime:page"

  setup do
    Installer.register!(Assistants.Helper, "builder:rails")
    {:ok, tree} = Tree.parse(~s(<div id="root"><h1>Contact Us</h1><p>Say hello</p></div>))
    {:ok, template} = Serializer.to_heex(tree)
    site = create_site!()
    page = create_page!(site_id: site.id, template: template)

    on_exit(fn ->
      Assistants.forget()
      for token <- EditorSessionState.tokens(), do: EditorSession.close(token)
    end)

    %{
      site: site,
      page: page,
      admin: create_user_with_permissions!([@permission], site_id: site.id),
      master: create_user_with_permissions!(["*"])
    }
  end

  # THE PERSON'S OPEN SESSION, as their editor page opens it, with the calling process as that page.
  defp opened(record, person, section \\ "page") do
    status = Section.editing_status(section, record, [])

    {:ok, session} =
      EditorSession.open(%{
        section: Section.to_underscored(section),
        resource_id: record.id,
        site_id: record.site_id,
        actor_id: person.id,
        status: status,
        template: Section.template(section, record, status: status)
      })

    :ok = Assistant.seat(session.token, person)
    session
  end

  defp run(ask, action, args, record, person, source \\ "page") do
    Assistant.run(ask, action, Map.merge(%{source: source, id: record.id}, args),
      actor: person,
      tenant: person.site_id || record.site_id
    )
  end

  defp title(document, words) do
    [_all, h1] = Regex.run(~r/<h1 data-node-id="([^"]+)">/, document.heex)
    text = Enum.find(document.texts, &(&1.parent_id == h1))
    [%{"kind" => "set_text", "node_id" => text.node_id, "text" => words}]
  end

  defp said({:error, error}), do: if(is_binary(error), do: error, else: Exception.message(error))

  defp heex(token) do
    {:ok, session} = EditorSession.fetch(token)
    Serializer.serialize(session.tree)
  end

  defp untouched?(%{token: token, tree: tree}) do
    {:ok, now} = EditorSession.fetch(token)
    now.tree == tree and now.past == []
  end

  for who <- [:admin, :master] do
    test "#{who}: what they asked for lands in their editor, one undo step a message", context do
      %{page: page} = context
      person = context[unquote(who)]
      session = opened(page, person)
      {:ok, ask} = Assistant.ask(session.token, "helper", person)

      assert {:ok, document} = run(ask, :read_document, %{}, page, person)
      assert document.heex =~ "Contact Us"

      args = %{label: "New title", ops: title(document, "Talk to us")}
      assert {:ok, answer} = run(ask, :apply_ops, args, page, person)
      assert answer.note =~ "until a person publishes"
      assert %{added: [], changed: [_the_words], removed: []} = answer.touched

      more = %{
        label: "A line added",
        ops: [
          %{"kind" => "insert", "parent_id" => nil, "index" => 9, "template" => "<p>Call</p>"}
        ]
      }

      assert {:ok, again} = run(ask, :apply_ops, more, page, person)
      assert again.history_id == answer.history_id

      assert {:ok, %{past: [step], pending: pending}} = EditorSession.fetch(session.token)
      assert step.id == answer.history_id
      assert step.label == "New title; A line added"
      assert %{author_type: :ai, backend: "Helper", author_id: author_id} = step
      assert author_id == person.id
      assert [^step] = Map.values(pending)
      assert heex(session.token) =~ "Talk to us"

      live = Ash.get!(Page, page.id, action: :master_get, authorize?: false)
      assert live.template == page.template
      refute AgentAccess.on(:page, page.id, page.site_id)

      assert {:ok, undone} = EditorSession.undo(session.token)
      assert undone.tree == session.tree
      assert {:ok, redone} = EditorSession.redo(session.token)
      assert Serializer.serialize(redone.tree) =~ "Call"
    end
  end

  test "a dry run writes nothing", %{page: page, admin: admin} do
    session = opened(page, admin)
    {:ok, ask} = Assistant.ask(session.token, "helper", admin)
    {:ok, document} = run(ask, :read_document, %{}, page, admin)
    args = %{label: "Title", ops: title(document, "Talk to us"), dry_run: true}

    assert {:ok, %{dry_run: true, heex: heex}} = run(ask, :apply_ops, args, page, admin)
    assert heex =~ "Talk to us"
    assert untouched?(session)
  end

  test "what someone else changes in between is kept, and is a step of its own", %{
    page: page,
    admin: admin
  } do
    session = opened(page, admin)
    {:ok, ask} = Assistant.ask(session.token, "helper", admin)
    {:ok, document} = run(ask, :read_document, %{}, page, admin)

    {:ok, _first} =
      run(ask, :apply_ops, %{label: "Title", ops: title(document, "One")}, page, admin)

    colleague = %{
      "kind" => "insert",
      "parent_id" => nil,
      "index" => 9,
      "template" => "<p>By hand</p>"
    }

    {:ok, _hers} = EditorSession.apply_op(session.token, colleague)

    {:ok, _second} =
      run(ask, :apply_ops, %{label: "Title", ops: title(document, "Two")}, page, admin)

    assert {:ok, %{past: [_two, _by_hand, _one]}} = EditorSession.fetch(session.token)
    assert {:ok, undone} = EditorSession.undo(session.token)
    heex = Serializer.serialize(undone.tree)
    assert heex =~ "By hand" and heex =~ "One"
  end

  test "a refused edit is named and none of the others is made", %{page: page, admin: admin} do
    session = opened(page, admin)
    {:ok, ask} = Assistant.ask(session.token, "helper", admin)
    {:ok, document} = run(ask, :read_document, %{}, page, admin)
    good = title(document, "Talk to us")

    gone = good ++ [%{"kind" => "delete", "node_id" => "nnotthere"}]
    refused = run(ask, :apply_ops, %{label: "Title", ops: gone}, page, admin)
    assert said(refused) =~ "Edit 2 of 2 (delete)"

    code = [
      %{
        "kind" => "insert",
        "parent_id" => nil,
        "index" => 0,
        "template" => ~S|<p>{System.cmd("id", [])}</p>|
      }
    ]

    assert {:error, _named} = run(ask, :apply_ops, %{label: "Code", ops: code}, page, admin)

    assert {:error, _sentence} =
             EditorSession.apply_ops(session.token, code, "Code", asked: ask, actor: admin)

    assert untouched?(session)
  end

  test "on Published it is refused with the way on", %{page: page, admin: admin} do
    session = opened(page, admin)
    {:ok, ask} = Assistant.ask(session.token, "helper", admin)
    {:ok, _live} = EditorSession.set_stage(session.token, :published)

    assert {:error, sentence} = Assistant.ask(session.token, "helper", admin)
    assert sentence =~ "Switch to Draft"
    assert said(run(ask, :read_document, %{}, page, admin)) =~ "no longer being asked for"
  end

  test "is refused for another person, another page, and once it is done", context do
    %{page: page, admin: admin, master: master, site: site} = context
    session = opened(page, admin)
    {:ok, ask} = Assistant.ask(session.token, "helper", admin)
    colleague = create_user_with_permissions!([@permission], site_id: site.id)
    other = create_page!(site_id: site.id)
    elsewhere = create_page!(site_id: create_site!().id)

    for person <- [colleague, master],
        do: assert({:error, _over} = run(ask, :read_document, %{}, page, person))

    for page <- [other, elsewhere],
        do: assert({:error, _over} = run(ask, :read_document, %{}, page, admin))

    draft = %{draft_id: Ash.UUIDv7.generate()}
    assert {:error, _gone} = run(ask, :read_document, draft, page, admin)

    :ok = Assistant.done(ask)
    assert said(run(ask, :read_document, %{}, page, admin)) =~ "no longer being asked for"
    assert untouched?(session)
  end

  test "is refused for who may not edit pages, and for a person of another site", %{
    page: page,
    site: site
  } do
    reader = create_user_with_permissions!(["admin:dashboard:setting"], site_id: site.id)
    stranger = create_user_with_permissions!([@permission], site_id: create_site!().id)

    for person <- [reader, stranger] do
      session = opened(page, person)
      assert {:error, sentence} = Assistant.ask(session.token, "helper", person)
      assert sentence =~ "You may not change this document"
    end
  end

  test "an ask opens no undo and no template, and nobody else's agent gets in by it", %{
    page: page,
    admin: admin
  } do
    session = opened(page, admin)
    {:ok, ask} = Assistant.ask(session.token, "helper", admin)
    undo = %{history_id: Ash.UUIDv7.generate()}
    assert said(run(ask, :undo, undo, page, admin)) =~ "Agents are off for this page"

    agent =
      AgentDocument
      |> Ash.ActionInput.for_action(:read_document, %{source: "page", id: page.id},
        actor: admin,
        tenant: admin.site_id,
        context: %{shared: %{hub: %{client_name: "Claude Code"}}}
      )
      |> Ash.run_action()

    assert said(agent) =~ "Agents are off for this page"
  end

  test "a layout, an error page and a component are changed the same way", %{
    site: site,
    master: master
  } do
    records = [
      {"layout", create_layout!(site_id: site.id)},
      {"error-page", create_error_page!(site_id: site.id)},
      {"component", create_component!(site_id: site.id)}
    ]

    for {source, record} <- records do
      session = opened(record, master, source)
      {:ok, ask} = Assistant.ask(session.token, "helper", master)

      args = %{
        label: "A line",
        ops: [
          %{"kind" => "insert", "parent_id" => nil, "index" => 0, "template" => "<p>Hello</p>"}
        ]
      }

      assert {:ok, %{history_id: id}} = run(ask, :apply_ops, args, record, master, source)
      assert {:ok, %{past: [%{id: ^id}]}} = EditorSession.fetch(session.token)
      assert heex(session.token) =~ "Hello"
    end
  end

  test "an error page's other entry is refused by name", %{site: site, master: master} do
    record = create_error_page!(site_id: site.id)
    session = opened(record, master, "error-page")
    {:ok, ask} = Assistant.ask(session.token, "helper", master)
    another = if to_string(session.status) == "500", do: 404, else: 500

    refused = run(ask, :read_document, %{status: another}, record, master, "error-page")
    assert said(refused) =~ to_string(session.status)
  end
end
