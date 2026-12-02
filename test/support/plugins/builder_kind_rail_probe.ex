# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.Plugins.BuilderKindRailProbe do
  @moduledoc """
  A third extension's plugin on `builder:rails` and `builder:commands` that adds a rail tab and a
  command to the graph demo kind's editor alone, naming the kind's key in `editors`: the hook it
  would use for the page editor. Its command sends the test process what it was called with.
  """
  use Phoenix.Component
  use MishkaInstaller.Event.Hook, event: "builder:rails"

  alias MishkaCmsCore.Builder.Descriptor

  @doc "The name the test process registers to hear the command."
  @spec waiter() :: atom()
  def waiter, do: __MODULE__

  @impl MishkaInstaller.Event.Hook
  def call(%{tabs: tabs} = payload), do: {:reply, %{payload | tabs: tabs ++ [rail()]}}
  def call(payload), do: {:reply, payload}

  @doc "The rail tab it adds."
  @spec rail() :: Descriptor.t()
  def rail do
    {:ok, rail} =
      Descriptor.builder(%{
        key: "probe-kind",
        kind: :rail_tab,
        label: "Probe",
        priority: 80,
        render: {__MODULE__, :body},
        editors: ["builder.graph_demo"]
      })

    rail
  end

  @doc "The command it adds, on `builder:commands` through `MishkaCmsBuilder.Test.Plugins.BuilderKindCommandProbe`."
  @spec command() :: Descriptor.t()
  def command do
    {:ok, command} =
      Descriptor.builder(%{
        key: "probe_kind_command",
        kind: :command,
        label: "Probe the session",
        priority: 90,
        run: {__MODULE__, :pressed},
        editors: ["builder.graph_demo"]
      })

    command
  end

  @doc "What the command does: tells the waiting test which session it was pressed in."
  @spec pressed(map()) :: :ok
  def pressed(ctx) do
    case Process.whereis(waiter()) do
      nil -> :ok
      pid -> send(pid, {__MODULE__, ctx.token, ctx.section})
    end

    :ok
  end

  @doc "The rail tab's body."
  def body(assigns) do
    ~H"""
    <div id="pb-probe-kind-body" class="p-3 text-[12px]">
      the probe rail drew on {@session.section}
    </div>
    """
  end
end

defmodule MishkaCmsBuilder.Test.Plugins.BuilderKindCommandProbe do
  @moduledoc "Adds `BuilderKindRailProbe.command/0` on `builder:commands`."
  use MishkaInstaller.Event.Hook, event: "builder:commands"

  alias MishkaCmsBuilder.Test.Plugins.BuilderKindRailProbe

  @impl true
  def call(%{commands: commands} = payload),
    do: {:reply, %{payload | commands: commands ++ [BuilderKindRailProbe.command()]}}

  def call(payload), do: {:reply, payload}
end
