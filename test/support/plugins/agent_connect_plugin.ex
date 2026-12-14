# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.Plugins.AgentConnectPlugin do
  @moduledoc """
  A package that tells a person where an agent connects, as `builder:agent:connect` allows: one
  entry under the Assistant tab's switch, then the site it was asked for when there is one.
  """
  use MishkaInstaller.Event.Hook, event: "builder:agent:connect"

  @impl true
  def call(%{entries: entries} = payload) do
    added = [%{label: "Address", value: "https://hub.example/mcp"} | site(payload[:site_id])]
    {:reply, %{payload | entries: entries ++ added}}
  end

  defp site(site_id) when is_binary(site_id), do: [%{label: "Site", value: site_id}]
  defp site(_site_id), do: []
end
