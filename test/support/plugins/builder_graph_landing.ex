# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.Plugins.BuilderGraphLanding do
  @moduledoc """
  A plugin that lands a write inside the graph change that asks it, as
  `MishkaCmsBuilder.Test.Plugins.BuilderNodeLanding` does for a page: `builder:node:before_rename`
  is asked between a `MishkaCmsBuilder.DocumentSession` change's read and its write, so a write queued
  with `land/1` is exactly another writer storing the session at that moment. Every time it is
  asked it says so, which is how a test knows the change was tried again.

  Registered by the test that needs it rather than by the application, so a normal boot pays nothing.
  """
  use MishkaInstaller.Event.Hook, event: "builder:node:before_rename"

  @doc "Queues `write` for the next time this plugin is asked in the calling process."
  @spec land((-> term())) :: :ok
  def land(write) when is_function(write, 0) do
    send(self(), {__MODULE__, :land, write})
    :ok
  end

  @impl true
  def call(payload) do
    receive do
      {__MODULE__, :land, write} -> write.()
    after
      0 -> :ok
    end

    send(self(), {__MODULE__, :asked})
    {:reply, payload}
  end
end
