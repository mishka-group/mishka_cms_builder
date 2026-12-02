# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Dev.GraphDemoTest do
  @moduledoc """
  The graph demo's documents: four containers for any id, and the large seed (100 containers, 300
  nodes, 150 edges) for an id that starts with `many`, the same every time, for the performance
  walk.
  """
  use ExUnit.Case, async: true

  alias MishkaCmsBuilder.Dev.GraphDemo.Document

  test "any id opens the four-container demo" do
    {:ok, %{document: document}} = Document.load(%{id: "e2e-1"})
    assert length(document.containers) == 4
  end

  test "an id that starts with many opens 100 containers, 300 nodes and 150 edges, placed" do
    {:ok, %{document: document}} = Document.load(%{id: "many"})
    ids = MapSet.new(document.containers, & &1.id)

    assert MapSet.size(ids) == 100
    assert length(document.nodes) == 300
    assert length(document.edges) == 150
    assert Enum.all?(document.nodes, &MapSet.member?(ids, &1.container))

    assert Enum.all?(
             document.edges,
             &(MapSet.member?(ids, &1.from) and MapSet.member?(ids, &1.to))
           )

    assert Enum.uniq_by(document.edges, &{&1.from, &1.to}) == document.edges
    assert Enum.uniq_by(document.containers, &{&1.x, &1.y}) == document.containers

    assert {:ok, %{document: ^document}} = Document.load(%{id: "many-2"})
  end
end
