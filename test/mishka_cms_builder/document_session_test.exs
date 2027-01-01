# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.DocumentSessionTest do
  @moduledoc """
  The document session, on a graph kind: one funnel for every change, undo and redo through the
  history store, selection, and the page editor's store, topic and plugin seams.
  """
  use MishkaCmsCore.DataCase, async: false

  alias MishkaCmsBuilder.Dev.GraphDemo
  alias MishkaCmsBuilder.EditorSession
  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.States.EditorHistoryState
  alias MishkaCmsBuilder.Test.Plugins.BuilderGraphLanding
  alias MishkaCmsBuilder.Test.Plugins.BuilderGraphProbe
  alias MishkaCmsBuilder.Test.Plugins.BuilderGraphVeto
  alias MishkaInstaller.Event.{Event, EventHandler}

  @moduletag :unit

  setup do
    for {plugin, event} <- [
          {BuilderGraphLanding, "builder:node:before_rename"},
          {BuilderGraphProbe, "builder:node:after_rename"},
          {BuilderGraphVeto, "builder:node:before_remove_node"}
        ] do
      {:ok, _} =
        Event.write(%{name: plugin, event: event, extension: :mishka_installer, status: :started})

      :ok = EventHandler.do_compile(event, :start, false)
      on_exit(fn -> Event.unregister(:name, plugin, false) end)
    end

    {:ok, %{document: graph}} = GraphDemo.Document.load(%{id: "demo"})

    {:ok, extra} =
      Graph.builder(%{graph | nodes: graph.nodes ++ [%{id: "keep", container: "done"}]})

    {:ok, session} =
      DocumentSession.open(%{
        kind: GraphDemo,
        document_module: MishkaCmsBuilder.Document.Graph,
        resource_id: "demo",
        actor_id: "actor-1",
        document: extra
      })

    on_exit(fn -> DocumentSession.close(session.token) end)
    %{session: session, token: session.token}
  end

  defp document(token) do
    {:ok, session} = DocumentSession.fetch(token)
    session.document
  end

  describe "open/1" do
    test "stores a session under the kind's key, on the page editor's store", %{token: token} do
      assert {:ok, %DocumentSession{section: "builder.graph_demo", view: :canvas, revision: 0}} =
               DocumentSession.fetch(token)

      assert {:ok, %{token: ^token}} =
               DocumentSession.resume("builder.graph_demo", "demo", "actor-1")

      assert DocumentSession.resume("builder.graph_demo", "demo", "someone-else") == :error
      assert DocumentSession.fetch(EditorSession.generate_token()) == :error
    end

    test "refuses a document that does not hold together" do
      assert {:error, _errors} =
               DocumentSession.build(%{
                 kind: GraphDemo,
                 document_module: MishkaCmsBuilder.Document.Graph,
                 document: %{nodes: [%{id: "n", container: "x"}]}
               })
    end
  end

  describe "apply_op/3" do
    test "changes the graph, selects what it made, announces it and can be undone", %{
      token: token
    } do
      :ok = DocumentSession.subscribe(token)

      assert {:ok, session} =
               DocumentSession.apply_op(token, %{
                 "kind" => "add_node",
                 "container" => "work",
                 "item" => %{"id" => "new", "label" => "New"}
               })

      assert session.selection == {:node, "new"}
      assert session.revision == 1 and session.dirty?
      assert [%{label: "Added a node"}] = session.past
      assert_received {:builder_session, ^token, {:op_applied, :add_node}}

      assert {:ok, undone} = DocumentSession.undo(token)
      assert Graph.get(undone.document, "new") == nil
      assert undone.selection == nil

      assert {:ok, redone} = DocumentSession.redo(token)
      assert %Graph.Node{label: "New"} = Graph.get(redone.document, "new")
    end

    test "a refused op changes nothing and announces nothing", %{token: token} do
      :ok = DocumentSession.subscribe(token)
      {:ok, before} = DocumentSession.fetch(token)

      for params <- [
            %{"kind" => "explode"},
            %{"kind" => "move_node", "id" => "ghost", "container" => "work"},
            %{"kind" => "add_edge", "item" => %{"from" => "work", "to" => "nothing"}},
            %{"kind" => "remove_container", "id" => "work"}
          ] do
        assert {:error, _reason} = DocumentSession.apply_op(token, params)
      end

      assert DocumentSession.fetch(token) == {:ok, before}
      assert EditorHistoryState.count(token) == 0
      refute_received {:builder_session, ^token, _message}
    end

    test "the kind's own check refuses with its sentence", %{token: token} do
      assert {:error, "Move or remove its nodes first."} =
               DocumentSession.apply_op(token, %{kind: :remove_container, id: "work"})

      assert {:ok, _session} = DocumentSession.apply_op(token, %{kind: :remove_node, id: "end"})
    end

    test "a before_ plugin vetoes, and the graph keeps the node", %{token: token} do
      assert {:error, "This node is kept by a plugin."} =
               DocumentSession.apply_op(token, %{kind: :remove_node, id: "keep"})

      assert %Graph.Node{} = Graph.get(document(token), "keep")
    end

    test "is announced to after_ plugins with the kind's key", %{token: token} do
      {:ok, _session} =
        DocumentSession.apply_op(token, %{kind: :rename, id: "fetch", label: "Get"})

      assert_received {BuilderGraphProbe,
                       %{
                         token: ^token,
                         section: "builder.graph_demo",
                         kind: :rename,
                         node_id: "fetch"
                       }}
    end

    test "two writers do not lose an edit", %{token: token} do
      BuilderGraphLanding.land(fn ->
        {:ok, _} = DocumentSession.apply_op(token, %{kind: :place, id: "done", x: 900, y: 400})
      end)

      {:ok, _session} =
        DocumentSession.apply_op(token, %{kind: :rename, id: "fetch", label: "Get"})

      assert_received {BuilderGraphLanding, :asked}
      assert_received {BuilderGraphLanding, :asked}, "the rename was not tried again"

      graph = document(token)
      assert Graph.get(graph, "fetch").label == "Get"
      assert %{x: 900, y: 400} = Graph.get(graph, "done")

      assert {:ok, %{past: [%{kind: :rename}, %{kind: :place}]}} = DocumentSession.fetch(token)
    end

    test "is measured, refused or applied", %{token: token} do
      ref =
        :telemetry_test.attach_event_handlers(self(), [
          [:mishka_cms, :document_session, :apply, :stop]
        ])

      on_exit(fn -> :telemetry.detach(ref) end)

      DocumentSession.apply_op(token, %{kind: :rename, id: "ghost", label: "x"})
      DocumentSession.apply_op(token, %{kind: :rename, id: "fetch", label: "Get"})

      assert_received {[:mishka_cms, :document_session, :apply, :stop], ^ref, _measures,
                       %{section: "builder.graph_demo", op: :rename, outcome: :refused}}

      assert_received {[:mishka_cms, :document_session, :apply, :stop], ^ref, _measures,
                       %{section: "builder.graph_demo", op: :rename, outcome: :applied}}
    end
  end

  describe "lock/2" do
    test "a locked page changes nothing until it is unlocked; another page is not locked",
         %{token: token} do
      rename = %{"kind" => "rename", "id" => "fetch", "label" => "Locked"}
      before = Graph.get(document(token), "fetch").label

      :ok = DocumentSession.lock(token, "You are watching.")
      assert DocumentSession.locked(token) == "You are watching."

      assert {:error, "You are watching."} = DocumentSession.apply_op(token, rename)
      assert {:error, "You are watching."} = DocumentSession.apply_ops(token, [rename], "Run")
      assert {:error, "You are watching."} = DocumentSession.undo(token)
      assert {:error, "You are watching."} = DocumentSession.go_to(token, 0)
      assert Graph.get(document(token), "fetch").label == before

      page = self()

      other =
        Task.async(fn ->
          {DocumentSession.locked(token), DocumentSession.apply_op(token, rename, page: page)}
        end)

      assert {nil, {:error, "You are watching."}} = Task.await(other)

      :ok = DocumentSession.lock(token, nil)
      assert {:ok, _session} = DocumentSession.apply_op(token, rename)
      assert Graph.get(document(token), "fetch").label == "Locked"
    end
  end

  describe "apply_ops/4" do
    test "announces builder:node:after_<op> for each op of the run once it is stored",
         %{token: token} do
      assert {:ok, _session} =
               DocumentSession.apply_ops(
                 token,
                 [
                   %{"kind" => "rename", "id" => "fetch", "label" => "One"},
                   %{"kind" => "rename", "id" => "keep", "label" => "Two"}
                 ],
                 "Two names"
               )

      assert_received {BuilderGraphProbe,
                       %{
                         node_id: "fetch",
                         op: %{kind: :rename},
                         run: %{ref: ref, label: "Two names"}
                       }}

      assert_received {BuilderGraphProbe, %{node_id: "keep", run: %{ref: ^ref}}}

      assert {:error, _refused} =
               DocumentSession.apply_ops(
                 token,
                 [
                   %{"kind" => "rename", "id" => "fetch", "label" => "Three"},
                   %{"kind" => "remove_node", "id" => "keep"}
                 ],
                 "Refused"
               )

      refute_received {BuilderGraphProbe, %{run: %{label: "Refused"}}}
    end

    test "is one undo step, and one refusal refuses the run", %{token: token} do
      assert {:ok, session} =
               DocumentSession.apply_ops(
                 token,
                 [
                   %{kind: :add_container, item: %{id: "more"}},
                   %{kind: :add_node, container: "more", item: %{id: "inner"}}
                 ],
                 "Added a group with a step"
               )

      assert [%{label: "Added a group with a step"}] = session.past
      assert session.selection == {:node, "inner"}

      assert {:error, _reason} =
               DocumentSession.apply_ops(
                 token,
                 [%{kind: :rename, id: "fetch", label: "x"}, %{kind: :remove_node, id: "keep"}],
                 "Two"
               )

      assert Graph.get(document(token), "fetch").label != "x"

      {:ok, undone} = DocumentSession.undo(token)
      assert Graph.get(undone.document, "more") == nil
      assert Graph.get(undone.document, "inner") == nil
    end
  end

  describe "typing one field" do
    defp condition(token, edge, value, label \\ "Changed the pipe's condition"),
      do:
        DocumentSession.apply_ops(
          token,
          [%{"kind" => "set_data", "id" => edge, "path" => ["condition"], "value" => value}],
          label
        )

    test "a pause of two seconds or less is one row, a longer one starts another", %{token: token} do
      typed = fn value, now ->
        DocumentSession.apply_ops(
          token,
          [%{"kind" => "set_data", "id" => "p1", "path" => ["condition"], "value" => value}],
          "Changed the pipe's condition",
          now: now
        )
      end

      {:ok, _session} = typed.("a", 10_000)
      {:ok, _session} = typed.("ab", 12_000)
      assert {:ok, %{past: [_one]}} = DocumentSession.fetch(token)

      {:ok, _session} = typed.("abc", 14_001)
      assert {:ok, %{past: [_two, _one]}} = DocumentSession.fetch(token)
    end

    test "edits of one field of one item in a row are one undo step and one row",
         %{token: token} do
      before = document(token)

      for text <- ~w(a ab abc), do: {:ok, _session} = condition(token, "p1", text)

      {:ok, session} = DocumentSession.fetch(token)
      assert [%{label: "Changed the pipe's condition"}] = session.past
      assert length(DocumentSession.entries(session)) == 1
      assert Graph.get(document(token), "p1").data["condition"] == "abc"

      {:ok, undone} = DocumentSession.undo(token)
      assert undone.document == before
      assert undone.past == []
    end

    test "another item, another field or an undo between them starts a new step",
         %{token: token} do
      {:ok, _session} = condition(token, "p1", "a")
      {:ok, _session} = condition(token, "p2", "b")
      {:ok, _session} = condition(token, "p1", "ab")

      {:ok, _session} =
        DocumentSession.apply_ops(
          token,
          [%{"kind" => "set_data", "id" => "p1", "path" => ["max_visits"], "value" => 2}],
          "Changed the cap"
        )

      {:ok, session} = DocumentSession.fetch(token)
      assert length(session.past) == 4

      {:ok, _undone} = DocumentSession.undo(token)
      {:ok, _session} = condition(token, "p1", "abc")
      {:ok, session} = DocumentSession.fetch(token)
      assert length(session.past) == 4
    end

    test "a run over two items is a step of its own", %{token: token} do
      ops = fn value ->
        for edge <- ~w(p1 p2),
            do: %{"kind" => "set_data", "id" => edge, "path" => ["condition"], "value" => value}
      end

      {:ok, _session} = DocumentSession.apply_ops(token, ops.("a"), "Both")
      {:ok, session} = DocumentSession.apply_ops(token, ops.("b"), "Both")
      assert length(session.past) == 2
    end

    test "a run of several ops on one item that names its field merges as typing that field",
         %{token: token} do
      before = document(token)

      saved = fn value ->
        [
          %{"kind" => "set_edge", "id" => "p1", "item" => %{"label" => value}},
          %{"kind" => "set_data", "id" => "p1", "path" => ["condition"], "value" => value},
          %{"kind" => "set_data", "id" => "p1", "path" => ["name"], "value" => value}
        ]
      end

      for text <- ~w(a ab abc) do
        {:ok, _session} =
          DocumentSession.apply_ops(token, saved.(text), "Changed the pipe's condition",
            field: "condition"
          )
      end

      {:ok, session} = DocumentSession.fetch(token)
      assert [%{label: "Changed the pipe's condition"}] = session.past
      assert Graph.get(document(token), "p1").data["condition"] == "abc"

      {:ok, _session} = DocumentSession.apply_ops(token, saved.("x"), "Without a field")
      {:ok, session} = DocumentSession.fetch(token)
      assert length(session.past) == 2

      {:ok, _undone} = DocumentSession.undo(token)
      {:ok, undone} = DocumentSession.undo(token)
      assert undone.document == before
    end

    test "a run that puts the whole document in place and names its field merges as typing that field",
         %{token: token} do
      whole = fn label ->
        graph = document(token)
        [first | rest] = graph.containers

        [
          %{
            "kind" => "replace",
            "graph" => %{graph | containers: [%{first | label: label} | rest]}
          }
        ]
      end

      for text <- ~w(a ab abc) do
        {:ok, _session} = DocumentSession.apply_ops(token, whole.(text), "Name", field: "name")
      end

      {:ok, session} = DocumentSession.fetch(token)
      assert [%{label: "Name"}] = session.past

      {:ok, _session} = DocumentSession.apply_ops(token, whole.("x"), "Other", field: "other")
      {:ok, _session} = DocumentSession.apply_ops(token, whole.("y"), "No field")
      {:ok, session} = DocumentSession.fetch(token)
      assert length(session.past) == 3
    end

    test "a run that names a field but touches two items is a step of its own",
         %{token: token} do
      ops = fn value ->
        for edge <- ~w(p1 p2),
            do: %{"kind" => "set_data", "id" => edge, "path" => ["condition"], "value" => value}
      end

      {:ok, _session} = DocumentSession.apply_ops(token, ops.("a"), "Both", field: "condition")
      {:ok, session} = DocumentSession.apply_ops(token, ops.("b"), "Both", field: "condition")
      assert length(session.past) == 2
    end
  end

  test "a rename says the new name once, another change names its part", %{token: token} do
    {:ok, _session} =
      DocumentSession.apply_op(token, %{"kind" => "rename", "id" => "fetch", "label" => "One"})

    {:ok, session} =
      DocumentSession.apply_op(token, %{
        "kind" => "set_data",
        "id" => "fetch",
        "path" => ["url"],
        "value" => "/x"
      })

    assert [%{target: "One"}, %{label: "Renamed to" <> _name, target: nil}] =
             DocumentSession.entries(session)
  end

  describe "note/3" do
    test "a note is a row among the steps by its time, which undo, redo and go_to pass over",
         %{token: token} do
      {:ok, _session} =
        DocumentSession.apply_op(token, %{"kind" => "rename", "id" => "fetch", "label" => "One"})

      {:ok, _session} = DocumentSession.note(token, "Renamed to Walk D")

      {:ok, session} =
        DocumentSession.apply_op(token, %{"kind" => "rename", "id" => "save", "label" => "Two"})

      assert [
               %{index: 2, label: _, current?: true},
               %{index: nil, label: "Renamed to Walk D", current?: false, undone?: false},
               %{index: 1}
             ] = DocumentSession.entries(session)

      {:ok, _undone} = DocumentSession.undo(token)
      {:ok, undone} = DocumentSession.undo(token)
      assert undone.past == []
      assert Graph.get(undone.document, "fetch").label != "One"

      assert [%{index: 2, undone?: true}, %{index: nil}, %{index: 1, undone?: true}] =
               DocumentSession.entries(undone)

      {:ok, back} = DocumentSession.go_to(token, 2)
      assert length(back.past) == 2
      assert Enum.count(DocumentSession.entries(back), &is_nil(&1.index)) == 1
    end
  end

  test "note/3 keeps the newest 50 rows and says each on telemetry", %{token: token} do
    ref =
      :telemetry_test.attach_event_handlers(self(), [[:mishka_cms, :document_session, :noted]])

    on_exit(fn -> :telemetry.detach(ref) end)

    for n <- 1..55, do: {:ok, _session} = DocumentSession.note(token, "Renamed to #{n}")

    {:ok, session} = DocumentSession.fetch(token)
    assert length(session.notes) == 50
    assert hd(session.notes).label == "Renamed to 55"
    assert List.last(session.notes).label == "Renamed to 6"

    assert_received {[:mishka_cms, :document_session, :noted], ^ref, %{count: 1},
                     %{section: "builder.graph_demo"}}
  end

  describe "entries/1 and go_to/2" do
    defp three_edits(token) do
      for {id, label} <- [{"fetch", "One"}, {"save", "Two"}, {"mail", "Three"}] do
        {:ok, _session} =
          DocumentSession.apply_op(token, %{"kind" => "rename", "id" => id, "label" => label})
      end

      {:ok, session} = DocumentSession.fetch(token)
      session
    end

    defp label(token, id), do: Graph.get(document(token), id).label

    test "three changes are three rows, newest first, the newest the current one", %{
      token: token
    } do
      rows = token |> three_edits() |> DocumentSession.entries()

      assert Enum.map(rows, & &1.index) == [3, 2, 1]
      assert Enum.map(rows, & &1.current?) == [true, false, false]
      assert Enum.all?(rows, &(&1.actor_id == "actor-1" and match?(%DateTime{}, &1.at)))
      refute Enum.any?(rows, & &1.undone?)
    end

    test "going back to a row gives the document after it, and redo still works", %{
      token: token
    } do
      three_edits(token)

      ref =
        :telemetry_test.attach_event_handlers(self(), [[:mishka_cms, :builder, :history, :go]])

      assert {:ok, session} = DocumentSession.go_to(token, 1)
      assert label(token, "fetch") == "One"
      refute label(token, "save") == "Two"

      assert_received {[:mishka_cms, :builder, :history, :go], ^ref, %{steps: 2},
                       %{from: 3, to: 1, section: "builder.graph_demo"}}

      assert [%{index: 3, undone?: true}, %{index: 2, undone?: true}, %{index: 1, current?: true}] =
               DocumentSession.entries(session)

      assert {:ok, _session} = DocumentSession.redo(token)
      assert label(token, "save") == "Two"

      assert {:ok, _session} = DocumentSession.go_to(token, 3)
      assert label(token, "mail") == "Three"
    end

    test "going across several rows is one write, one broadcast and one revision", %{
      token: token
    } do
      %{revision: revision} = three_edits(token)
      :ok = DocumentSession.subscribe(token)

      assert {:ok, back} = DocumentSession.go_to(token, 0)
      assert_received {:builder_session, ^token, {:history, :undo}}
      refute_received {:builder_session, ^token, _second}
      assert back.revision == revision + 1
      assert {back.past, length(back.future)} == {[], 3}

      assert {:ok, again} = DocumentSession.go_to(token, 3)
      assert_received {:builder_session, ^token, {:history, :redo}}
      refute_received {:builder_session, ^token, _second}
      assert again.revision == revision + 2
      assert label(token, "mail") == "Three"

      assert {:ok, undone} = DocumentSession.undo(token)
      assert label(token, "save") == "Two"
      refute label(token, "mail") == "Three"
      assert {length(undone.past), length(undone.future)} == {2, 1}
    end

    test "a new change after going back drops the undone rows", %{token: token} do
      three_edits(token)
      {:ok, _session} = DocumentSession.go_to(token, 1)

      {:ok, session} =
        DocumentSession.apply_op(token, %{"kind" => "rename", "id" => "log", "label" => "New"})

      assert Enum.map(DocumentSession.entries(session), & &1.index) == [2, 1]
    end

    test "0 undoes every step; an index past the end stops there", %{token: token} do
      three_edits(token)

      assert {:ok, %{past: []}} = DocumentSession.go_to(token, 0)
      assert {:ok, %{future: []} = session} = DocumentSession.go_to(token, 99)
      assert length(session.past) == 3
    end
  end

  describe "the draft stamp" do
    test "a save keeps the stamp it answers, and one without a stamp keeps the session's", %{
      token: token
    } do
      {:ok, _session} = DocumentSession.apply_op(token, %{kind: :remove_node, id: "end"})

      assert {:ok, %{stamp: 4, dirty?: false}} =
               DocumentSession.mark_saved(token, saved: %{saved_at: DateTime.utc_now(), stamp: 4})

      assert {:ok, %{stamp: 4}} =
               DocumentSession.mark_saved(token, saved: %{saved_at: DateTime.utc_now()})
    end

    test "adopting a document takes its stamp; the same document takes only the stamp", %{
      token: token
    } do
      {:ok, %{document: document}} = DocumentSession.fetch(token)
      {:ok, edited} = DocumentSession.apply_op(token, %{kind: :remove_node, id: "end"})

      assert {:ok, %{stamp: 7, past: [_step], dirty?: true}} =
               DocumentSession.adopt(token, edited.document, stamp: 7)

      assert {:ok, %{stamp: 8, past: [], dirty?: false, document: ^document}} =
               DocumentSession.adopt(token, document, stamp: 8)

      assert {:ok, %{stamp: 8}} = DocumentSession.adopt(token, document, stamp: nil)
    end
  end

  describe "select/3, set_view/2 and set_zoom/2" do
    test "select only what is there, as what it is", %{token: token} do
      assert {:ok, %{selection: {:container, "work"}}} =
               DocumentSession.select(token, {:container, "work"})

      assert {:ok, %{selection: {:node, "fetch"}}} =
               DocumentSession.select(token, {:node, "fetch"})

      assert {:ok, %{selection: nil}} = DocumentSession.select(token, {:node, "work"})
      assert {:ok, %{selection: nil}} = DocumentSession.select(token, {:edge, "ghost"})
    end

    test "a removed selection is dropped", %{token: token} do
      {:ok, _session} = DocumentSession.select(token, {:node, "end"})

      assert {:ok, %{selection: nil}} =
               DocumentSession.apply_op(token, %{kind: :remove_node, id: "end"})
    end

    test "a view the kind lacks and a zoom past its range are kept inside", %{token: token} do
      assert {:ok, %{view: :outline}} = DocumentSession.set_view(token, "outline")
      assert {:ok, %{view: :canvas}} = DocumentSession.set_view(token, "timeline")
      assert {:ok, %{zoom: 130}} = DocumentSession.set_zoom(token, 400)
      assert {:ok, %{zoom: 60}} = DocumentSession.set_zoom(token, 10)
    end
  end
end
