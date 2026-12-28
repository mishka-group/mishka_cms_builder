# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Plugins.CloseToAgents do
  @moduledoc """
  Turns agents off for a page, a layout, an error page or a component that is deleted for good
  (`MishkaCmsBuilder.AgentAccess.forget/2`), so its switch does not outlive it in "Open to agents". One
  that is archived keeps its switch: it may come back.

  One plugin per permanent destroy of the four resources, each on the announcement
  `MishkaCmsCore.Runtime.Resources.Notifiers.PluginHook` fires after the destroy commits, such as
  `cms_core:page:after_permanent_destroy` and its master's twin
  `cms_core:page:after_master_permanent_destroy` (`plugins/0`). A kind's record is its package's, which
  turns agents off for the ones it deletes.
  """

  alias MishkaCmsBuilder.AgentAccess

  @doc """
  Turns the module into the plugin on `event`, which announces a deleted document of `section`.

      use MishkaCmsBuilder.Plugins.CloseToAgents,
        section: :page,
        event: PluginHook.event_name(MishkaCmsCore.Runtime.Page, :permanent_destroy)
  """
  defmacro __using__(opts) do
    event = Keyword.fetch!(opts, :event)
    section = Keyword.fetch!(opts, :section)

    quote do
      use MishkaInstaller.Event.Hook, event: unquote(event), initial: %{priority: 50}

      @section unquote(section)

      @impl true
      def call(%{id: id} = document) do
        unquote(AgentAccess).forget(@section, id)
        {:reply, document}
      end

      def call(document), do: {:reply, document}
    end
  end

  @doc "The plugins, one per section and permanent destroy, for the package to start."
  @spec plugins() :: [module()]
  def plugins do
    [
      __MODULE__.Page.Destroy,
      __MODULE__.Page.MasterDestroy,
      __MODULE__.Layout.Destroy,
      __MODULE__.Layout.MasterDestroy,
      __MODULE__.ErrorPage.Destroy,
      __MODULE__.ErrorPage.MasterDestroy,
      __MODULE__.Component.Destroy,
      __MODULE__.Component.MasterDestroy
    ]
  end
end

for {name, section, resource} <- [
      {Page, :page, MishkaCmsCore.Runtime.Page},
      {Layout, :layout, MishkaCmsCore.Runtime.Layout},
      {ErrorPage, :error_page, MishkaCmsCore.Runtime.ErrorPage},
      {Component, :component, MishkaCmsCore.Runtime.Component}
    ],
    {twin, action} <- [
      {Destroy, :permanent_destroy},
      {MasterDestroy, :master_permanent_destroy}
    ] do
  defmodule Module.concat([MishkaCmsBuilder.Plugins.CloseToAgents, name, twin]) do
    @moduledoc "Turns agents off for a deleted #{section} (`#{action}`)."

    use MishkaCmsBuilder.Plugins.CloseToAgents,
      section: section,
      event: MishkaCmsCore.Runtime.Resources.Notifiers.PluginHook.event_name(resource, action)
  end
end
