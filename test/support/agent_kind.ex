# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.AgentKind.Document do
  @moduledoc """
  Test document for an agent on a kind: the graph demo's, whose record keeps what `save/2` wrote
  and a draft stamp (a count of its saves) in `:persistent_term`, so a test reads back what was
  stored; `load/1` answers the saved document once there is one, and the record's site in its
  meta once `put_site/2` gave it one. A node's `template` data is HEEx
  (`heex_fields/0`). `check/3` refuses renaming the trigger for an agent only, and every save is
  told to the waiting test process. `forget/1` drops a record's.
  """
  @behaviour MishkaCmsCore.Builder.Kind.Document

  alias MishkaCmsBuilder.Dev.GraphDemo

  @doc "The name the test process registers to hear the saves."
  @spec waiter() :: atom()
  def waiter, do: __MODULE__

  @doc "What the record `id` holds: `{stamp, document}`, `{0, nil}` before its first save."
  @spec stored(String.t()) :: {non_neg_integer(), map() | nil}
  def stored(id), do: :persistent_term.get({__MODULE__, id}, {0, nil})

  @doc "Drops what the record `id` holds, and its site."
  @spec forget(String.t()) :: boolean()
  def forget(id) do
    :persistent_term.erase({__MODULE__, :site, id})
    :persistent_term.erase({__MODULE__, id})
  end

  @doc "Puts the record `id` on `site_id`, as a kind whose records each belong to one site."
  @spec put_site(String.t(), String.t()) :: :ok
  def put_site(id, site_id), do: :persistent_term.put({__MODULE__, :site, id}, site_id)

  @impl true
  def heex_fields, do: ["template"]

  @impl true
  def load(%{id: id} = ctx) do
    {:ok, loaded} = GraphDemo.Document.load(ctx)
    loaded = sited(loaded, :persistent_term.get({__MODULE__, :site, id}, nil))

    case stored(id) do
      {0, nil} -> {:ok, Map.put(loaded, :stamp, 0)}
      {stamp, document} -> {:ok, %{loaded | document: document} |> Map.put(:stamp, stamp)}
    end
  end

  defp sited(loaded, nil), do: loaded

  defp sited(loaded, site_id),
    do: Map.update(loaded, :meta, %{site_id: site_id}, &Map.put(&1 || %{}, :site_id, site_id))

  @doc "The graph demo's library of steps."
  defdelegate entries(ctx), to: GraphDemo.Document

  @impl true
  defdelegate new_node(entry, graph, ctx), to: GraphDemo.Document

  @impl true
  def save(document, %{id: id, stamp: stamp}) do
    {kept, _document} = stored(id)

    case kept == stamp do
      true ->
        :persistent_term.put({__MODULE__, id}, {stamp + 1, document})
        if pid = Process.whereis(waiter()), do: send(pid, {:saved, id, document})
        {:ok, %{saved_at: DateTime.utc_now(), stamp: stamp + 1, problems: []}}

      false ->
        {:error, "Someone saved a newer draft; reload to see it."}
    end
  end

  @impl true
  def check(%{kind: :rename, id: "trigger"}, _graph, %{agent: agent}) when is_binary(agent),
    do: {:error, "Only a person renames the trigger."}

  def check(op, document, ctx), do: GraphDemo.Document.check(op, document, ctx)

  @impl true
  defdelegate problems(document, ctx), to: GraphDemo.Document
end

defmodule MishkaCmsBuilder.Test.AgentKind do
  @moduledoc "Test editor kind: the graph demo, shared by everyone who opens it."
  use MishkaCmsCore.Builder.Kind

  editor do
    key "test.agent"
    label "Agent graph"
    canvas(:graph)
    permissions(["admin:dashboard:runtime:page"])
    document(MishkaCmsBuilder.Test.AgentKind.Document)
  end

  palette do
    tab(:steps, label: "Steps", entries: {MishkaCmsBuilder.Test.AgentKind.Document, :entries})
  end
end

defmodule MishkaCmsBuilder.Test.AgentKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.AgentKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [MishkaCmsBuilder.Test.AgentKind]}}

  def call(payload), do: {:reply, payload}
end
