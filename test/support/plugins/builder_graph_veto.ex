# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.Plugins.BuilderGraphVeto do
  @moduledoc """
  A plugin that refuses to remove the node `keep` on `builder:node:before_remove_node`, and lets
  every other removal through: a `before_` plugin's veto on a graph op.

  Registered by the test that needs it rather than by the application, so a normal boot pays nothing.
  """
  use MishkaInstaller.Event.Hook, event: "builder:node:before_remove_node"

  @impl true
  def call(%{op: %{id: "keep"}} = payload),
    do: {:reply, %{payload | error: "This node is kept by a plugin."}}

  def call(payload), do: {:reply, payload}
end
