# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindFrameTest.Plugin do
  @moduledoc false
  use MishkaInstaller.Event.Hook, event: "builder:views"
  use Phoenix.Component

  alias MishkaCmsCore.Builder.Descriptor

  @impl MishkaInstaller.Event.Hook
  def call(%{views: views} = payload), do: {:reply, %{payload | views: views ++ [entry(:view)]}}

  def call(%{tabs: [%{kind: :sheet_tab} | _rest] = tabs} = payload),
    do: {:reply, %{payload | tabs: tabs ++ [entry(:sheet_tab)]}}

  def call(%{actions: [%{kind: :context_action} | _rest] = actions} = payload),
    do: {:reply, %{payload | actions: actions ++ [entry(:context_action)]}}

  def call(payload), do: {:reply, payload}

  @doc "The entry it adds to the graph demo kind's editor alone."
  def entry(kind) do
    {:ok, entry} =
      Descriptor.builder(%{
        key: "probe-#{kind}",
        kind: kind,
        label: "Probe",
        priority: 900,
        run: {__MODULE__, :run},
        render: (kind == :view && {__MODULE__, :body}) || nil,
        config: %{on: [:node], shown: {__MODULE__, :shown?}, checked: {__MODULE__, :checked?}},
        editors: ["builder.graph_demo"]
      })

    entry
  end

  @doc "The view's body: the session's view, to show it opened."
  def body(assigns) do
    ~H"""
    <p id="probe-view-body">Probe view of {@session.section}</p>
    """
  end

  @doc """
  Whether the context action shows: on any node of the document but `log`, and, asked as itself
  (`action`), not on `save`.
  """
  def shown?(%{id: "log"}), do: false
  def shown?(%{action: "probe-context_action", id: "save"}), do: false
  def shown?(%{id: id, document: %{nodes: nodes}}), do: Enum.any?(nodes, &(&1.id == id))

  @doc "Whether the context action is checked: on `fetch` alone."
  def checked?(%{id: id}), do: id == "fetch"

  @doc """
  The context action's run: tells the waiting test what it was pressed on; on `mail` it also
  opens a window on that step.
  """
  def run(%{target: {:node, "end"}}), do: {:error, "The probe refuses this one."}

  def run(%{target: {:node, "trigger"}}), do: {:select, {:node, "save"}}

  def run(%{action: action, target: target, ctx: ctx}) do
    if pid = Process.whereis(__MODULE__), do: send(pid, {__MODULE__, action, target, ctx.id})
    opened(target)
  end

  defp opened({:node, "mail"}),
    do: {:window, MishkaCmsBuilder.Test.LineKind.Window, %{from: "mail", to: "log"}}

  defp opened(_target), do: :ok
end

defmodule MishkaCmsBuilderWeb.Live.KindFrameTest.ChoicePlugin do
  @moduledoc false
  use MishkaInstaller.Event.Hook, event: "builder:context:actions"

  alias MishkaCmsCore.Builder.Descriptor

  @impl MishkaInstaller.Event.Hook
  def call(%{actions: actions} = payload) do
    {:ok, loop} =
      Descriptor.builder(%{
        key: "probe-loop",
        kind: :context_action,
        label: "Make it a loop",
        priority: 901,
        run: {__MODULE__, :run},
        config: %{on: [:edge], choices: {__MODULE__, :choices}},
        editors: ["builder.graph_demo"]
      })

    {:ok, colour} =
      Descriptor.builder(%{
        key: "probe-colour",
        kind: :context_action,
        label: "Colour",
        priority: 902,
        run: {__MODULE__, :run},
        config: %{
          on: [:edge],
          choices: {__MODULE__, :choices},
          choices_as: :dots,
          picked: {__MODULE__, :picked}
        },
        editors: ["builder.graph_demo"]
      })

    {:ok, name} =
      Descriptor.builder(%{
        key: "probe-name",
        kind: :context_action,
        label: "Name this path",
        priority: 903,
        run: {__MODULE__, :run},
        config: %{
          on: [:edge],
          input: :text,
          placeholder: "Success, Reject…",
          choices: {__MODULE__, :choices},
          picked: {__MODULE__, :picked}
        },
        editors: ["builder.graph_demo"]
      })

    {:ok, custom} =
      Descriptor.builder(%{
        key: "probe-custom",
        kind: :context_action,
        label: "Custom colour…",
        priority: 904,
        run: {__MODULE__, :run},
        config: %{on: [:edge], input: :colour, picked: {__MODULE__, :picked}},
        editors: ["builder.graph_demo"]
      })

    {:reply, %{payload | actions: actions ++ [loop, colour, name, custom]}}
  end

  @doc """
  The groups a line may loop back to: its source first, then every other group before it, read
  from the document it is handed; `p2` has one and `p4` none.
  """
  def choices(%{action: "probe-loop", id: "p4"}), do: []

  def choices(%{action: "probe-colour"}), do: [{"plain", "Grey", :plain}, {"ok", "Green", :ok}]

  def choices(%{action: "probe-name"}),
    do: [{"success", "Success", :ok}, {"reject", "Reject", :no}, {"otherwise", "Otherwise"}]

  def choices(%{action: "probe-loop", id: id, document: %{edges: edges, containers: groups}}) do
    from = Enum.find_value(edges, &(&1.id == id && &1.from))
    names = Map.new(groups, &{&1.id, &1.label})

    case id do
      "p2" ->
        [{from, names[from]}]

      _many ->
        [{from, names[from]} | for(group <- ["start"], group != from, do: {group, names[group]})]
    end
  end

  @doc "The colour a line has: green on `p2`, its own yellow on `p4`; `p2` is named Paid."
  def picked(%{action: "probe-colour", id: "p2"}), do: "ok"

  def picked(%{action: action, id: "p4"}) when action in ["probe-colour", "probe-custom"],
    do: "#f5d90a"

  def picked(%{action: "probe-name", id: "p2"}), do: "Paid"
  def picked(_target), do: nil

  @doc """
  Tells the waiting test which line and which choice it ran with; the loop back to `work` on `p3`
  asks for the Inspector with the focus in its field instead, and to `start` on `p1` names a
  field no DOM id can be.
  """
  def run(%{action: "probe-loop", target: {:edge, "p3"}, choice: "work"}),
    do: {:inspect, {:edge, "p3"}, "pb-probe-when"}

  def run(%{action: "probe-loop", target: {:edge, "p2"}, choice: "work"}),
    do:
      {:ops, [%{kind: :set_edge, id: "p2", item: %{label: "When ready"}}], "Made it a condition",
       {:inspect, {:edge, "p2"}, "pb-probe-when"}}

  def run(%{action: "probe-name", name: "Ghost"}),
    do:
      {:ops, [%{kind: :set_edge, id: "ghost", item: %{label: "Ghost"}}], "Named nothing",
       {:inspect, {:edge, "ghost"}, "pb-probe-when"}}

  def run(%{action: "probe-name", target: {:edge, id}, name: "Success"}),
    do: {:ops, [%{kind: :set_edge, id: id, item: %{label: "Success"}}], "Named the path"}

  def run(%{action: "probe-loop", target: {:edge, "p1"}, choice: "start"}),
    do: {:inspect, {:edge, "p1"}, "x\"); alert(1"}

  def run(%{action: action, target: target, name: name, colour: colour})
      when is_binary(name) or is_binary(colour) do
    if pid = Process.whereis(__MODULE__),
      do: send(pid, {__MODULE__, action, target, name || colour})

    :ok
  end

  def run(%{action: action, target: target, choice: choice}) do
    if pid = Process.whereis(__MODULE__), do: send(pid, {__MODULE__, action, target, choice})
    :ok
  end
end

defmodule MishkaCmsBuilderWeb.Live.KindFrameTest do
  @moduledoc """
  The frame the workflow editor's second pass builds on: an editor kind's views, History sheet
  tabs and right-press menu come from the builder's own seed and the `builder:views`,
  `builder:sheet:tabs` and `builder:context:actions` registries; a third extension's entry shows
  in the kind it names and not in the page editor; the events the tracks build answer before
  they are built, and a plugin's context action is called with what was pressed.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Dev.GraphDemo
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilderWeb.Live.KindCode
  alias MishkaCmsBuilderWeb.Live.KindFrameTest.ChoicePlugin
  alias MishkaCmsBuilderWeb.Live.KindFrameTest.Plugin
  alias MishkaCmsBuilderWeb.Live.KindParts
  alias MishkaCmsBuilderWeb.Live.KindSheet
  alias MishkaCmsCore.Builder.Descriptor

  @builder "/admin/dashboard/runtime/builder/builder.graph_demo/demo"
  @kind GraphDemo

  defp register!(plugin, event) do
    {:ok, _} =
      Event.write(%{name: plugin, event: event, extension: :mishka_installer, status: :started})

    :ok = EventHandler.do_compile(event, :start, false)
    on_exit(fn -> Event.unregister(:name, plugin, false) end)
  end

  setup do
    register!(GraphDemo.Kinds, "builder:kinds")

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    :ok
  end

  describe "the seeds" do
    test "the views are the kind's own, the sheet opens on History, the menu has the builder's items" do
      assert Enum.map(KindParts.views(@kind, nil), & &1.key) == ~w(canvas outline code)
      assert Enum.all?(KindParts.views(@kind, nil), &(&1.icon && is_nil(&1.render)))
      assert [%{key: "history", render: nil}] = KindParts.sheet_tabs(@kind, nil)

      actions = KindParts.context_actions(@kind, nil)
      on = fn where -> for a <- actions, KindParts.on?(a, where), do: a.key end

      assert on.(:node) == ~w(rename duplicate copy cut paste code group out remove)

      assert on.(:container) ==
               ~w(rename duplicate copy cut paste code group ungroup into out remove)

      assert on.(:edge) == ~w(insert condition reset_route remove)
      assert on.(:canvas) == ~w(paste add_container tidy fit)
    end
  end

  describe "a third extension's entries" do
    setup do
      for event <- ~w(builder:views builder:sheet:tabs builder:context:actions),
          do: register!(Plugin, event)

      :ok
    end

    test "show in the kind they name, after the builder's own" do
      assert List.last(KindParts.views(@kind, nil)).key == "probe-view"
      assert List.last(KindParts.sheet_tabs(@kind, nil)).key == "probe-sheet_tab"

      probe = List.last(KindParts.context_actions(@kind, nil))
      assert probe.key == "probe-context_action"
      assert KindParts.on?(probe, :node)
      refute KindParts.on?(probe, :edge)
    end

    test "and not in the page editor" do
      seed = [Plugin.entry(:view) |> Map.merge(%{key: "canvas", editors: ["page"]})]

      assert :views
             |> MishkaCmsCore.Builder.Events.collect(seed)
             |> Descriptor.for_editor("page")
             |> Enum.map(& &1.key) == ["canvas"]
    end

    test "a view opens from its button, stays in the address and opens again on reload",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)

      view |> element("#pb-kind-view-probe-view") |> render_click()

      assert_patch(view, @builder <> "?view=probe-view")
      assert has_element?(view, "#probe-view-body", "builder.graph_demo")
      refute has_element?(view, "#pb-graph-stage")

      {:ok, again, _html} = live(conn, @builder <> "?view=probe-view")
      assert has_element?(again, "#probe-view-body")

      {:ok, unknown, _html} = live(conn, @builder <> "?view=not-a-view")
      assert has_element?(unknown, "#pb-graph-stage")
    end

    test "a context action's run is called with what was pressed, and its refusal is said",
         %{conn: conn} do
      Process.register(self(), Plugin)
      {:ok, view, _html} = live(conn, @builder)

      render_hook(view, "ctx", %{
        "action" => "probe-context_action",
        "type" => "node",
        "id" => "mail"
      })

      assert_receive {Plugin, "probe-context_action", {:node, "mail"}, "demo"}

      html =
        render_hook(view, "ctx", %{
          "action" => "probe-context_action",
          "type" => "node",
          "id" => "end"
        })

      assert html =~ "The probe refuses this one."
    end

    test "a context action shows only on the parts its shown? lets it, asked with the part and its own key",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)

      keys = fn id ->
        view
        |> element("#pb-graph")
        |> render_hook("graph_ctx_menu", %{"type" => "node", "id" => id})

        assert_reply(view, %{items: items})
        for %{kind: "item", key: key} <- items, do: key
      end

      assert "probe-context_action" in keys.("fetch")
      refute "probe-context_action" in keys.("log")
      refute "probe-context_action" in keys.("save")
      refute "probe-context_action" in keys.("gone")
      assert "rename" in keys.("log")
    end

    test "a press on an item where its menu hides it runs nothing", %{conn: conn} do
      Process.register(self(), Plugin)
      {:ok, view, _html} = live(conn, @builder)

      for {type, id} <- [{"node", "log"}, {"node", "save"}, {"container", "work"}] do
        render_hook(view, "ctx", %{"action" => "probe-context_action", "type" => type, "id" => id})
      end

      refute_received {Plugin, _action, _target, _id}

      render_hook(view, "ctx", %{
        "action" => "probe-context_action",
        "type" => "node",
        "id" => "fetch"
      })

      assert_received {Plugin, "probe-context_action", {:node, "fetch"}, _id}
    end

    test "a context action's window opens with what its run hands it", %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)
      refute has_element?(view, "#pb-kind-window")

      render_hook(view, "ctx", %{
        "action" => "probe-context_action",
        "type" => "node",
        "id" => "mail"
      })

      assert has_element?(view, "#pb-kind-window [data-from=mail][data-to=log]")
    end

    test "an item that asks whether it is checked is a choice, checked or not; the builder's own are not",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)

      flags = fn id ->
        view
        |> element("#pb-graph")
        |> render_hook("graph_ctx_menu", %{"type" => "node", "id" => id})

        assert_reply(view, %{items: items})

        for %{kind: "item", key: key} = item <- items,
            into: %{},
            do: {key, {item.choice, item.checked}}
      end

      assert %{"probe-context_action" => {true, true}, "rename" => {false, false}} =
               flags.("fetch")

      assert %{"probe-context_action" => {true, false}} = flags.("mail")
    end

    test "a context action that chooses a part puts it in the address", %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)

      render_hook(view, "ctx", %{
        "action" => "probe-context_action",
        "type" => "node",
        "id" => "trigger"
      })

      assert_patch(view, @builder <> "?node=save&view=canvas")
      assert has_element?(view, "#pb-graph-node-save.ring-2")
    end
  end

  describe "a context action with choices" do
    setup do
      register!(ChoicePlugin, "builder:context:actions")
      Process.register(self(), ChoicePlugin)
      :ok
    end

    defp loop_item(view, id) do
      view
      |> element("#pb-graph")
      |> render_hook("graph_ctx_menu", %{"type" => "edge", "id" => id})

      assert_reply(view, %{items: items})
      Enum.find(items, &(&1[:key] == "probe-loop"))
    end

    test "the line's menu carries the choices its function gives, source group first",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)

      assert %{choices: [%{id: "work", label: "Do the work"}, %{id: "start", label: "Start"}]} =
               loop_item(view, "p3")

      assert %{choices: [%{id: "work"}]} = loop_item(view, "p2")
      assert %{choices: []} = loop_item(view, "p4")
      assert KindParts.choices(%{key: "insert", config: %{on: [:edge]}}, %{}) == []
    end

    test "an item drawn as dots carries each choice's tone colour and the one picked",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)
      tones = MishkaCmsCore.Builder.Kind.Info.edge_tones(@kind)

      view
      |> element("#pb-graph")
      |> render_hook("graph_ctx_menu", %{"type" => "edge", "id" => "p2"})

      assert_reply(view, %{items: items})
      colour = Enum.find(items, &(&1[:key] == "probe-colour"))
      loop = Enum.find(items, &(&1[:key] == "probe-loop"))

      assert %{as: "dots", picked: "ok", choices: [grey, green]} = colour
      assert grey == %{id: "plain", label: "Grey", colour: tones[:plain].line}
      assert green == %{id: "ok", label: "Green", colour: tones[:ok].line}
      assert %{as: "items", picked: nil, choices: [%{id: "work", colour: nil}]} = loop

      render_hook(view, "ctx", %{
        "action" => "probe-colour",
        "type" => "edge",
        "id" => "p3",
        "choice" => "ok"
      })

      assert_receive {ChoicePlugin, "probe-colour", {:edge, "p3"}, "ok"}

      render_hook(view, "ctx", %{
        "action" => "probe-colour",
        "type" => "edge",
        "id" => "p3",
        "choice" => "pink"
      })

      refute_received {ChoicePlugin, _action, _target, _choice}
    end

    test "a run may choose a line and ask for the Inspector with the focus in one of its fields",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)

      render_hook(view, "ctx", %{
        "action" => "probe-loop",
        "type" => "edge",
        "id" => "p3",
        "choice" => "work"
      })

      assert %{"edge" => "p3"} =
               view |> assert_patch() |> URI.parse() |> Map.get(:query) |> URI.decode_query()

      focus = view |> element("[data-focus-to]") |> render() |> LazyHTML.from_fragment()
      assert LazyHTML.attribute(focus, "data-focus-to") == ["#pb-probe-when"]

      assert [["focus", %{"to" => "#pb-probe-when"}]] =
               focus |> LazyHTML.attribute("phx-mounted") |> hd() |> JSON.decode!()

      render_hook(view, "ctx", %{
        "action" => "probe-loop",
        "type" => "edge",
        "id" => "p1",
        "choice" => "start"
      })

      assert view |> element("[data-focus-to]") |> render() =~ "#pb-probe-when"
    end

    test "a text field item and a colour item, with what they open with and a line's own colour as a dot",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)
      tones = MishkaCmsCore.Builder.Kind.Info.edge_tones(@kind)

      items =
        &(view
          |> element("#pb-graph")
          |> render_hook("graph_ctx_menu", %{"type" => "edge", "id" => &1}))

      items.("p2")
      assert_reply(view, %{items: on_p2})
      name = Enum.find(on_p2, &(&1[:key] == "probe-name"))

      assert %{as: "field", picked: "Paid", placeholder: "Success, Reject…", choices: chips} =
               name

      assert Enum.map(chips, & &1.label) == ["Success", "Reject", "Otherwise"]
      assert Enum.map(chips, & &1.colour) == [tones[:ok].line, tones[:no].line, nil]
      assert %{as: "colour", picked: nil} = Enum.find(on_p2, &(&1[:key] == "probe-custom"))

      items.("p4")
      assert_reply(view, %{items: on_p4})
      assert %{as: "colour", picked: "#f5d90a"} = Enum.find(on_p4, &(&1[:key] == "probe-custom"))
      colour = Enum.find(on_p4, &(&1[:key] == "probe-colour"))

      assert %{picked: "#f5d90a", choices: [_grey, _green, own]} = colour
      assert own == %{id: "#f5d90a", label: "#f5d90a", colour: "#f5d90a", ink: "#000000"}
    end

    test "a run gets the words typed and the colour picked; words or a colour it may not take run nothing",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)
      ctx = &render_hook(view, "ctx", Map.merge(%{"type" => "edge", "id" => "p3"}, &1))

      ctx.(%{"action" => "probe-name", "name" => "  Paid on time  "})
      assert_receive {ChoicePlugin, "probe-name", {:edge, "p3"}, "Paid on time"}

      ctx.(%{"action" => "probe-custom", "colour" => "#E5A50A"})
      assert_receive {ChoicePlugin, "probe-custom", {:edge, "p3"}, "#e5a50a"}

      for refused <- [
            %{"action" => "probe-name", "name" => "   "},
            %{"action" => "probe-name", "name" => String.duplicate("a", 201)},
            %{"action" => "probe-name", "name" => %{"x" => 1}},
            %{"action" => "probe-custom", "colour" => "red"},
            %{"action" => "probe-custom", "colour" => "#e5a50a\" onload=\"x"}
          ] do
        ctx.(refused)
      end

      ctx.(%{"action" => "probe-name", "name" => "Last"})
      assert_receive {ChoicePlugin, "probe-name", {:edge, "p3"}, "Last"}
      refute_received {ChoicePlugin, _action, _target, _said}
    end

    test "a run may change the line as one undo step and then focus a field in the Inspector",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)

      label = fn ->
        Enum.find(live_assigns(view).session.document.edges, &(&1.id == "p2")).label
      end

      before = label.()

      render_hook(view, "ctx", %{
        "action" => "probe-name",
        "type" => "edge",
        "id" => "p2",
        "name" => "Ghost"
      })

      refute has_element?(view, "[data-focus-to]")

      render_hook(view, "ctx", %{
        "action" => "probe-loop",
        "type" => "edge",
        "id" => "p2",
        "choice" => "work"
      })

      assert label.() == "When ready"

      assert %{"edge" => "p2"} =
               view |> assert_patch() |> URI.parse() |> Map.get(:query) |> URI.decode_query()

      assert view |> element("[data-focus-to]") |> render() =~ "#pb-probe-when"

      render_hook(view, "shortcut", %{"key" => "undo"})
      assert label.() == before
    end

    test "a group moved after a line is named is its own undo step, which keeps the name",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)
      state = fn -> live_assigns(view).session end
      label = fn -> Enum.find(state.().document.edges, &(&1.id == "p2")).label end
      place = fn -> Enum.find(state.().document.containers, &(&1.id == "work")) end
      %{x: x, y: y} = place.()

      render_hook(view, "ctx", %{
        "action" => "probe-name",
        "type" => "edge",
        "id" => "p2",
        "name" => "Success"
      })

      assert label.() == "Success"
      named = length(state.().past)

      view
      |> element("#pb-graph")
      |> render_hook("graph_place", %{"id" => "work", "x" => x + 120, "y" => y + 80})

      assert_reply(view, %{ok: true})
      assert length(state.().past) == named + 1
      assert {place.().x, place.().y} == {x + 120, y + 80}

      render_hook(view, "shortcut", %{"key" => "undo"})
      assert {place.().x, place.().y} == {x, y}
      assert label.() == "Success"

      render_hook(view, "shortcut", %{"key" => "undo"})
      refute label.() == "Success"
    end

    test "a pick runs the item with that choice; one it does not offer there runs nothing",
         %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)

      press =
        &render_hook(view, "ctx", Map.merge(%{"action" => "probe-loop", "type" => "edge"}, &1))

      press.(%{"id" => "p3", "choice" => "start"})
      assert_receive {ChoicePlugin, "probe-loop", {:edge, "p3"}, "start"}

      press.(%{"id" => "p3", "choice" => "done"})
      press.(%{"id" => "p2", "choice" => "start"})
      refute_received {ChoicePlugin, _action, _target, _choice}

      press.(%{"id" => "p4"})
      assert_receive {ChoicePlugin, "probe-loop", {:edge, "p4"}, nil}
    end
  end

  describe "the events the second pass builds" do
    defp document(view) do
      {:ok, session} = DocumentSession.resume("builder.graph_demo", "demo", actor(view).id)
      session.document
    end

    test "are answered, and change nothing until they are built", %{conn: conn} do
      {:ok, view, _html} = live(conn, @builder)
      before = document(view)

      for {event, params} <-
            [
              {"open_sheet", %{"tab" => "history"}},
              {"close_sheet", %{}},
              {"toggle_code", %{}},
              {"tree_filter", %{"value" => "work"}},
              {"tree_toggle", %{"id" => "work"}},
              {"tree_select", %{"type" => "container", "id" => "work"}}
            ] ++
              for(
                event <- ~w(history_go draft_save_as snapshot_look snapshot_use snapshot_leave
                          stage_publish preview_toggle code_apply code_discard part_code_apply
                          graph_insert graph_splice graph_add_after graph_quick_add graph_copy
                          graph_paste graph_duplicate tree_rename tree_drop),
                do: {event, %{}}
              ) do
        assert is_binary(render_hook(view, event, params)), event
      end

      assert render(view) =~ "pb-root"
      assert document(view) == before
    end
  end

  test "the stub parts take their final attributes and draw nothing yet" do
    for {component, assigns} <- [
          {&KindSheet.sheet/1, %{tabs: [], ctx: %{}, kind: @kind}},
          {&KindCode.drawer/1, %{}}
        ] do
      assert render_component(component, assigns) == ""
    end
  end
end
