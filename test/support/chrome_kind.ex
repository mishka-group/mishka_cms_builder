# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.ChromeKind.Document do
  @moduledoc """
  Test document: the graph demo's, that also publishes (`publish/3`) and previews (`preview/4`),
  so the editor draws its publish button, its version pill and its Preview button.
  """
  @behaviour MishkaCmsCore.Builder.Kind.Document

  use Phoenix.Component

  alias MishkaCmsBuilder.Dev.GraphDemo

  @impl true
  defdelegate load(ctx), to: GraphDemo.Document

  @impl true
  defdelegate save(document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate check(op, document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate problems(document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate new_node(entry, document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate code(document, ctx), to: GraphDemo.Document

  @impl true
  def publish(_document, _params, _ctx), do: {:ok, %{said: "v3 is live."}}

  @impl true
  def preview(_action, _params, _document, _ctx), do: {:ok, %{topics: [], said: "Started."}}

  @doc "The publish button's words."
  def label(_ctx), do: "Publish v3"

  @doc "The version pill's words."
  def pill(_ctx), do: "v3 draft · v2 live"

  @doc "The line at the foot of the canvas: the section it was handed."
  def foot(assigns) do
    ~H"""
    <p id="chrome-kind-foot">No run yet in {@session.section}</p>
    """
  end

  @doc "The tab shown while nothing is chosen, saying whether it was handed `editable?`."
  def empty(assigns) do
    ~H"""
    <p id="chrome-kind-body" data-editable={to_string(@editable?)}>the open tab</p>
    """
  end
end

defmodule MishkaCmsBuilder.Test.ChromeKind do
  @moduledoc """
  Test editor kind for the builder's chrome: a rail with a tab for nothing chosen, one each for a
  node, a container and an edge, and a publish tab, each with its icon; a publish button with
  its pill; a Preview button. It calls its parts steps, groups and pipes.
  """
  use MishkaCmsCore.Builder.Kind

  alias MishkaCmsBuilder.Test.ChromeKind.Document

  editor do
    key "test.chrome"
    label "Chrome graph"
    canvas(:graph)
    persists(false)
    views([:canvas, :outline, :code])
    document(Document)
  end

  graph do
    words(
      node: "step",
      nodes: "steps",
      container: "group",
      containers: "groups",
      edge: "pipe",
      edges: "pipes"
    )
  end

  chrome do
    footer({Document, :foot})
  end

  palette do
    tab(:steps, label: "Steps", entries: {MishkaCmsBuilder.Dev.GraphDemo.Document, :entries})
  end

  rail do
    tab(:record, label: "Workflow", icon: "sliders", render: {Document, :empty})
    tab(:step, label: "Step", icon: "box", selection: :node, render: {Document, :empty})
    tab(:group, label: "Group", icon: "frame", selection: :container, render: {Document, :empty})
    tab(:pipe, label: "Pipe", icon: "arrow_right", selection: :edge, render: {Document, :empty})
    tab(:publish, label: "Publish", render: {Document, :empty})
  end

  toolbar do
    action :add_group, label: "+ Group", icon: "plus", run: {:op, :add_container}
    action :tidy, label: "Tidy up", run: :tidy
  end

  stage do
    label {Document, :label}
    pill({Document, :pill})
  end

  preview do
    label "Try it"
  end
end

defmodule MishkaCmsBuilder.Test.ChromeKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.ChromeKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [MishkaCmsBuilder.Test.ChromeKind]}}
end
