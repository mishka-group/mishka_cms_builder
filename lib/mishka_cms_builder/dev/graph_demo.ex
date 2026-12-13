# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Dev.GraphDemo.Document do
  @moduledoc """
  The document of `MishkaCmsBuilder.Dev.GraphDemo`: a small graph with no record behind it, so
  the graph editor can be opened and tried with no extension that has a graph of its own.

  `load/1` answers the same four-container graph for any id, and `save/2` writes nowhere, so the
  kind says `persists false`. An id that starts with `many` (`/…/builder.graph_demo/many`) opens
  the large seed instead (`many/0`): 100 containers, 300 nodes and 150 edges, tidied, the same
  every time, for the editor's performance walk. An edit lives only in the editing session store
  (`MishkaCmsBuilder.States.EditorSessionState`, an ETS table): the same admin reopening the
  same id resumes it, a session untouched for 24 hours is swept, and a restart loses it. `check/3`
  holds one rule of the kind's own, so a kind's refusal can be seen: a container that still holds
  nodes is not removed. `entries/1` is its small library, `new_node/3` turns an entry into a node,
  `code/2` is the graph as JSON that `from_code/3` reads back, `part_code/3` a card's or a node's
  own JSON, `snapshot/2` the live version (the graph as it loads), `publish/3` says it keeps
  nothing, and `preview/4` says each node's name in turn on its own topic. Like every kind's callback, each one is handed the document
  as plain maps, the shape `load/1` answers with `MishkaCmsBuilder.Graph.dump/1`.
  """
  @behaviour MishkaCmsCore.Builder.Kind.Document

  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsCore.Localized

  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Layout

  @impl true
  def load(%{id: "many" <> _rest} = ctx) do
    {:ok,
     %{
       document: many() |> Layout.tidy() |> Graph.dump(),
       title: Localized.plain("default", gettext_noop("Graph demo {$id}"), id: ctx.id),
       crumbs: [{gettext("Builder"), "/admin/dashboard"}],
       back: "/admin/dashboard"
     }}
  end

  def load(ctx) do
    {:ok, graph} =
      Graph.builder(%{
        containers: [
          %{id: "start", label: gettext("Start"), badge: gettext("in order")},
          %{id: "work", label: gettext("Do the work"), badge: gettext("in order")},
          %{
            id: "check",
            label: gettext("Check"),
            badge: gettext("together"),
            note: gettext("Runs both at once.")
          },
          %{id: "done", label: gettext("Done"), badge: gettext("in order")}
        ],
        nodes: [
          %{
            id: "trigger",
            container: "start",
            type: "trigger",
            label: gettext("A form is sent"),
            line: gettext("Trigger")
          },
          %{
            id: "fetch",
            container: "work",
            type: "http",
            label: gettext("Fetch the order"),
            line: gettext("HTTP request")
          },
          %{
            id: "save",
            container: "work",
            type: "record",
            label: gettext("Save the order"),
            line: gettext("Record")
          },
          %{
            id: "mail",
            container: "check",
            type: "email",
            label: gettext("Email the buyer"),
            line: gettext("Email")
          },
          %{
            id: "log",
            container: "check",
            type: "log",
            label: gettext("Write a log line"),
            line: gettext("Log")
          },
          %{
            id: "end",
            container: "done",
            type: "end",
            label: gettext("Finish"),
            line: gettext("End")
          }
        ],
        edges: [
          %{id: "p1", from: "start", to: "work"},
          %{id: "p2", from: "work", to: "check", tone: :ok, label: gettext("saved")},
          %{id: "p3", from: "work", to: "done", tone: :no, label: gettext("failed")},
          %{
            id: "p4",
            from: "check",
            to: "work",
            tone: :loop,
            label: gettext("retry · 3×"),
            max_visits: 3
          }
        ]
      })

    {:ok,
     %{
       document: graph |> Layout.tidy() |> Graph.dump(),
       title: Localized.plain("default", gettext_noop("Graph demo {$id}"), id: ctx.id),
       crumbs: [{gettext("Builder"), "/admin/dashboard"}],
       back: "/admin/dashboard"
     }}
  end

  @doc """
  The large seed: 100 containers, 300 nodes (three in each) and 150 edges, each from a container
  to one up to twelve places on, a third of them labelled. Built the same every time.
  """
  @spec many() :: Graph.t()
  def many do
    containers =
      for i <- 1..100, do: %{id: "g#{i}", label: "Group #{i}", badge: gettext("in order")}

    nodes =
      for i <- 1..300,
          do: %{
            id: "s#{i}",
            container: "g#{rem(i - 1, 100) + 1}",
            type: "log",
            label: "Step #{i}",
            line: gettext("Log")
          }

    edges =
      1..400
      |> Enum.map(fn i ->
        from = rem(i * 7, 100) + 1
        {i, from, rem(from + rem(i * 13, 12), 100) + 1}
      end)
      |> Enum.uniq_by(fn {_i, from, to} -> {from, to} end)
      |> Enum.take(150)
      |> Enum.map(fn {i, from, to} ->
        %{id: "p#{i}", from: "g#{from}", to: "g#{to}", label: rem(i, 3) == 0 && "pipe #{i}"}
      end)
      |> Enum.map(fn
        %{label: false} = edge -> Map.delete(edge, :label)
        edge -> edge
      end)

    {:ok, graph} = Graph.builder(%{containers: containers, nodes: nodes, edges: edges})
    graph
  end

  @impl true
  def save(_document, _ctx), do: {:ok, %{saved_at: DateTime.utc_now(), problems: []}}

  @impl true
  def check(%{kind: :remove_container, id: id}, %{nodes: nodes}, _ctx) do
    case Enum.any?(nodes, &(&1.container == id)) do
      false -> :ok
      true -> {:error, gettext("Move or remove its nodes first.")}
    end
  end

  def check(%{kind: :move_node, id: "trigger"}, _graph, _ctx),
    do: {:error, gettext("The trigger stays at the start.")}

  def check(_op, _graph, _ctx), do: :ok

  @doc """
  What the demo finds wrong: a Wait step has no time set (pinned to it), and a group with no step
  in it does nothing.
  """
  @impl true
  def problems(%{nodes: nodes, containers: containers}, _ctx) do
    waits =
      for %{type: "delay", id: id} <- nodes,
          do: %{message: gettext("Set how long this step waits."), level: :warning, node: id}

    held = MapSet.new(nodes, & &1.container)

    empty =
      for %{id: id, label: label} <- containers,
          not MapSet.member?(held, id),
          do: %{message: gettext("{$group} has no step.", group: label || id), level: :error}

    waits ++ empty
  end

  @impl true
  def new_node(entry, _graph, _ctx),
    do: {:ok, %{type: entry.type, label: entry.label, line: entry[:line] || entry.label}}

  @impl true
  def code(document, _ctx), do: Jason.encode!(document, pretty: true)

  @doc """
  The Code view's text read back: JSON, cast with `MishkaCmsBuilder.Graph.builder/1`. Text that is
  not JSON is one finding on the line where reading stopped; a graph that does not hold together is
  one finding per field.
  """
  @impl true
  def from_code(text, _document, _ctx) do
    with {:ok, data} when is_map(data) <- Jason.decode(text),
         {:ok, graph} <- Graph.builder(data) do
      {:ok, Graph.dump(graph)}
    else
      {:error, %Jason.DecodeError{position: position}} ->
        {:error, [not_json(text, position)]}

      {:ok, _other} ->
        {:error, [%{message: gettext("The code is one JSON object."), line: 1, target: nil}]}

      {:error, errors} ->
        {:error, Enum.map(List.wrap(errors), &%{message: message(&1), line: nil, target: nil})}
    end
  end

  defp not_json(text, position) do
    line =
      text
      |> binary_part(0, min(position, byte_size(text)))
      |> String.split("\n")
      |> length()

    %{message: gettext("This is not JSON from here on."), line: line, target: nil}
  end

  defp message(%{message: message, field: field}),
    do: gettext("{$field}: {$message}", field: field, message: message)

  defp message(%{message: message}), do: message
  defp message(_error), do: gettext("The graph does not hold together.")

  @doc "A card's or a node's own code: its fields as JSON. An edge has none here."
  @impl true
  def part_code({type, id}, document, _ctx) when type in [:node, :container] do
    case Enum.find(Map.fetch!(document, plural(type)), &(&1.id == id)) do
      nil -> :none
      item -> {:ok, Jason.encode!(item, pretty: true)}
    end
  end

  def part_code(_target, _document, _ctx), do: :none

  @doc "A part's code read back: the demo lets its label change, as one rename."
  @impl true
  def from_part_code({_type, id}, text, _document, _ctx) do
    case Jason.decode(text) do
      {:ok, %{"label" => label}} when is_binary(label) ->
        {:ok, [%{"kind" => "rename", "id" => id, "label" => label}]}

      {:ok, _other} ->
        {:error, [%{message: gettext("It needs a label."), line: 1, target: nil}]}

      {:error, %Jason.DecodeError{position: position}} ->
        {:error, [not_json(text, position)]}
    end
  end

  defp plural(:node), do: :nodes
  defp plural(:container), do: :containers

  @doc "The live version is the graph as it loads; the demo keeps no drafts or versions."
  @impl true
  def snapshot(:live, ctx) do
    {:ok, %{document: document}} = load(ctx)
    {:ok, document, gettext("the live version")}
  end

  def snapshot(_ref, _ctx), do: {:error, gettext("The demo keeps no drafts or versions.")}

  @doc "Publishing the demo keeps nothing: it says so."
  @impl true
  def publish(_document, _params, _ctx),
    do: {:ok, %{said: gettext("Published. The demo keeps nothing, so this was only a try.")}}

  @doc """
  The demo's preview: each node's name is said in turn on the preview's own topic, one a second,
  as a run would light its steps, then that it finished.
  """
  @impl true
  def preview(:start, _params, document, ctx) do
    topic = "builder:graph_demo:preview:" <> (ctx.token || "none")
    lines = Enum.map(document.nodes, &gettext("Trying “{$step}”", step: &1.label))
    spawn(fn -> say(topic, lines ++ [gettext("It finished well.")]) end)
    {:ok, %{topics: [topic], said: gettext("Trying the demo…")}}
  end

  def preview(:stop, _params, _document, _ctx), do: {:ok, %{said: gettext("Back to editing.")}}

  defp say(_topic, []), do: :ok

  defp say(topic, [line | rest]) do
    Phoenix.PubSub.broadcast(MishkaCmsCore.PubSub, topic, {:graph_demo_preview, line})
    Process.send_after(self(), :next, 1_000)

    receive do
      :next -> say(topic, rest)
    end
  end

  @doc "The preview's line, for the bar."
  @impl true
  def overlay({:graph_demo_preview, line}, overlay, _ctx),
    do: {:ok, Map.put(overlay, :line, line)}

  def overlay(_message, _overlay, _ctx), do: :ignore

  @doc "The demo's library: a few kinds of step, in two groups."
  @spec entries(map()) :: [map()]
  def entries(_ctx) do
    [
      %{
        type: "http",
        label: gettext("HTTP request"),
        icon: "bolt",
        line: gettext("HTTP request")
      },
      %{type: "record", label: gettext("Save a record"), icon: "draft", line: gettext("Record")},
      %{type: "email", label: gettext("Send an email"), icon: "comment", line: gettext("Email")},
      %{type: "log", label: gettext("Write a log line"), icon: "list", line: gettext("Log")},
      %{type: "delay", label: gettext("Wait"), icon: "history", line: gettext("Delay")}
    ]
  end
end

defmodule MishkaCmsBuilder.Dev.GraphDemo do
  @moduledoc """
  A `:graph` editor kind for development and tests: what the builder's graph editor draws before
  any extension brings a graph of its own. Its document is `MishkaCmsBuilder.Dev.GraphDemo.Document`.

  It is never listed by itself. `MishkaCmsBuilder.Dev.GraphDemo.Kinds`, one of the plugins the
  builder's application always supervises, adds it on `builder:kinds` only while `on?/0` is true:
  the `MISHKA_BUILDER_GRAPH_DEMO` environment variable is `"true"` when the host starts, or the
  builder's `:graph_demo` config is `true` (its own test suite). It opens at the builder's own
  address, `/admin/dashboard/runtime/builder/builder.graph_demo/<any id>`, for an admin who may edit
  pages.
  """
  use MishkaCmsCore.Builder.Kind

  editor do
    key "builder.graph_demo"
    label "Graph demo"
    canvas(:graph)
    persists(false)
    views([:canvas, :outline, :code])
    code(language: "json", write: true)
    permissions(["admin:dashboard:runtime:page"])
    document(MishkaCmsBuilder.Dev.GraphDemo.Document)
  end

  graph do
    zoom(min: 60, max: 130, step: 10)
  end

  palette do
    tab(:steps, label: "Steps", entries: {MishkaCmsBuilder.Dev.GraphDemo.Document, :entries})
  end

  preview do
    label "Try it"
  end

  toolbar do
    action :add_group, label: "+ Group", run: {:op, :add_container}
    action :tidy, label: "Tidy up", run: :tidy
    action :fit, label: "Fit", run: :fit
  end

  @doc "Whether the demo is switched on for this run: the environment variable or the config."
  @spec on?() :: boolean()
  def on?,
    do:
      System.get_env("MISHKA_BUILDER_GRAPH_DEMO") == "true" or
        Application.get_env(:mishka_cms_builder, :graph_demo, false) == true
end

defmodule MishkaCmsBuilder.Dev.GraphDemo.Kinds do
  @moduledoc """
  Adds `MishkaCmsBuilder.Dev.GraphDemo` on `builder:kinds` while the demo is on
  (`MishkaCmsBuilder.Dev.GraphDemo.on?/0`), and nothing otherwise.
  """
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  alias MishkaCmsBuilder.Dev.GraphDemo

  @impl true
  def call(%{kinds: kinds} = payload), do: {:reply, %{payload | kinds: kinds ++ shown()}}

  defp shown do
    case GraphDemo.on?() do
      true -> [GraphDemo]
      false -> []
    end
  end
end
