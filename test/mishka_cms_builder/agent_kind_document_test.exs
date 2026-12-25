# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.AgentKindDocumentTest do
  @moduledoc """
  The editor's tools for an agent on an editor kind's record (`MishkaCmsBuilder.AgentKindDocument`):
  read, apply with its dry run, undo and check, all through the kind's own session, its `check/3`
  and its `save/2`; the switch, the permission, the hold and the HEEx an agent may write.
  """
  use MishkaCmsCore.DataCase
  use ExUnit.Case, async: false

  import MishkaCmsCore.Test.Factory

  alias MishkaCmsBuilder.{AgentAccess, AgentKindDocument, DocumentSession, Hold}
  alias MishkaCmsBuilder.Test.AgentKind
  alias MishkaCmsCore.Agent.Operation
  alias MishkaCmsCore.Test.Installer

  @moduletag :capture_log

  @agent %{shared: %{hub: %{client_name: "Claude Code"}}}
  @kind "test.agent"
  @id "flow-1"

  setup do
    Installer.register!(AgentKind.Plugin, "builder:kinds")

    site = create_site!()
    admin = create_user_with_permissions!(["admin:dashboard:runtime:page"], site_id: site.id)
    {:ok, _on} = AgentAccess.turn_on({:kind, @kind}, %{id: @id, site_id: site.id}, admin)

    on_exit(fn -> AgentKind.Document.forget(@id) end)

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    %{site: site, admin: admin}
  end

  defp call(action, args, actor, tenant \\ nil) do
    AgentKindDocument
    |> Ash.ActionInput.for_action(action, Map.merge(%{kind: @kind, id: @id}, args),
      actor: actor,
      tenant: tenant,
      context: @agent
    )
    |> Ash.run_action()
  end

  defp rename(label), do: [%{"kind" => "rename", "id" => "fetch", "label" => label}]

  defp label(document, id), do: Enum.find_value(document.nodes, &(&1.id == id && &1.label))

  defp session!(actor) do
    {:ok, session} = DocumentSession.resume(@kind, @id, actor.id)
    session
  end

  describe "the declarations" do
    test "the four kind tools are on the core's agent:operations, each an action of the resource" do
      kinds =
        for %Operation{name: "builder:kind:" <> _ = name} = operation <-
              MishkaCmsBuilder.Plugins.AgentOperations.operations(),
            do: {name, operation.action}

      assert kinds == [
               {"builder:kind:read", :read_kind},
               {"builder:kind:apply", :apply_ops},
               {"builder:kind:undo", :undo},
               {"builder:kind:check", :check}
             ]

      for {_name, action} <- kinds,
          do: assert(Ash.Resource.Info.action(AgentKindDocument, action))
    end
  end

  describe "builder:kind:read" do
    test "answers the record as the kind loads it, its problems and the ops the canvas takes",
         %{admin: admin} do
      assert {:ok, read} = call(:read_kind, %{}, admin)

      assert label(read.document, "fetch") == "Fetch the order"
      assert read.stamp == 0
      refute read.held
      assert %{kind: :rename, needs: [:id, :label]} in read.ops
      assert Enum.all?(read.problems, &(&1.level != :ok))
    end
  end

  describe "builder:kind:apply" do
    test "changes the record through the kind's session and save, as one step naming the agent",
         %{admin: admin} do
      assert {:ok, %{step_id: step_id, saved: true}} =
               call(:apply_ops, %{label: "Rename", ops: rename("Fetch it")}, admin)

      assert {1, stored} = AgentKind.Document.stored(@id)
      assert label(stored, "fetch") == "Fetch it"

      assert [%{agent: "Claude Code", label: "Rename", actor_id: actor_id} | _] =
               DocumentSession.entries(session!(admin))

      assert actor_id == admin.id
      assert [%{id: ^step_id}] = session!(admin).past
    end

    test "a wrong op is refused with its field and the reason, and nothing is stored", %{
      admin: admin
    } do
      ops = [%{"kind" => "rename", "id" => "fetch"}]

      assert {:error, %Ash.Error.Invalid{} = error} =
               call(:apply_ops, %{label: "Broken", ops: ops}, admin)

      assert Exception.message(error) =~ "label: label is required for rename"
      assert AgentKind.Document.stored(@id) == {0, nil}
      assert session!(admin).past == []
    end

    test "the kind's own check holds the agent, and the whole list is refused", %{admin: admin} do
      ops = rename("Fetch it") ++ [%{"kind" => "rename", "id" => "trigger", "label" => "Go"}]

      assert {:error, error} = call(:apply_ops, %{label: "Both", ops: ops}, admin)
      assert Exception.message(error) =~ "Only a person renames the trigger."

      assert AgentKind.Document.stored(@id) == {0, nil}
      assert label(session!(admin).document, "fetch") == "Fetch the order"
    end
  end

  describe "a dry run" do
    @wait %{
      "kind" => "add_node",
      "container" => "work",
      "item" => %{"id" => "pause", "type" => "delay", "label" => "Wait"}
    }

    test "stores nothing and tells nobody, and answers what changed", %{admin: admin} do
      {:ok, _read} = call(:read_kind, %{}, admin)
      token = session!(admin).token
      :ok = DocumentSession.subscribe(token)

      assert {:ok, tried} =
               call(
                 :apply_ops,
                 %{label: "Try", ops: [@wait] ++ rename("X"), dry_run: true},
                 admin
               )

      assert tried.dry_run
      assert tried.touched.added == ["pause"]
      assert "fetch" in tried.touched.changed
      assert label(tried.document, "fetch") == "X"

      assert AgentKind.Document.stored(@id) == {0, nil}
      assert session!(admin).past == []
      refute_received {:builder_session, ^token, _message}
    end

    test "reports the problems a real apply would", %{admin: admin} do
      {:ok, tried} = call(:apply_ops, %{label: "Try", ops: [@wait], dry_run: true}, admin)
      {:ok, applied} = call(:apply_ops, %{label: "Real", ops: [@wait]}, admin)

      assert tried.problems == applied.problems
      assert Enum.any?(tried.problems, &(&1.node == "pause"))
    end
  end

  describe "builder:kind:undo" do
    test "takes the agent's own step back and saves it", %{admin: admin} do
      {:ok, %{step_id: step_id}} =
        call(:apply_ops, %{label: "Rename", ops: rename("Fetch it")}, admin)

      assert {:ok, %{undone: ^step_id, saved: true}} = call(:undo, %{step_id: step_id}, admin)

      assert {2, stored} = AgentKind.Document.stored(@id)
      assert label(stored, "fetch") == "Fetch the order"
    end

    test "a step someone made after it keeps it from being taken back alone", %{admin: admin} do
      {:ok, %{step_id: step_id}} =
        call(:apply_ops, %{label: "Rename", ops: rename("Fetch it")}, admin)

      {:ok, _person} =
        DocumentSession.apply_op(session!(admin).token, %{
          "kind" => "rename",
          "id" => "save",
          "label" => "Keep it"
        })

      assert {:error, error} = call(:undo, %{step_id: step_id}, admin)
      assert Exception.message(error) =~ "no longer the newest one"
      assert label(session!(admin).document, "fetch") == "Fetch it"
    end

    test "a person's step is not the agent's to take back", %{admin: admin} do
      {:ok, _read} = call(:read_kind, %{}, admin)

      {:ok, person} =
        DocumentSession.apply_op(session!(admin).token, %{
          "kind" => "rename",
          "id" => "save",
          "label" => "Keep it"
        })

      [%{id: step_id}] = person.past

      assert {:error, error} = call(:undo, %{step_id: step_id}, admin)
      assert Exception.message(error) =~ "not one of your changes"
    end
  end

  describe "builder:kind:check" do
    test "lists what the kind's Audit finds on the record as the editor holds it", %{
      admin: admin
    } do
      {:ok, _applied} = call(:apply_ops, %{label: "Wait", ops: [@wait]}, admin)

      assert {:ok, %{problems: problems}} = call(:check, %{}, admin)
      assert %{level: :warning, node: "pause"} = Enum.find(problems, &(&1.node == "pause"))
    end
  end

  describe "the HEEx an agent writes" do
    defp template(source),
      do: [%{"kind" => "set_data", "id" => "mail", "path" => ["template"], "value" => source}]

    test "is held to the core's rule, and a refused one stores nothing", %{admin: admin} do
      assert {:error, error} =
               call(
                 :apply_ops,
                 %{label: "Code", ops: template(~S|<p>{System.cmd("id", [])}</p>|)},
                 admin
               )

      assert Exception.message(error) =~ "System.cmd"
      assert AgentKind.Document.stored(@id) == {0, nil}

      assert {:error, _refused} =
               call(
                 :apply_ops,
                 %{
                   label: "Code",
                   ops: template(~S|<p>{File.read!("/etc/passwd")}</p>|),
                   dry_run: true
                 },
                 admin
               )
    end

    test "what the runtime offers every template passes", %{admin: admin} do
      assert {:ok, %{saved: true}} =
               call(:apply_ops, %{label: "Mail", ops: template(~S|<p>{@title}</p>|)}, admin)
    end
  end

  describe "who may" do
    test "the switch off refuses every tool with the sentence that says so", %{
      admin: admin,
      site: site
    } do
      :ok = AgentAccess.turn_off({:kind, @kind}, %{id: @id, site_id: site.id}, admin)

      for {action, args} <- [
            read_kind: %{},
            apply_ops: %{label: "Rename", ops: rename("X")},
            check: %{}
          ] do
        assert {:error, %Ash.Error.Forbidden{} = refused} = call(action, args, admin)
        assert Exception.message(refused) =~ "Agents are off for this document"
      end

      assert AgentKind.Document.stored(@id) == {0, nil}
    end

    test "the switch of one record lets nothing in on another", %{admin: admin} do
      assert {:error, %Ash.Error.Forbidden{}} =
               call(:read_kind, %{id: "flow-2"}, admin)
    end

    test "without the kind's permission it is refused, and says which editor", %{site: site} do
      other = create_user_with_permissions!(["admin:dashboard:runtime:layout"], site_id: site.id)
      assert {:error, %Ash.Error.Forbidden{} = refused} = call(:read_kind, %{}, other)
      assert Exception.message(refused) =~ "You may not open the editor of"
    end

    test "a kind nobody added is named, with the kinds the caller may name", %{
      admin: admin,
      site: site
    } do
      nobody = %{kind: "test.nobody"}
      changes = %{label: "Rename", ops: rename("X")}

      for {action, args} <- [read_kind: %{}, apply_ops: changes, check: %{}] do
        assert {:error, refused} = call(action, Map.merge(args, nobody), admin)
        assert Exception.message(refused) =~ "No editor kind is called"
        assert Exception.message(refused) =~ @kind
      end

      other = create_user_with_permissions!(["admin:dashboard:runtime:layout"], site_id: site.id)
      assert {:error, refused} = call(:read_kind, nobody, other)
      assert Exception.message(refused) =~ "No editor kind is called"
      refute Exception.message(refused) =~ @kind
    end

    test "only a person with the kind's permission turns it on", %{site: site} do
      other = create_user_with_permissions!(["admin:dashboard:runtime:layout"], site_id: site.id)

      assert {:error, %Ash.Error.Forbidden{}} =
               AgentAccess.turn_on({:kind, @kind}, %{id: "flow-3", site_id: site.id}, other)

      assert {:error, %Ash.Error.Forbidden{}} =
               AgentAccess.turn_on(
                 {:kind, "test.nobody"},
                 %{id: "flow-3", site_id: site.id},
                 other
               )
    end

    test "an agent never takes the hold of a record", %{admin: admin} do
      {:ok, _applied} = call(:apply_ops, %{label: "Rename", ops: rename("Fetch it")}, admin)
      assert Hold.holder(@kind, @id) == nil
    end
  end
end
