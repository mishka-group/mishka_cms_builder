# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.KeptKind.Document do
  @moduledoc """
  Test document: the graph demo's, kept per record in `:persistent_term` like a real record. Its
  `load/1` answers the document last saved, when (`saved_at`) and its draft stamp (`stamp`, a
  count of the saves); `save/2` refuses a stamp other than the record's, writes the rest with the
  next stamp, and tells the waiting test process (`waiter/0`) either way. `forget/1` drops a record.
  """
  @behaviour MishkaCmsCore.Builder.Kind.Document

  alias MishkaCmsBuilder.Dev.GraphDemo

  @doc "The name the test process registers to hear the saves."
  @spec waiter() :: atom()
  def waiter, do: __MODULE__

  @doc "Drops what was saved for the record `id`."
  @spec forget(String.t()) :: boolean()
  def forget(id), do: :persistent_term.erase({__MODULE__, id})

  @doc "Runs `work` once, right after the next `load/1` of `id` read the record."
  @spec after_next_load(String.t(), (-> term())) :: :ok
  def after_next_load(id, work), do: :persistent_term.put({__MODULE__, :after_load, id}, work)

  @impl true
  def load(%{id: id} = ctx) do
    read = read(ctx)
    work = :persistent_term.get({__MODULE__, :after_load, id}, nil)
    :persistent_term.erase({__MODULE__, :after_load, id})
    if work, do: work.()
    read
  end

  defp read(%{id: id} = ctx) do
    {:ok, loaded} = GraphDemo.Document.load(ctx)

    case :persistent_term.get({__MODULE__, id}, nil) do
      nil ->
        {:ok, Map.merge(loaded, %{saved_at: ~U[2026-01-01 00:00:00.000000Z], stamp: 0})}

      {document, saved_at, stamp} ->
        {:ok, Map.merge(loaded, %{document: document, saved_at: saved_at, stamp: stamp})}
    end
  end

  @impl true
  def save(document, %{id: id, stamp: stamp}) do
    case :persistent_term.get({__MODULE__, id}, {nil, nil, 0}) do
      {_document, _saved_at, ^stamp} ->
        saved_at = DateTime.utc_now()
        :persistent_term.put({__MODULE__, id}, {document, saved_at, stamp + 1})
        if pid = Process.whereis(waiter()), do: send(pid, {:saved, id, document})
        {:ok, %{saved_at: saved_at, stamp: stamp + 1, problems: []}}

      _newer ->
        if pid = Process.whereis(waiter()), do: send(pid, {:refused, id, document})
        {:error, "Someone saved a newer draft; reload to see it."}
    end
  end

  @doc """
  The demo's rules, and two of a record's own: a node label that begins with `Lua` and is new to
  the document is written only by an actor holding `admin:dashboard:runtime:script`, or by a
  catch-up (`ctx.catch_up`), which puts in place what the record already holds; and no node is
  ever named `Never`. A `:replace` is told to the waiting test process with its `ctx`.
  """
  @impl true
  def check(op, document, ctx) do
    told(op, ctx)

    cond do
      "Never" in labels(op) ->
        {:error, "No step is ever named Never."}

      lua_written?(op, document) and not (ctx[:catch_up] or writer?(ctx[:actor])) ->
        {:error, "Writing Lua needs the script permission."}

      true ->
        GraphDemo.Document.check(op, document, ctx)
    end
  end

  defp told(%{kind: :replace}, ctx) do
    if pid = Process.whereis(waiter()), do: send(pid, {:checked, :replace, ctx})
  end

  defp told(_op, _ctx), do: nil

  defp lua_written?(op, document) do
    held = labels(%{kind: :replace, graph: document})
    Enum.any?(labels(op), &(String.starts_with?(&1, "Lua") and &1 not in held))
  end

  defp labels(%{kind: :rename, label: label}) when is_binary(label), do: [label]

  defp labels(%{kind: :replace, graph: graph}) do
    for node <- List.wrap(field(graph, :nodes)),
        label = field(node, :label),
        is_binary(label),
        do: label
  end

  defp labels(_op), do: []

  defp field(%{} = map, key), do: Map.get(map, key) || Map.get(map, Atom.to_string(key))
  defp field(_other, _key), do: nil

  defp writer?(actor),
    do:
      MishkaCmsCore.Accounts.Checks.AccessPermissions.match?(actor, %{context: %{}},
        permissions: ["admin:dashboard:runtime:script"]
      )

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
