# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Document.Graph do
  @moduledoc """
  A `:graph` kind's document for `MishkaCmsBuilder.Document`: a `MishkaCmsBuilder.Graph`, patched by
  `MishkaCmsBuilder.Graph.Patch`. A node, a container and an edge are all named by their label.
  """
  @behaviour MishkaCmsBuilder.Document

  alias MishkaCmsBuilder.Graph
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
end
