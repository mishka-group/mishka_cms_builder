# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.Plugins.AgentConnectPlugin do
  @moduledoc """
  A package that tells a person where an agent connects, as `builder:agent:connect` allows: one
  entry under the Assistant tab's switch.
  """
  use MishkaInstaller.Event.Hook, event: "builder:agent:connect"

  @impl true
  def call(%{entries: entries} = payload),
    do:
      {:reply,
       %{payload | entries: entries ++ [%{label: "Address", value: "https://hub.example/mcp"}]}}
end
