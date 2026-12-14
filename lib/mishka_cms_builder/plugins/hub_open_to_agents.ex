# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Plugins.HubOpenToAgents do
  @moduledoc """
  Adds "Open to agents" (`MishkaCmsBuilderWeb.Live.OpenToAgents`) to the MCP hub, as a wide
  `:panel` part of its page (`"automation.hub"`) on the core's `"dashboard:page_parts"`
  (`MishkaCmsCoreWeb.Live.Admin.PageParts`): the documents whose agent switch is on, with Turn
  off, Open in its editor and "Open to agents…".

  The switch is the builder's (`MishkaCmsBuilder.AgentAccess`), so the builder brings its list to
  the hub, the way any extension adds a section to another's page: the hub names no module of the
  builder, and a site without the hub never asks for it. It is shown to whom may open at least one
  of the editors it lists (`MishkaCmsBuilder.OpenToAgents.targets/1`), sits after the servers
  behind the hub (`order` 45) and is hidden or moved like any section, on the hub's
  `"hub:sections"`.
  """
  use MishkaInstaller.Event.Hook, event: "dashboard:page_parts", initial: %{priority: 60}
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.OpenToAgents

  @page "automation.hub"

  @impl true
  def call(%{page: @page, kind: :panel, parts: parts} = data),
    do: {:reply, %{data | parts: parts ++ [part()]}}

  def call(data), do: {:reply, data}

  @doc "The hub's section, in the shape `MishkaCmsCoreWeb.Live.Admin.PageParts.Part` takes."
  @spec part() :: map()
  def part,
    do: %{
      key: "builder.open_to_agents",
      label: gettext_noop("Open to agents"),
      order: 45,
      area: "wide",
      component: MishkaCmsBuilderWeb.Live.OpenToAgents,
      shown?: {__MODULE__, :shown?}
    }

  @doc "Whether the reader may open at least one editor the section lists."
  @spec shown?(map()) :: boolean()
  def shown?(%{actor: actor}), do: OpenToAgents.targets(actor) != []
  def shown?(_context), do: false
end
