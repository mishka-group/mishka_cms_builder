# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.MarkKind.Document do
  @moduledoc """
  Test document: the graph demo's, with `marks/2`. A container that two or more lines enter is
  marked "Lines meet" (one mark), and its first node gets one mark for each line, "<from> joins
  here" (several marks on one part). In the demo that is "Do the work" (entered from Start and,
  looping back, from Check) and its first step, "Fetch the order". Each time it is asked it tells
  the waiting test process (`waiter/0`) `:marks_asked`.
  """
  @behaviour MishkaCmsCore.Builder.Kind.Document

  alias MishkaCmsBuilder.Dev.GraphDemo

  @doc "The name the waiting test process registers under."
  @spec waiter() :: atom()
  def waiter, do: __MODULE__

  @impl true
  defdelegate load(ctx), to: GraphDemo.Document

  @impl true
  defdelegate save(document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate check(op, document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate problems(document, ctx), to: GraphDemo.Document

  @impl true
  def marks(%{edges: edges, nodes: nodes}, _ctx) do
    if pid = Process.whereis(waiter()), do: send(pid, :marks_asked)

    for {to, entering} <- Enum.group_by(edges, & &1.to),
        length(entering) > 1,
        mark <- [{to, ["Lines meet"]} | joins(nodes, to, entering)],
        into: %{},
        do: mark
  end

  defp joins(nodes, container, entering) do
    case first_node(nodes, container) do
      [id] -> [{id, Enum.map(entering, &"#{&1.from} joins here")}]
      [] -> []
    end
  end

  defp first_node(nodes, container) do
    case Enum.find(nodes, &(&1.container == container)) do
      %{id: id} -> [id]
      nil -> []
    end
  end
end

defmodule MishkaCmsBuilder.Test.MarkKind do
  @moduledoc """
  Test editor kind: the graph demo whose document marks where lines meet
  (`MishkaCmsBuilder.Test.MarkKind.Document`), drawn with the builder's own node and container
  chrome.
  """
  use MishkaCmsCore.Builder.Kind

  editor do
    key "test.marks"
    label "Marked graph"
    canvas(:graph)
    views([:canvas, :outline])
    document(MishkaCmsBuilder.Test.MarkKind.Document)
  end
end

defmodule MishkaCmsBuilder.Test.MarkKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.MarkKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [MishkaCmsBuilder.Test.MarkKind]}}

  def call(payload), do: {:reply, payload}
end
