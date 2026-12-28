# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.AssistantTest do
  @moduledoc """
  Which assistant a site uses (`MishkaCmsBuilder.Assistant.pick/3`), and what one may change for the
  person who asked it: with the agents' switch off, only the site's assistant, only for that person,
  only on the document their page has open and they may edit.
  """
  use MishkaCmsCore.DataCase
  use ExUnit.Case, async: false

  import MishkaCmsCore.Test.Factory

  alias MishkaCmsBuilder.{AgentKindDocument, Assistant, DocumentSession}
  alias MishkaCmsBuilder.Test.{AgentKind, Assistants}
  alias MishkaCmsCore.Builder.Kind
  alias MishkaCmsCore.Builder.Kind.Info
  alias MishkaCmsCore.Settings
  alias MishkaCmsCore.Test.Installer

  @moduletag :capture_log

  @kind "test.agent"
  @id "asked-1"
  @page "admin:dashboard:runtime:page"

  setup do
    Installer.register!(AgentKind.Plugin, "builder:kinds")
    site = create_site!()
    person = create_user_with_permissions!([@page], site_id: site.id)
    AgentKind.Document.put_site(@id, site.id)

    on_exit(fn ->
      Assistants.forget()
      AgentKind.Document.forget(@id)

      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    %{site: site, person: person}
  end

  defp install(modules), do: Enum.each(modules, &Installer.register!(&1, "builder:rails"))

  defp picks!(site_id, key), do: Settings.put(Assistant.setting(), key, site_id: site_id)

  # THE PERSON'S OPEN SESSION, as their editor page opens it, with the calling process as that page.
  defp opened(person, id \\ @id) do
    {:ok, kind} = Kind.fetch(@kind)
    {:ok, canvas} = MishkaCmsBuilderWeb.Canvas.fetch(Info.editor_canvas!(kind))
    ctx = %{actor: person, site_id: person.site_id, id: id, params: %{}, token: nil}
    {:ok, loaded} = AgentKind.Document.load(ctx)

    {:ok, session} =
      DocumentSession.open(%{
        kind: kind,
        document_module: canvas.document_module(),
        resource_id: id,
        site_id: person.site_id,
        actor_id: person.id,
        document: loaded.document,
        meta: Map.get(loaded, :meta, %{}),
        stamp: loaded.stamp
      })

    :ok = Assistant.seat(session.token, person)
    session
  end

  defp rename(id \\ "fetch", label), do: [%{"kind" => "rename", "id" => id, "label" => label}]

  defp change(session, ask, actor, ops \\ rename("Fetch it")),
    do: DocumentSession.apply_ops(session.token, ops, "Renamed", asked: ask, actor: actor)

  defp untouched?(%{token: token, document: document}) do
    {:ok, now} = DocumentSession.fetch(token)
    now.document == document and now.past == []
  end

  defp through_action(action, args, actor, context) do
    AgentKindDocument
    |> Ash.ActionInput.for_action(action, Map.merge(%{kind: @kind, id: @id}, args),
      actor: actor,
      tenant: actor.site_id,
      context: context
    )
    |> Ash.run_action()
  end

  describe "which assistant a site uses" do
    test "none with none installed, and the only one with no pick", %{site: site, person: person} do
      assert Assistant.pick(@kind, site.id, person) == :none

      install([Assistants.Helper])
      assert {:ok, %{key: "helper"}} = Assistant.pick(@kind, site.id, person)
      assert {:ok, %{key: "helper"}} = Assistant.pick("page", site.id, person)
      assert Assistant.pick("test.chrome", site.id, person) == :none
    end

    test "with two a site picks, each site its own", %{site: site, person: person} do
      other = create_site!()
      install([Assistants.Helper, Assistants.Rival])
      assert Assistant.pick(@kind, site.id, person) == :unpicked

      picks!(site.id, "rival")
      picks!(other.id, "helper")

      assert {:ok, %{key: "rival"}} = Assistant.pick(@kind, site.id, person)
      assert {:ok, %{key: "helper"}} = Assistant.pick(@kind, other.id, nil)
    end

    test "a pick that is not there leaves the site with none, never with another", %{
      site: site,
      person: person
    } do
      install([Assistants.Helper])

      for key <- ["gone", "none"] do
        picks!(site.id, key)
        assert Assistant.pick(@kind, site.id, person) == :unpicked
      end
    end

    test "one that says it is not there for a site is not that site's", %{
      site: site,
      person: person
    } do
      install([Assistants.Helper])
      Assistants.switch_off("helper", site.id)

      assert Assistant.pick(@kind, site.id, person) == :none
      assert {:ok, %{key: "helper"}} = Assistant.pick(@kind, create_site!().id, person)
    end

    test "the setting offers what is installed, and takes the settings permission", %{
      site: site,
      person: person
    } do
      assert Assistant.definitions() == []
      refute Assistant.picks?(person)
      assert {:error, _refused} = Settings.put_as(person, Assistant.setting(), "helper")

      install([Assistants.Helper, Assistants.Rival])
      assert [%{type: :select, options: options}] = Assistant.definitions()
      assert Enum.map(options, &elem(&1, 1)) == ["", "none", "helper", "rival"]

      admin = create_user_with_permissions!(["admin:dashboard:setting"], site_id: site.id)
      assert Assistant.picks?(admin)
      assert {:ok, _written} = Settings.put_as(admin, Assistant.setting(), "helper")
      assert {:ok, %{key: "helper"}} = Assistant.pick(@kind, site.id, person)
    end
  end

  describe "a change the person asked for" do
    setup %{person: person} do
      install([Assistants.Helper])
      %{session: opened(person)}
    end

    test "lands with the switch off as one step named in History, and one undo takes it back", %{
      session: session,
      person: person
    } do
      ops = rename("Fetch it") ++ rename("save", "Keep it")

      assert {:ok, ask} = Assistant.ask(session.token, "helper", person)
      assert {:ok, changed} = change(session, ask, person, ops)

      assert [%{label: "Renamed", agent: "Helper", assistant: "helper"} = row] =
               DocumentSession.entries(changed)

      assert row.actor_id == person.id
      assert row.asked_by.id == person.id
      assert changed.selection == session.selection

      assert {:ok, undone} = DocumentSession.undo(session.token)
      assert undone.document == session.document
    end

    test "is one undo step with the others of its ask, until the person changes something", %{
      session: session,
      person: person
    } do
      {:ok, ask} = Assistant.ask(session.token, "helper", person)
      again = [asked: ask, actor: person]
      {:ok, first} = change(session, ask, person)

      {:ok, both} =
        DocumentSession.apply_ops(session.token, rename("save", "Keep it"), "Named save", again)

      assert [%{id: step_id}] = first.past
      assert [%{id: ^step_id}] = both.past
      assert [%{label: "Renamed; Named save"}] = DocumentSession.entries(both)

      assert {:ok, undone} = DocumentSession.undo(session.token)
      assert undone.document == session.document
      assert {:ok, redone} = DocumentSession.redo(session.token)
      assert redone.document == both.document

      {:ok, _typed} = DocumentSession.apply_op(session.token, hd(rename("Fetch them")))
      {:ok, last} = change(session, ask, person)
      assert length(last.past) == 3

      {:ok, next} = Assistant.ask(session.token, "helper", person)
      {:ok, anew} = change(session, next, person, rename("save", "Save it"))
      assert length(anew.past) == 4
    end

    test "never merges with the person's own typing", %{session: session, person: person} do
      {:ok, _typed} = DocumentSession.apply_op(session.token, hd(rename("Fetch")), now: 0)
      {:ok, ask} = Assistant.ask(session.token, "helper", person)

      opts = [asked: ask, actor: person, now: 1]

      {:ok, _asked} =
        DocumentSession.apply_ops(session.token, rename("Fetch it"), "Renamed", opts)

      {:ok, last} = DocumentSession.apply_op(session.token, hd(rename("Fetch them")), now: 2)

      assert [%{assistant: nil}, %{assistant: "helper"}, %{assistant: nil}] =
               DocumentSession.entries(last)
    end

    test "is held to what the kind keeps from an agent, and to the HEEx an agent may write", %{
      session: session,
      person: person
    } do
      {:ok, ask} = Assistant.ask(session.token, "helper", person)

      assert {:error, "Only a person renames the trigger."} =
               change(session, ask, person, rename("Fetch it") ++ rename("trigger", "Go"))

      script = [
        %{
          "kind" => "set_data",
          "id" => "mail",
          "path" => ["template"],
          "value" => ~S|<p>{System.cmd("id", [])}</p>|
        }
      ]

      assert {:error, _sentence} = change(session, ask, person, script)
      assert {:ok, _hers} = DocumentSession.dry_run(session.token, script, actor: person)

      assert {:error, _sentence} =
               DocumentSession.dry_run(session.token, script, asked: ask, actor: person)

      assert untouched?(session)
    end

    test "is over once it is done, asked anew or its page is gone", %{
      session: session,
      person: person
    } do
      {:ok, first} = Assistant.ask(session.token, "helper", person)
      {:ok, second} = Assistant.ask(session.token, "helper", person)
      assert {:error, sentence} = change(session, first, person)
      assert sentence =~ "no longer being asked for"

      :ok = Assistant.done(second)
      assert {:error, ^sentence} = change(session, second, person)

      test = self()

      {_page, closed} =
        spawn_monitor(fn ->
          :ok = Assistant.seat(session.token, person)
          {:ok, ask} = Assistant.ask(session.token, "helper", person)
          {:ok, _asked} = Assistant.standing(ask, session, person)
          send(test, {:third, ask})
        end)

      assert_receive {:third, third}
      assert_receive {:DOWN, ^closed, :process, _page, :normal}
      assert {:error, ^sentence} = change(session, third, person)
      assert untouched?(session)
    end

    test "is refused for anyone but the person who asked", %{
      session: session,
      person: person,
      site: site
    } do
      colleague = create_user_with_permissions!([@page], site_id: site.id)
      stranger = create_user_with_permissions!([@page], site_id: create_site!().id)
      master = create_user_with_permissions!(["*"])
      {:ok, ask} = Assistant.ask(session.token, "helper", person)

      for other <- [colleague, stranger, master, nil] do
        assert {:error, _over} = change(session, ask, other)
        assert {:error, _over} = Assistant.ask(session.token, "helper", other)
      end

      assert untouched?(session)
    end

    test "is refused for a person of another site, and for one who may not edit", %{
      session: session,
      site: site
    } do
      stranger = create_user_with_permissions!([@page], site_id: create_site!().id)
      reader = create_user_with_permissions!(["admin:dashboard:setting"], site_id: site.id)

      for person <- [stranger, reader] do
        :ok = Assistant.seat(session.token, person)
        assert {:error, sentence} = Assistant.ask(session.token, "helper", person)
        assert sentence =~ "You may not change this document"
      end

      assert untouched?(session)
    end

    test "is refused once the person lost the right to edit", %{session: session, person: person} do
      {:ok, ask} = Assistant.ask(session.token, "helper", person)

      assert {:error, sentence} = change(session, ask, %{person | permissions: []})
      assert sentence =~ "You may not change this document"
    end

    test "is refused on another document, open or not", %{session: session, person: person} do
      {:ok, ask} = Assistant.ask(session.token, "helper", person)
      page = self()

      elsewhere =
        fn ->
          other = opened(person, "asked-2")
          send(page, {:other, other})
          change(other, ask, person)
        end
        |> Task.async()
        |> Task.await()

      assert {:error, _over} = elsewhere
      assert_received {:other, other}
      assert untouched?(other)
    end

    test "is refused when the page may not change the document", %{
      session: session,
      person: person
    } do
      {:ok, ask} = Assistant.ask(session.token, "helper", person)
      :ok = DocumentSession.lock(session.token, "Someone else edits this now.")

      # From the page, and from a job the page started.
      assert {:error, "Someone else edits this now."} = change(session, ask, person)

      assert {:error, "Someone else edits this now."} =
               Task.await(Task.async(fn -> change(session, ask, person) end))

      :ok = DocumentSession.lock(session.token, nil)
      assert {:ok, _changed} = change(session, ask, person)
    end

    test "is not even opened by a page that may not change the document", %{
      session: session,
      person: person
    } do
      :ok = DocumentSession.lock(session.token, "Someone else edits this now.")

      assert {:error, "Someone else edits this now."} =
               Assistant.ask(session.token, "helper", person)

      :ok = DocumentSession.lock(session.token, nil)
      assert {:ok, _ask} = Assistant.ask(session.token, "helper", person)
    end

    test "is refused when the assistant was turned off or replaced in between", %{
      session: session,
      person: person,
      site: site
    } do
      {:ok, ask} = Assistant.ask(session.token, "helper", person)
      Assistants.switch_off("helper", site.id)
      assert {:error, sentence} = change(session, ask, person)
      assert sentence =~ "does not use that assistant now"

      Assistants.forget()
      install([Assistants.Rival])
      picks!(site.id, "rival")
      assert {:error, ^sentence} = change(session, ask, person)
      assert {:error, ^sentence} = Assistant.ask(session.token, "helper", person)
      assert untouched?(session)

      assert {:ok, _ask} = Assistant.ask(session.token, "rival", person)
    end

    test "can only be asked from the person's own page", %{session: session, person: person} do
      asked =
        Task.await(Task.async(fn -> Assistant.ask(session.token, "helper", person) end))

      assert {:error, _over} = asked
      assert {:error, _over} = change(session, "made-up", person)
    end

    test "each ask is told, open or refused", %{session: session, person: person} do
      event = [:mishka_cms, :builder, :assistant, :ask]
      ref = :telemetry_test.attach_event_handlers(self(), [event])

      {:ok, _ask} = Assistant.ask(session.token, "helper", person)
      assert_received {^event, ^ref, %{count: 1}, %{outcome: :open, section: @kind}}

      {:error, _sentence} = Assistant.ask(session.token, "rival", person)
      assert_received {^event, ^ref, %{count: 1}, %{outcome: :refused, assistant: "rival"}}
      :telemetry.detach(ref)
    end
  end

  describe "two people on one record" do
    test "each one's assistant works in that person's editor only", %{person: person, site: site} do
      install([Assistants.Helper])
      colleague = create_user_with_permissions!([@page], site_id: site.id)
      mine = opened(person)
      {:ok, ask} = Assistant.ask(mine.token, "helper", person)
      test = self()

      theirs =
        Task.async(fn ->
          session = opened(colleague)
          {:ok, own} = Assistant.ask(session.token, "helper", colleague)
          send(test, {:theirs, session, own})
          receive do: (:done -> :ok)
        end)

      assert_receive {:theirs, session, own}
      assert {:error, _over} = change(session, ask, person)
      assert {:error, _over} = change(mine, own, colleague)

      assert {:ok, changed} = change(session, own, colleague)
      assert [%{asked_by: %{id: asker}}] = DocumentSession.entries(changed)
      assert asker == colleague.id
      assert untouched?(mine)

      send(theirs.pid, :done)
      Task.await(theirs)
    end
  end

  describe "through the agents' actions" do
    setup %{person: person} do
      install([Assistants.Helper])
      session = opened(person)
      {:ok, ask} = Assistant.ask(session.token, "helper", person)
      %{session: session, context: Assistant.context(ask), ask: ask}
    end

    test "reads, changes, saves and takes back its step with the switch off", %{
      session: session,
      person: person,
      context: context
    } do
      token = session.token
      assert {:ok, %{ops: [_ | _]}} = through_action(:read_kind, %{}, person, context)

      args = %{label: "Renamed", ops: rename("Fetch it")}

      assert {:ok, %{dry_run: true}} =
               through_action(:apply_ops, Map.put(args, :dry_run, true), person, context)

      assert untouched?(session)

      assert {:ok, %{saved: true, step_id: step_id}} =
               through_action(:apply_ops, args, person, context)

      assert {:ok, %{past: [%{id: ^step_id, assistant: "helper"}]}} = DocumentSession.fetch(token)
      assert {1, _document} = AgentKind.Document.stored(@id)

      # The step is the assistant's: an agent of the same name does not reach it.
      hub = %{shared: %{hub: %{client_name: "Helper"}}}

      {:ok, _on} =
        MishkaCmsBuilder.AgentAccess.turn_on(
          {:kind, @kind},
          %{id: @id, site_id: person.site_id},
          person
        )

      assert {:error, refused} = through_action(:undo, %{step_id: step_id}, person, hub)
      assert Exception.message(refused) =~ "not one of your changes"

      assert {:ok, %{undone: ^step_id}} =
               through_action(:undo, %{step_id: step_id}, person, context)
    end

    test "refuses an agent with no ask, a stranger with one, and an ask that is over", %{
      session: session,
      person: person,
      site: site,
      context: context,
      ask: ask
    } do
      args = %{label: "Renamed", ops: rename("Fetch it")}
      colleague = create_user_with_permissions!([@page], site_id: site.id)

      assert {:error, %Ash.Error.Forbidden{} = off} =
               through_action(:apply_ops, args, person, %{})

      assert Exception.message(off) =~ "Agents are off"

      assert {:error, %Ash.Error.Forbidden{}} =
               through_action(:apply_ops, args, colleague, context)

      :ok = Assistant.done(ask)

      assert {:error, %Ash.Error.Forbidden{} = over} =
               through_action(:apply_ops, args, person, context)

      assert Exception.message(over) =~ "no longer being asked for"
      assert untouched?(session)
    end

    test "an ask on one record opens no other", %{person: person, context: context} do
      args = %{id: "asked-2", label: "Renamed", ops: rename("Fetch it")}
      assert {:error, %Ash.Error.Forbidden{}} = through_action(:apply_ops, args, person, context)
    end
  end

  describe "from a job on another node" do
    setup %{person: person} do
      install([Assistants.Helper])
      session = opened(person)
      peer = peer!()
      {:ok, ask} = Assistant.ask(session.token, "helper", person)
      %{session: session, ask: ask, peer: peer}
    end

    # The peer runs the call, this node holds the page and its session.
    defp there(peer, ask, action, args, actor) do
      args = Map.merge(%{kind: @kind, id: @id}, args)
      opts = [actor: actor, tenant: actor.site_id]
      :rpc.call(peer, Assistant, :run, [ask, action, args, opts])
    end

    defp peer! do
      name = ~c"asked#{System.pid()}"

      if not Node.alive?() do
        {_said, 0} = System.cmd("epmd", ["-daemon"])
        {:ok, _net} = Node.start(:"page#{System.pid()}@127.0.0.1", :longnames)
        on_exit(&Node.stop/0)
      end

      {:ok, pid, peer} =
        :peer.start(%{
          name: name,
          host: ~c"127.0.0.1",
          longnames: true,
          args: [~c"-setcookie", Atom.to_charlist(Node.get_cookie())]
        })

      on_exit(fn -> :peer.stop(pid) end)
      :ok = :rpc.call(peer, :code, :add_paths, [:code.get_path()])
      {:ok, _started} = :rpc.call(peer, Application, :ensure_all_started, [:gettext])
      peer
    end

    test "the change lands in the page's session, and only while its ask stands", %{
      session: session,
      person: person,
      site: site,
      ask: ask,
      peer: peer
    } do
      args = %{label: "Renamed", ops: rename("Fetch it")}
      assert {:ok, %{document: _read}} = there(peer, ask, :read_kind, %{}, person)
      assert {:ok, %{saved: true, step_id: step_id}} = there(peer, ask, :apply_ops, args, person)

      assert {:ok, %{past: [%{id: ^step_id, assistant: "helper"}]}} =
               DocumentSession.fetch(session.token)

      colleague = create_user_with_permissions!([@page], site_id: site.id)
      assert {:error, refused} = there(peer, ask, :apply_ops, args, colleague)
      assert Exception.message(refused) =~ "no longer being asked for"

      :ok = Assistant.done(ask)
      assert {:error, over} = there(peer, ask, :apply_ops, args, person)
      assert Exception.message(over) =~ "no longer being asked for"
    end

    test "an ask of a node that is gone, or of none, is over", %{person: person, ask: ask} do
      [random, _here] = String.split(ask, ".")
      gone = random <> "." <> Base.url_encode64("gone@127.0.0.1", padding: false)

      for ask <- [gone, random, "made.up", ""] do
        assert {:error, "This is no longer being asked for here" <> _rest} =
                 Assistant.run(ask, :read_kind, %{kind: @kind, id: @id}, actor: person)
      end
    end
  end
end
