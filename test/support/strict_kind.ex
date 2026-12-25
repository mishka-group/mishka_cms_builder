# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.StrictKind.Document do
  @moduledoc """
  Test document: the graph demo's, whose `problems/2` and `marks/2` raise on a node with the label
  "7", as a kind does on a value it was never written for.
  """
  @behaviour MishkaCmsCore.Builder.Kind.Document

  alias MishkaCmsBuilder.Dev.GraphDemo

  @impl true
  defdelegate load(ctx), to: GraphDemo.Document

  @impl true
  defdelegate save(document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate check(op, document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate new_node(entry, graph, ctx), to: GraphDemo.Document

  @impl true
  defdelegate code(document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate from_code(text, document, ctx), to: GraphDemo.Document

  @impl true
  def problems(document, ctx) do
    read!(document)
    GraphDemo.Document.problems(document, ctx)
  end

  @impl true
  def marks(document, _ctx) do
    read!(document)
    %{}
  end

  defp read!(%{nodes: nodes}), do: Enum.each(nodes, &read_label(&1.label))

  defp read_label(label) when label != "7", do: :ok
end

defmodule MishkaCmsBuilder.Test.StrictKind do
  @moduledoc "Test editor kind that raises on what it cannot read: `StrictKind.Document`."
  use MishkaCmsCore.Builder.Kind

  editor do
    key "test.strict"
    label "Strict graph"
    canvas(:graph)
    views([:canvas, :code])
    code(language: "json", write: true)
    permissions(["admin:dashboard:runtime:page"])
    document(MishkaCmsBuilder.Test.StrictKind.Document)
  end
end

defmodule MishkaCmsBuilder.Test.StrictKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.StrictKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [MishkaCmsBuilder.Test.StrictKind]}}

  def call(payload), do: {:reply, payload}
end
