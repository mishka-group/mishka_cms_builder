# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.AgentComponentTest do
  @moduledoc """
  An agent on a component (`MishkaCmsBuilder.AgentDocument` with `source: :component`): a component
  keeps no draft, so the change goes only into the editor a person has open on it, is one undo step
  there and is never written to the component; the answer says it is not saved until a person
  publishes. With nobody in its editor, with code of its own, with the switch off or on another
  site, it is refused.
  """
  use MishkaCmsCore.DataCase
  use ExUnit.Case, async: false

  import MishkaCmsCore.Test.Factory

  alias MishkaCmsBuilder.{AgentAccess, AgentDocument, EditorSession, Presence}
  alias MishkaCmsCore.Agent.Receipts
  alias MishkaCmsCore.Runtime.Component
  alias MishkaCmsCore.Runtime.Authoring.Tree.Serializer

  @moduletag :capture_log

  @agent %{shared: %{hub: %{client_name: "Claude Code"}}}
  @template ~s(<div class="card"><b>Card</b></div>)

  setup do
    site = create_site!()
    component = create_component!(site_id: site.id, template: @template)

    admin =
      create_user_with_permissions!(["admin:dashboard:runtime:component"], site_id: site.id)

    {:ok, _on} = AgentAccess.turn_on(:component, component, admin)

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          do: EditorSession.close(token)
    end)

    %{site: site, component: component, admin: admin}
  end

  defp call(action, args, actor, tenant) do
    AgentDocument
    |> Ash.ActionInput.for_action(action, args, actor: actor, tenant: tenant, context: @agent)
    |> Ash.run_action()
  end

  # A PERSON WITH THE COMPONENT OPEN: the editor's session, and this process in it as the person,
  # as the editor page joins it.
  defp open_editor(component, person, site) do
    {:ok, editor} =
      EditorSession.open(%{
        section: "component",
        resource_id: component.id,
        site_id: site.id,
        actor_id: person.id,
        template: component.template
      })

    {:ok, _ref} = Presence.join(editor.token, person)
    :ok = EditorSession.subscribe(editor.token)
    editor
  end

  defp card_text(component, actor, tenant) do
    {:ok, document} = call(:read_document, %{source: :component, id: component.id}, actor, tenant)
    Enum.find_value(document.texts, &(String.trim(&1.text) == "Card" && &1.node_id))
  end

  defp retitle(component, actor, tenant, words, more \\ %{}) do
    ops = [
      %{"kind" => "set_text", "node_id" => card_text(component, actor, tenant), "text" => words}
    ]

    call(
      :apply_ops,
      Map.merge(%{source: :component, id: component.id, label: "Retitle", ops: ops}, more),
      actor,
      tenant
    )
  end

  defp stored(component),
    do: Ash.get!(Component, component.id, action: :master_get, authorize?: false).template

  defp held(editor) do
    {:ok, session} = EditorSession.fetch(editor.token)
    Serializer.serialize(session.tree)
  end

  describe "with a person in its editor" do
    test "the change lands in that editor, says it is not saved, and never reaches the component",
         %{site: site, component: component, admin: admin} do
      editor = open_editor(component, admin, site)
      token = editor.token

      assert {:ok, %{saved: false, note: note, history_id: history_id} = answer} =
               retitle(component, admin, site.id, "Hello")

      assert note =~ "Publish"
      refute Map.has_key?(answer, :draft_id)
      assert {:ok, _uuid} = Ecto.UUID.cast(history_id)

      assert_receive {:builder_session, ^token, {:op_applied, :run}}
      assert held(editor) =~ "Hello"
      assert stored(component) == @template
    end

    test "Undo takes the agent's step back in that editor, still unsaved", %{
      site: site,
      component: component,
      admin: admin
    } do
      editor = open_editor(component, admin, site)
      {:ok, %{history_id: history_id}} = retitle(component, admin, site.id, "Hello")
      assert held(editor) =~ "Hello"

      assert {:ok, %{saved: false, note: note}} =
               call(
                 :undo,
                 %{source: :component, id: component.id, history_id: history_id},
                 admin,
                 site.id
               )

      assert note =~ "Publish"
      assert held(editor) =~ "Card"
      refute held(editor) =~ "Hello"
      assert stored(component) == @template
    end

    test "a dry run answers the HEEx and stores nothing", %{
      site: site,
      component: component,
      admin: admin
    } do
      editor = open_editor(component, admin, site)

      assert {:ok, %{dry_run: true, saved: false, heex: heex, touched: %{changed: [_ | _]}}} =
               retitle(component, admin, site.id, "Tried", %{dry_run: true})

      assert heex =~ "Tried"
      refute held(editor) =~ "Tried"
      refute_received {:builder_session, _token, {:op_applied, :run}}
    end

    test "code of the agent's own is refused, real or tried, and the editor keeps its document",
         %{
           site: site,
           component: component,
           admin: admin
         } do
      editor = open_editor(component, admin, site)
      before = held(editor)

      {:ok, document} =
        call(:read_document, %{source: :component, id: component.id}, admin, site.id)

      [_, root] = Regex.run(~r/<div[^>]* data-node-id="(n[a-z0-9]{8})"/, document.heex)

      ops = [
        %{
          "kind" => "insert",
          "template" => ~S|<p>{System.cmd("id", [])}</p>|,
          "parent_id" => root
        }
      ]

      for dry_run <- [true, false] do
        assert {:error, error} =
                 call(
                   :apply_ops,
                   %{
                     source: :component,
                     id: component.id,
                     label: "x",
                     ops: ops,
                     dry_run: dry_run
                   },
                   admin,
                   site.id
                 )

        assert Exception.message(error) =~ "System.cmd"
      end

      assert held(editor) == before
      assert stored(component) == @template
    end
  end

  describe "the receipt" do
    setup do
      Receipts.switch(true)
      on_exit(fn -> Receipts.switch(false) end)
    end

    test "a change is verified by the agent's history row it wrote", %{
      site: site,
      component: component,
      admin: admin
    } do
      _editor = open_editor(component, admin, site)

      {{:ok, %{saved: false}}, receipt} =
        Receipts.track("builder:document:apply", [actor: admin, site_id: site.id], fn _id ->
          retitle(component, admin, site.id, "Verified")
        end)

      assert receipt.status == :verified
      assert Enum.any?(receipt.stages, &match?(%{name: :history_row, status: :verified}, &1))
    end
  end

  describe "with nobody in its editor" do
    test "the change is refused with a sentence that asks for a person to open it", %{
      site: site,
      component: component,
      admin: admin
    } do
      assert {:error, refused} = retitle(component, admin, site.id, "Hello")
      assert Exception.message(refused) =~ "Ask a person to open the component in the editor"
      assert stored(component) == @template
    end

    test "a session nobody is in does not count", %{
      site: site,
      component: component,
      admin: admin
    } do
      {:ok, _left} =
        EditorSession.open(%{
          section: "component",
          resource_id: component.id,
          site_id: site.id,
          actor_id: admin.id,
          template: component.template
        })

      assert {:error, refused} = retitle(component, admin, site.id, "Hello")
      assert Exception.message(refused) =~ "Ask a person to open"
    end
  end

  describe "who may" do
    test "with the switch off every tool is refused", %{
      site: site,
      component: component,
      admin: admin
    } do
      _editor = open_editor(component, admin, site)
      :ok = AgentAccess.turn_off(:component, component, admin)

      for {action, args} <- [
            {:read_document, %{source: :component, id: component.id}},
            {:apply_ops, %{source: :component, id: component.id, label: "x", ops: []}},
            {:undo, %{source: :component, id: component.id, history_id: Ecto.UUID.generate()}}
          ] do
        assert {:error, %Ash.Error.Forbidden{} = refused} = call(action, args, admin, site.id)
        assert Exception.message(refused) =~ "Agents are off"
      end
    end

    test "another site's admin is refused, and the component's own site's admin is not", %{
      site: site,
      component: component,
      admin: admin
    } do
      other = create_site!()

      stranger =
        create_user_with_permissions!(["admin:dashboard:runtime:component"], site_id: other.id)

      _editor = open_editor(component, admin, site)

      assert {:error, %Ash.Error.Forbidden{}} =
               call(
                 :apply_ops,
                 %{source: :component, id: component.id, label: "x", ops: []},
                 stranger,
                 other.id
               )

      assert {:ok, %{saved: false}} = retitle(component, admin, site.id, "Ours")
      assert stored(component) == @template
    end
  end
end
