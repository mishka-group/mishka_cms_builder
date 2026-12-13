# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Document.Graph do
  @moduledoc """
  A `:graph` kind's document for `MishkaCmsBuilder.Document`: a `MishkaCmsBuilder.Graph`, patched by
  `MishkaCmsBuilder.Graph.Patch`. A node, a container and an edge are all named by their label.
  Its ops are `MishkaCmsBuilder.Graph.Op`s.
  """
  @behaviour MishkaCmsBuilder.Document

  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Op
  alias MishkaCmsBuilder.Graph.Patch

  @impl true
  def patch(%Graph{} = before, %Graph{} = now), do: Patch.build(before, now)

  @impl true
  def apply_patch(%Graph{} = graph, %Patch{} = patch), do: Patch.apply_to(graph, patch)

  @impl true
  def bytes(%Patch{} = patch), do: Patch.bytes(patch)

  @impl true
  def has?(graph, id), do: Graph.get(graph, id) != nil

  @impl true
  def label(graph, id) do
    case Graph.get(graph, id) do
      %{label: label} when is_binary(label) and label != "" -> label
      _unnamed -> nil
    end
  end

  @impl true
  def cast(%Graph{} = graph), do: {:ok, graph}
  def cast(nil), do: Graph.builder(%{})
  def cast(%{} = plain), do: Graph.builder(plain)

  @impl true
  def dump(%Graph{} = graph), do: Graph.dump(graph)

  @impl true
  def op(params), do: Op.build(params)

  @impl true
  def ops, do: Op.needs()

  @impl true
  def apply_op(op, graph), do: Op.apply_to(op, graph)

  @impl true
  def entry(op, kind), do: %{label: Op.label(op, Op.words(kind)), field: field(op)}

  defp field(%{kind: :set_data, path: path}), do: Enum.join(path, ".")
  defp field(%{kind: :rename}), do: "label"
  defp field(_op), do: nil

  @impl true
  def selection(graph, id) do
    case Graph.get(graph, id) do
      %Graph.Container{} -> {:container, id}
      %Graph.Node{} -> {:node, id}
      %Graph.Edge{} -> {:edge, id}
      nil -> nil
    end
  end
end
