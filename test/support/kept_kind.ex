# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.KeptKind.Document do
  @moduledoc """
  Test document: the graph demo's, kept per record in `:persistent_term` like a real record. Its
  `load/1` answers the document last saved and when (`saved_at`); `save/2` writes both and tells
  the waiting test process (`waiter/0`). `forget/1` drops a record.
  """
  @behaviour MishkaCmsCore.Builder.Kind.Document

  alias MishkaCmsBuilder.Dev.GraphDemo

  @doc "The name the test process registers to hear the saves."
  @spec waiter() :: atom()
  def waiter, do: __MODULE__

  @doc "Drops what was saved for the record `id`."
  @spec forget(String.t()) :: boolean()
  def forget(id), do: :persistent_term.erase({__MODULE__, id})

  @impl true
  def load(%{id: id} = ctx) do
    {:ok, loaded} = GraphDemo.Document.load(ctx)

    case :persistent_term.get({__MODULE__, id}, nil) do
      nil ->
        {:ok, Map.put(loaded, :saved_at, ~U[2026-01-01 00:00:00.000000Z])}

      {document, saved_at} ->
        {:ok, %{loaded | document: document} |> Map.put(:saved_at, saved_at)}
    end
  end

  @impl true
  def save(document, %{id: id}) do
    saved_at = DateTime.utc_now()
    :persistent_term.put({__MODULE__, id}, {document, saved_at})
    if pid = Process.whereis(waiter()), do: send(pid, {:saved, id, document})
    {:ok, %{saved_at: saved_at, problems: []}}
  end

  @impl true
  defdelegate check(op, document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate problems(document, ctx), to: GraphDemo.Document
end

defmodule MishkaCmsBuilder.Test.KeptKind do
  @moduledoc "Test editor kind: the graph demo over a record that remembers what was saved."
  use MishkaCmsCore.Builder.Kind

  editor do
    key "test.kept"
    label "Kept graph"
    canvas(:graph)
    document(MishkaCmsBuilder.Test.KeptKind.Document)
  end
end

defmodule MishkaCmsBuilder.Test.KeptKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.KeptKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [MishkaCmsBuilder.Test.KeptKind]}}

  def call(payload), do: {:reply, payload}
end
