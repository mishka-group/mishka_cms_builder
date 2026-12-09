# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.HeldKind.Document do
  @moduledoc """
  Test document: the graph demo's, whose `save/2`, `check/3` and `problems/2` tell the waiting test
  process what they were handed, and whose save refuses a graph with a group placed at `x` 990 or
  past it.
  """
  @behaviour MishkaCmsCore.Builder.Kind.Document

  alias MishkaCmsBuilder.Dev.GraphDemo

  @doc "The name the test process registers to hear the saves."
  @spec waiter() :: atom()
  def waiter, do: __MODULE__

  @impl true
  defdelegate load(ctx), to: GraphDemo.Document

  @doc "The graph demo's library of steps, so a test can drop one on the canvas."
  defdelegate entries(ctx), to: GraphDemo.Document

  @impl true
  defdelegate new_node(entry, graph, ctx), to: GraphDemo.Document

  @impl true
  def save(document, _ctx) do
    if pid = Process.whereis(waiter()), do: send(pid, {:saved, document})

    case Enum.any?(document.containers, &(&1.x >= 990)) do
      true -> {:error, "The disk is full."}
      false -> {:ok, %{saved_at: DateTime.utc_now(), problems: []}}
    end
  end

  @impl true
  def check(op, document, ctx) do
    if pid = Process.whereis(waiter()), do: send(pid, {:handed, :check, document})
    GraphDemo.Document.check(op, document, ctx)
  end

  @impl true
  def problems(document, ctx) do
    if pid = Process.whereis(waiter()), do: send(pid, {:handed, :problems, document})
    GraphDemo.Document.problems(document, ctx)
  end
end

defmodule MishkaCmsBuilder.Test.HeldKind do
  @moduledoc """
  Test editor kind: the graph demo edited by one admin at a time (`editing :single`), let go after
  a short idle.
  """
  use MishkaCmsCore.Builder.Kind

  editor do
    key "test.held"
    label "Held graph"
    canvas(:graph)
    editing(:single)
    hold_idle(60_000)
    document(MishkaCmsBuilder.Test.HeldKind.Document)
  end

  palette do
    tab(:steps, label: "Steps", entries: {MishkaCmsBuilder.Test.HeldKind.Document, :entries})
  end
end

defmodule MishkaCmsBuilder.Test.HeldKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.HeldKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [MishkaCmsBuilder.Test.HeldKind]}}

  def call(payload), do: {:reply, payload}
end
