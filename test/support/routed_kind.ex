# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.RoutedKind.Straight do
  @moduledoc """
  Test router: every edge is one straight line from the top left corner of its source to the top
  left corner of its target, `shape: :straight`.
  """
  @behaviour MishkaCmsBuilder.Graph.Route

  alias MishkaCmsBuilder.Graph.Route

  @impl true
  def routes(%{edges: edges} = input, opts),
    do: for(edge <- edges, route = route(edge, input, opts), into: %{}, do: {edge.id, route})

  @impl true
  def route(%{from: from, to: to}, %{boxes: boxes}, _opts) do
    case boxes do
      %{^from => a, ^to => b} ->
        points = [{a.x, a.y}, {b.x, b.y}]

        %{
          points: points,
          d: Route.d(points),
          from_side: :top,
          to_side: :top,
          shape: :straight,
          label: {a.x, a.y}
        }

      _unplaced ->
        nil
    end
  end
end

defmodule MishkaCmsBuilder.Test.RoutedKind.Diagonal do
  @moduledoc """
  Test layout: Tidy up puts the containers on a diagonal, 300 px apart; a new one lands at
  `{500, 500}`; nothing is ever settled.
  """
  @behaviour MishkaCmsBuilder.Graph.Layout

  alias MishkaCmsBuilder.Graph

  @impl true
  def tidy(%Graph{} = graph, _opts) do
    {containers, _i} =
      Enum.map_reduce(graph.containers, 0, fn
        %{parent: nil} = container, i -> {%{container | x: 8 + i * 300, y: 8 + i * 300}, i + 1}
        container, i -> {container, i}
      end)

    %{graph | containers: containers}
  end

  @impl true
  def land(_graph, _container, _opts), do: {500, 500}

  @impl true
  def settle(_graph, _moved, _opts), do: []
end

defmodule MishkaCmsBuilder.Test.RoutedKind do
  @moduledoc """
  Test editor kind: the graph demo drawn by its own router
  (`MishkaCmsBuilder.Test.RoutedKind.Straight`) and laid out by its own layout
  (`MishkaCmsBuilder.Test.RoutedKind.Diagonal`).
  """
  use MishkaCmsCore.Builder.Kind

  editor do
    key "test.routed"
    label "Routed graph"
    canvas(:graph)
    document(MishkaCmsBuilder.Dev.GraphDemo.Document)
  end

  graph do
    router(MishkaCmsBuilder.Test.RoutedKind.Straight)
    layout(MishkaCmsBuilder.Test.RoutedKind.Diagonal)
  end

  toolbar do
    action :add_group, label: "+ Group", run: {:op, :add_container}
    action :tidy, label: "Tidy up", run: :tidy
  end
end

defmodule MishkaCmsBuilder.Test.RoutedKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.RoutedKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [MishkaCmsBuilder.Test.RoutedKind]}}

  def call(payload), do: {:reply, payload}
end
