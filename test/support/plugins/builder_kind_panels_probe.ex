# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.Plugins.BuilderKindLeftProbe do
  @moduledoc """
  A third extension's plugin on `builder:rails` that adds a tab to the left panel of the chrome
  test kind's editor (`config: %{side: :left}`), and a chip that the kind's own tab draws
  (`config: %{chip_of: "step"}`), which neither panel shows.
  """
  use Phoenix.Component
  use MishkaInstaller.Event.Hook, event: "builder:rails"

  alias MishkaCmsCore.Builder.Descriptor

  @impl MishkaInstaller.Event.Hook
  def call(%{tabs: tabs} = payload),
    do: {:reply, %{payload | tabs: tabs ++ [tab("probe-left", %{side: :left}), chip()]}}

  def call(payload), do: {:reply, payload}

  defp chip, do: tab("probe-chip", %{chip_of: "step"})

  defp tab(key, config) do
    {:ok, tab} =
      Descriptor.builder(%{
        key: key,
        kind: :rail_tab,
        label: "Probe",
        priority: 80,
        icon: "box",
        render: {__MODULE__, :body},
        config: config,
        editors: ["test.chrome"]
      })

    tab
  end

  @doc "The tab's body."
  def body(assigns) do
    ~H"""
    <div id="pb-probe-left-body">the probe drew on the left of {@session.section}</div>
    """
  end
end

defmodule MishkaCmsBuilder.Test.Plugins.BuilderKindAssistantProbe do
  @moduledoc """
  A third extension's plugin on `builder:rails` that hands a tab with the key `assistant` for the
  chrome test kind's editor: it draws the Assistant in place of the builder's empty state.
  """
  use Phoenix.Component
  use MishkaInstaller.Event.Hook, event: "builder:rails"

  alias MishkaCmsCore.Builder.Descriptor

  @impl MishkaInstaller.Event.Hook
  def call(%{tabs: tabs} = payload) do
    {:ok, assistant} =
      Descriptor.builder(%{
        key: "assistant",
        kind: :rail_tab,
        label: "Helper",
        priority: 20,
        icon: "sparkle",
        render: {__MODULE__, :body},
        editors: ["test.chrome"]
      })

    {:reply, %{payload | tabs: tabs ++ [assistant]}}
  end

  def call(payload), do: {:reply, payload}

  @doc "The assistant's body."
  def body(assigns) do
    ~H"""
    <div id="pb-probe-assistant-body">a connected assistant for {@session.section}</div>
    """
  end
end
