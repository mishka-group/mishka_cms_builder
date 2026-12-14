# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.Plugins.AgentConnectPlugin do
  @moduledoc """
  A package that tells a person where an agent connects, as `builder:agent:connect` allows: a
  picker of two agents, each with its own setup (`commands/0`), the address, then the site it was
  asked for when there is one. An entry of another shape is added too, which the card drops.
  """
  use MishkaInstaller.Event.Hook, event: "builder:agent:connect"

  @address "https://hub.example/mcp"

  @impl true
  def call(%{entries: entries} = payload) do
    added =
      [
        %{label: "Your agent", choices: choices()},
        %{label: "Address", value: @address},
        %{label: "Broken", value: 42}
      ] ++ site(payload[:site_id])

    {:reply, %{payload | entries: entries ++ added}}
  end

  @doc "Each agent's command, longer than the side panel is wide."
  @spec commands() :: %{String.t() => String.t()}
  def commands do
    %{
      "claude_code" =>
        "claude mcp add --transport http mishka-content #{@address} --scope project",
      "codex" => "codex mcp add mishka-content --url #{@address}\ncodex mcp login mishka-content"
    }
  end

  defp choices do
    [
      %{
        key: "claude_code",
        label: "Claude Code",
        blocks: [
          %{title: "Add it", sub: "In a terminal", text: commands()["claude_code"]},
          %{note: true, text: "A browser opens on this site."}
        ]
      },
      %{key: "codex", label: "Codex", blocks: [%{title: "Add it", text: commands()["codex"]}]},
      %{key: "Not A Key", label: "Dropped", blocks: [%{text: "never drawn"}]}
    ]
  end

  defp site(site_id) when is_binary(site_id), do: [%{label: "Site", value: site_id}]
  defp site(_site_id), do: []
end
