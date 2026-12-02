# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.LineKind.Document do
  @moduledoc """
  Test document: the graph demo's, with a `new_edge/4` of its own. A line to `done` opens the
  kind's window (`MishkaCmsBuilder.Test.LineKind.Window`) on its two ends; a line to anything
  else makes an `:ok` edge. Nothing may be nested into `done`.
  """
  @behaviour MishkaCmsCore.Builder.Kind.Document

  alias MishkaCmsBuilder.Dev.GraphDemo

  @impl true
  def load(ctx) do
    {:ok, loaded} = GraphDemo.Document.load(ctx)
    {:ok, Map.put(loaded, :hint, "Drag a card by its title.")}
  end

  @impl true
  defdelegate save(document, ctx), to: GraphDemo.Document

  @impl true
  def check(%{kind: :nest, container: "done"}, _document, _ctx),
    do: {:error, "Nothing goes into Done."}

  def check(op, document, ctx), do: GraphDemo.Document.check(op, document, ctx)

  @impl true
  defdelegate problems(document, ctx), to: GraphDemo.Document

  @impl true
  def new_edge(_from, "done", _document, _ctx),
    do: {:window, MishkaCmsBuilder.Test.LineKind.Window}

  def new_edge(from, from, _document, _ctx), do: {:error, "A line goes to another card."}
  def new_edge(_from, _to, _document, _ctx), do: {:ok, %{tone: :ok}}
end

defmodule MishkaCmsBuilder.Test.LineKind.Window do
  @moduledoc "The kind's window: the two ends of the line that opened it."
  use Phoenix.LiveComponent

  @impl true
  def render(assigns) do
    ~H"""
    <p id={@id} data-from={@params[:from]} data-to={@params[:to]}>Join them</p>
    """
  end
end

defmodule MishkaCmsBuilder.Test.LineKind do
  @moduledoc """
  Test editor kind: the graph demo whose lines are made by its own `new_edge/4`
  (`MishkaCmsBuilder.Test.LineKind.Document`), between containers.
  """
  use MishkaCmsCore.Builder.Kind

  editor do
    key "test.lines"
    label "Lines graph"
    canvas(:graph)
    document(MishkaCmsBuilder.Test.LineKind.Document)
  end
end

defmodule MishkaCmsBuilder.Test.NodeLineKind do
  @moduledoc """
  Test editor kind: the same document, with its edges joined to nodes (`edges_join :nodes`), so
  the ports sit on the nodes and a line goes from node to node.
  """
  use MishkaCmsCore.Builder.Kind

  editor do
    key "test.node_lines"
    label "Node lines graph"
    canvas(:graph)
    document(MishkaCmsBuilder.Test.LineKind.Document)
  end

  graph do
    edges_join(:nodes)
  end
end

defmodule MishkaCmsBuilder.Test.LineKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.LineKind` and `MishkaCmsBuilder.Test.NodeLineKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do:
      {:reply,
       %{
         payload
         | kinds: kinds ++ [MishkaCmsBuilder.Test.LineKind, MishkaCmsBuilder.Test.NodeLineKind]
       }}

  def call(payload), do: {:reply, payload}
end
