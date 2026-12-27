# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.HeldKind.Document do
  @moduledoc """
  Test document: the graph demo's, whose `save/2`, `check/3` and `problems/2` tell the waiting test
  process what they were handed, and whose save refuses a graph with a group placed at `x` 990 or
  past it. Each record keeps a draft stamp (a count of its saves, in `:persistent_term`): `load/1`
  answers it, and `save/2` refuses another one, so a page that takes over must save from the
  holder's. `forget/1` drops a record's. `held/1` makes each save wait for a word of the test.
  """
  @behaviour MishkaCmsCore.Builder.Kind.Document

  alias MishkaCmsBuilder.Dev.GraphDemo

  @doc "The name the test process registers to hear the saves."
  @spec waiter() :: atom()
  def waiter, do: __MODULE__

  @doc "Drops the stamp of the record `id`."
  @spec forget(String.t()) :: boolean()
  def forget(id), do: :persistent_term.erase({__MODULE__, id})

  @doc """
  Whether each save waits: it sends the waiter `{:save_waits, writer, asker}`, the process that saves
  and the one that waits for its answer, and goes on once the writer is sent `:save`.
  """
  @spec held(boolean()) :: :ok
  def held(held?), do: :persistent_term.put({__MODULE__, :held}, held?)

  defp wait do
    with true <- :persistent_term.get({__MODULE__, :held}, false),
         pid when is_pid(pid) <- Process.whereis(waiter()) do
      send(pid, {:save_waits, self(), hd(Process.get(:"$callers"))})
      receive do: (:save -> :ok)
    end
  end

  @impl true
  def load(%{id: id} = ctx) do
    {:ok, loaded} = GraphDemo.Document.load(ctx)
    {:ok, Map.put(loaded, :stamp, :persistent_term.get({__MODULE__, id}, 0))}
  end

  @doc "The graph demo's library of steps, so a test can drop one on the canvas."
  defdelegate entries(ctx), to: GraphDemo.Document

  @impl true
  defdelegate new_node(entry, graph, ctx), to: GraphDemo.Document

  @impl true
  defdelegate code(document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate from_code(text, document, ctx), to: GraphDemo.Document

  @impl true
  def save(document, %{id: id, stamp: stamp}) do
    if pid = Process.whereis(waiter()), do: send(pid, {:saved, document})
    wait()

    cond do
      :persistent_term.get({__MODULE__, id}, 0) != stamp ->
        {:error, "Someone saved a newer draft; reload to see it."}

      Enum.any?(document.containers, &(&1.x >= 990)) ->
        {:error, "The disk is full."}

      true ->
        :persistent_term.put({__MODULE__, id}, stamp + 1)
        {:ok, %{saved_at: DateTime.utc_now(), stamp: stamp + 1, problems: []}}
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
  a short idle. Its top bar opens a window that saves (`Rename`) and a drawer that only shows
  (`About`, `watching?/0`).
  """
  use MishkaCmsCore.Builder.Kind

  editor do
    key "test.held"
    label "Held graph"
    canvas(:graph)
    editing(:single)
    views([:canvas, :code])
    hold_idle(60_000)
    code(language: "json", write: true)
    document(MishkaCmsBuilder.Test.HeldKind.Document)
  end

  palette do
    tab(:steps, label: "Steps", entries: {MishkaCmsBuilder.Test.HeldKind.Document, :entries})
  end

  topbar do
    action(:rename, label: "Rename", run: {:window, MishkaCmsBuilder.Test.HeldKind.Rename})
    action(:about, label: "About", run: {:drawer, MishkaCmsBuilder.Test.HeldKind.About})
  end
end

defmodule MishkaCmsBuilder.Test.HeldKind.Rename do
  @moduledoc "A window of the kind's that saves, with a field and no button that closes it."
  use Phoenix.LiveComponent

  @impl true
  def render(assigns), do: ~H[<form id={@id}>Rename it <input name="name" /></form>]
end

defmodule MishkaCmsBuilder.Test.HeldKind.About do
  @moduledoc "A drawer of the kind's that only shows, so a page that watches opens it too."
  use Phoenix.LiveComponent

  @doc false
  def watching?, do: true

  @impl true
  def render(assigns), do: ~H"<p id={@id}>About it</p>"
end

defmodule MishkaCmsBuilder.Test.HeldKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.HeldKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [MishkaCmsBuilder.Test.HeldKind]}}

  def call(payload), do: {:reply, payload}
end
