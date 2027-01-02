# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.StageKind.Document do
  @moduledoc """
  Test document: the graph demo's, with every callback of the editor's second pass, each telling
  the waiting test process (`waiter/0`) what it was handed.

    * Code is JSON of the nodes' labels (`%{"labels" => %{id => label}}`); `from_code/3` reads it
      back as those labels on the document it was made from. A label `"veto"` is left to the code
      gate's plugin; a node id the document lacks is a finding on its line.
    * A node's own code is `%{"label" => label}`, read back as one `rename`; a container has none.
    * `snapshot/2` answers `{:draft, "d1"}` ("Before the loop", the fetch step renamed), `{:version,
      "v2"}` ("v2", the fetch step renamed again) and `:live` (the demo as it loads).
    * `publish/3` refuses a note of `"no"` and says "v1 is live." otherwise.
    * `preview/4` follows `topic/0`; `{:line, text}` heard there is the bar's line.
  """
  @behaviour MishkaCmsCore.Builder.Kind.Document

  use Phoenix.Component

  alias MishkaCmsBuilder.Dev.GraphDemo

  @doc "The name the test process registers under to hear the callbacks."
  @spec waiter() :: atom()
  def waiter, do: __MODULE__

  @doc "The preview's topic."
  @spec topic() :: String.t()
  def topic, do: "test:stage_kind:preview"

  defp tell(message), do: if(pid = Process.whereis(waiter()), do: send(pid, message))

  @impl true
  def load(%{id: "elsewhere"}), do: {:error, {"Not one you may open.", "/admin/dashboard/list"}}
  def load(%{id: "away"}), do: {:error, {"Not one you may open.", "//elsewhere.example/x"}}
  def load(ctx), do: GraphDemo.Document.load(ctx)

  @impl true
  def save(document, ctx) do
    tell({:saved, document})
    GraphDemo.Document.save(document, ctx)
  end

  @impl true
  defdelegate check(op, document, ctx), to: GraphDemo.Document

  @impl true
  def problems(%{containers: containers} = document, ctx) do
    case Enum.find(containers, &(&1.label in ["Broken", "Untried"])) do
      nil ->
        GraphDemo.Document.problems(document, ctx)

      %{label: "Broken", id: id} ->
        [%{message: "Broken is broken.", level: :error, container: id}]

      %{id: id} ->
        [%{message: "It was never tried.", level: :warning, holds: true, container: id}]
    end
  end

  @impl true
  def code(%{nodes: nodes}, _ctx),
    do: Jason.encode!(%{"labels" => Map.new(nodes, &{&1.id, &1.label})}, pretty: true)

  @impl true
  def from_code(text, document, _ctx) do
    with {:ok, %{"labels" => labels}} when is_map(labels) <- Jason.decode(text),
         [] <- missing(text, labels, document) do
      nodes = Enum.map(document.nodes, &Map.put(&1, :label, Map.get(labels, &1.id, &1.label)))
      {:ok, %{document | nodes: nodes}}
    else
      {:error, %Jason.DecodeError{}} ->
        {:error, [%{message: "A comma or a closing bracket is missing.", line: 2, target: nil}]}

      {:ok, _other} ->
        {:error, [%{message: "There is no \"labels\".", line: nil, target: nil}]}

      found when is_list(found) ->
        {:error, found}
    end
  end

  defp missing(text, labels, %{nodes: nodes}) do
    ids = MapSet.new(nodes, & &1.id)

    for {id, _label} <- labels, not MapSet.member?(ids, id) do
      line =
        text
        |> String.split("\n")
        |> Enum.find_index(&String.contains?(&1, ~s("#{id}")))

      %{message: ~s(Step "#{id}" is not on the canvas.), line: line && line + 1, target: nil}
    end
  end

  @impl true
  def part_code({:node, id}, %{nodes: nodes}, _ctx) do
    case Enum.find(nodes, &(&1.id == id)) do
      nil -> :none
      node -> {:ok, Jason.encode!(%{"label" => node.label}, pretty: true)}
    end
  end

  def part_code(_target, _document, _ctx), do: :none

  @impl true
  def from_part_code({:node, id}, text, _document, _ctx) do
    case Jason.decode(text) do
      {:ok, %{"label" => label}} when is_binary(label) ->
        {:ok, [%{"kind" => "rename", "id" => id, "label" => label}]}

      _bad ->
        {:error, [%{message: "A step's code has a label.", line: 1, target: {:node, id}}]}
    end
  end

  @impl true
  def snapshot({:draft, "d1"}, ctx), do: renamed(ctx, "From the draft", "Before the loop")
  def snapshot({:version, "v2"}, ctx), do: renamed(ctx, "From v2", "v2")

  def snapshot(:live, ctx) do
    {:ok, %{document: document}} = load(ctx)
    {:ok, document, "the live version"}
  end

  def snapshot(_ref, _ctx), do: {:error, "That draft is gone."}

  defp renamed(ctx, label, name) do
    {:ok, %{document: document}} = load(ctx)

    nodes =
      Enum.map(document.nodes, fn
        %{id: "fetch"} = node -> Map.put(node, :label, label)
        node -> node
      end)

    {:ok, %{document | nodes: nodes}, name}
  end

  @impl true
  def publish(_document, %{"note" => "no"}, _ctx), do: {:error, "Say what changed."}

  def publish(document, params, _ctx) do
    tell({:published, document, params})
    {:ok, %{said: "v1 is live."}}
  end

  @impl true
  def preview(:start, params, _document, _ctx) do
    tell({:preview, :start, params})
    {:ok, %{topics: [topic()], said: "Sandbox run started."}}
  end

  def preview(:stop, params, _document, _ctx) do
    tell({:preview, :stop, params})
    {:ok, %{said: "Stopped."}}
  end

  @impl true
  def overlay({:line, line}, overlay, _ctx), do: {:ok, Map.put(overlay, :line, line)}
  def overlay(_message, _overlay, _ctx), do: :ignore

  @doc "The stage's one read: tells the waiting test which process read it."
  def read(_ctx) do
    tell({:stage_read, self()})
    :read
  end

  @doc "The stage's words: \"Publish v3\", or what a test set with `say/2` (read on each call)."
  def label(_ctx), do: :persistent_term.get({__MODULE__, :label}, "Publish v3")

  @doc "The version pill: \"v3 draft · v2 live\", or what a test set with `say/2`."
  def pill(_ctx), do: :persistent_term.get({__MODULE__, :pill}, "v3 draft · v2 live")

  @doc "The publish button's look: `:changes`, unless a test set another with `state/2`."
  def state(_ctx), do: :persistent_term.get({__MODULE__, :state}, :changes)

  @doc "Sets what the next `state/1` answers; `nil` puts `:changes` back."
  def state(nil, :set) do
    :persistent_term.erase({__MODULE__, :state})
    :ok
  end

  def state(answer, :set) do
    :persistent_term.put({__MODULE__, :state}, answer)
    :ok
  end

  @doc "Whether this person may publish: yes, unless a test said no with `may/2`."
  def may(%{id: _id} = _ctx), do: :persistent_term.get({__MODULE__, :may}, true)

  @doc "Says whether the next `may/1` lets this person publish."
  def may(answer, :set) when is_boolean(answer) do
    :persistent_term.put({__MODULE__, :may}, answer)
    :ok
  end

  @doc "What the dulled button says to a person who may not publish: the builder's own words unless a test set them with `say/3`."
  def locked(%{id: _id} = _ctx), do: :persistent_term.get({__MODULE__, :locked}, nil)

  @doc "Sets the stage's words the next `label/1`, `pill/1` and `locked/1` read; `nil` puts them back."
  def say(label, pill, locked \\ nil) do
    for {key, value} <- [label: label, pill: pill, locked: locked] do
      case value do
        nil -> :persistent_term.erase({__MODULE__, key})
        text -> :persistent_term.put({__MODULE__, key}, text)
      end
    end

    :ok
  end
end

defmodule MishkaCmsBuilder.Test.StageKind.PublishWindow do
  @moduledoc "The kind's publish form: the note of what changed and Cancel; the test sends its answer."
  use Phoenix.LiveComponent

  @impl true
  def handle_event("noted", %{"note" => note}, socket) do
    send(self(), {:form_dirty, socket.assigns.id, note != ""})
    {:noreply, assign(socket, :note, note)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <form id={@id} phx-change="noted" phx-target={@myself}>
      What changed? <span :if={@params[:typed]} data-typed>{@params.typed["note"]}</span>
      <textarea name="note">{assigns[:note]}</textarea>
      <button type="button" phx-click="close_window">Cancel</button>
    </form>
    """
  end
end

defmodule MishkaCmsBuilder.Test.StageKind do
  @moduledoc """
  Test editor kind: the graph demo with a stage (a publish window, its label and pill), a preview
  with no form, and code it writes back (`MishkaCmsBuilder.Test.StageKind.Document`).
  """
  use MishkaCmsCore.Builder.Kind

  alias MishkaCmsBuilder.Test.StageKind.Document

  editor do
    key "test.stage"
    label "Stage graph"
    canvas(:graph)
    persists(false)
    views([:canvas, :outline, :code])
    code(language: "json", write: true)
    document(Document)
  end

  stage do
    publish({:window, MishkaCmsBuilder.Test.StageKind.PublishWindow})
    read({Document, :read})
    label({Document, :label})
    pill({Document, :pill})
    may({Document, :may})
    locked({Document, :locked})
    state({Document, :state})
  end

  preview do
    label "Try it"
  end
end

defmodule MishkaCmsBuilder.Test.StageKind.PreviewWindow do
  @moduledoc "What a kind asks before its preview starts; the test sends its answer."
  use Phoenix.LiveComponent

  @impl true
  def render(assigns),
    do: ~H|<form id={@id} data-role="preview-form"><input name="topic" /></form>|
end

defmodule MishkaCmsBuilder.Test.StageKind.Asking do
  @moduledoc "The stage graph as a kind whose preview asks first (`preview form`)."
  use MishkaCmsCore.Builder.Kind

  editor do
    key "test.asking"
    label "Stage graph that asks"
    canvas(:graph)
    persists(false)
    document(MishkaCmsBuilder.Test.StageKind.Document)
  end

  preview do
    label "Try it"
    form({:window, MishkaCmsBuilder.Test.StageKind.PreviewWindow})
  end
end

defmodule MishkaCmsBuilder.Test.StageKind.Drafts do
  @moduledoc """
  The kind's named drafts tab on `builder:sheet:tabs`: its `run` saves one, telling the waiting
  test. "Taken" is a name already taken (id `"d9"`) unless it is replaced; "Refused" is refused.
  A Versions tab beside it is a LiveComponent (`MishkaCmsBuilder.Test.StageKind.VersionsTab`).
  """
  use MishkaInstaller.Event.Hook, event: "builder:sheet:tabs"

  alias MishkaCmsCore.Builder.Descriptor

  @impl MishkaInstaller.Event.Hook
  def call(%{tabs: tabs} = payload),
    do: {:reply, %{payload | tabs: tabs ++ [entry(), versions()]}}

  def call(payload), do: {:reply, payload}

  @doc "The tab."
  def entry do
    {:ok, entry} =
      Descriptor.builder(%{
        key: "drafts",
        kind: :sheet_tab,
        label: "Drafts",
        render: {__MODULE__, :tab},
        run: {__MODULE__, :save},
        config: %{drafts: true},
        editors: ["test.stage"]
      })

    entry
  end

  @doc "The Versions tab, drawn by a LiveComponent."
  def versions do
    {:ok, entry} =
      Descriptor.builder(%{
        key: "versions",
        kind: :sheet_tab,
        label: "Versions",
        render: MishkaCmsBuilder.Test.StageKind.VersionsTab,
        editors: ["test.stage"]
      })

    entry
  end

  use Phoenix.Component

  @doc "What the tab draws: what it was handed."
  def tab(assigns) do
    ~H"""
    <p id="stage-drafts-tab" data-editable={to_string(@editable?)}>{@ctx.id}</p>
    <input id="stage-drafts-name" name="name" />
    """
  end

  @doc "Saves a named draft."
  def save(%{name: "Refused"}), do: {:error, "No drafts today."}
  def save(%{name: "Taken", replace: nil}), do: {:clash, %{id: "d9", name: "Taken"}}

  def save(%{name: name, replace: replace, document: document}) do
    if pid = Process.whereis(MishkaCmsBuilder.Test.StageKind.Document.waiter()),
      do: send(pid, {:draft_saved, name, replace, document})

    {:ok, %{id: replace || "d-#{name}", name: name}}
  end
end

defmodule MishkaCmsBuilder.Test.StageKind.Gate do
  @moduledoc """
  The gates of the second pass, on the test kind, registered by the test on each of
  `builder:draft:before_save`, `builder:draft:after_save`, `builder:code:before_apply`,
  `builder:save:before`, `builder:save:after`, `builder:publish:after` and
  `builder:preview:document`: a draft named "Vetoed", code holding "veto" and a save of a
  container labelled "Unsaved" are refused; the preview's params get `"source" => "gate"`; every
  after-announcement reaches the waiting test.
  """
  use MishkaInstaller.Event.Hook, event: "builder:save:before"

  @impl MishkaInstaller.Event.Hook
  def call(%{name: "Vetoed"} = payload), do: {:reply, %{payload | error: "Not that name."}}

  def call(%{source: source, tab: _tab} = payload) when is_binary(source) do
    case String.contains?(source, "veto") do
      true -> {:reply, %{payload | error: "The gate refuses this code."}}
      false -> {:reply, payload}
    end
  end

  def call(%{section: "test.stage", params: %{} = params} = payload)
      when is_map_key(payload, :document),
      do: {:reply, %{payload | params: Map.put(params, "source", "gate")}}

  def call(%{record_id: _id, section: "test.stage"} = summary) do
    if pid = Process.whereis(MishkaCmsBuilder.Test.StageKind.Document.waiter()),
      do: send(pid, {:after, summary})

    {:reply, summary}
  end

  def call(%{document: %{containers: containers}, error: nil} = payload) do
    case Enum.any?(containers, &(&1.label == "Unsaved")) do
      true -> {:reply, %{payload | error: "The gate keeps this unsaved."}}
      false -> {:reply, payload}
    end
  end

  def call(payload), do: {:reply, payload}
end

defmodule MishkaCmsBuilder.Test.StageKind.PublishGate do
  @moduledoc "On `builder:publish:before`: refuses every publish of the test kind."
  use MishkaInstaller.Event.Hook, event: "builder:publish:before"

  @impl MishkaInstaller.Event.Hook
  def call(%{section: "test.stage"} = payload),
    do: {:reply, %{payload | error: "The gate refuses to publish."}}

  def call(payload), do: {:reply, payload}
end

defmodule MishkaCmsBuilder.Test.StageKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.StageKind` and its `Asking` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  alias MishkaCmsBuilder.Test.StageKind

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [StageKind, StageKind.Asking]}}

  def call(payload), do: {:reply, payload}
end

defmodule MishkaCmsBuilder.Test.StageKind.VersionsTab do
  @moduledoc "A sheet tab drawn by a LiveComponent, whose root carries the id it is handed."
  use Phoenix.LiveComponent

  @impl true
  def render(assigns) do
    ~H"""
    <p id={@id} data-role="stage-versions-tab">v1</p>
    """
  end
end
