# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.TokensKind.Tab do
  @moduledoc "A rail tab of the kind that draws with the builder's colour tokens alone."
  use Phoenix.LiveComponent

  @impl true
  def render(assigns), do: ~H"<p id={@id} class=\"text-(--pb-text)\">tab</p>"
end

defmodule MishkaCmsBuilder.Test.TokensKind.Window do
  @moduledoc "A window of the kind that draws with the builder's colour tokens alone."
  use Phoenix.LiveComponent

  @impl true
  def render(assigns), do: ~H"<p id={@id} data-window class=\"text-(--pb-text)\">A window</p>"
end

defmodule MishkaCmsBuilder.Test.TokensKind do
  @moduledoc """
  Test editor kind whose own parts read the builder's colour tokens only (`chrome` `dark
  :tokens`): the builder draws no dark-mode filter island around its footer, rail tabs, windows
  and graph stage.
  """
  use MishkaCmsCore.Builder.Kind

  alias MishkaCmsBuilder.Test.ChromeKind.Document
  alias MishkaCmsBuilder.Test.TokensKind.Tab
  alias MishkaCmsBuilder.Test.TokensKind.Window

  editor do
    key "test.tokens"
    label "Tokens graph"
    canvas(:graph)
    persists(false)
    views([:canvas, :outline, :code])
    document(Document)
  end

  chrome do
    footer({Document, :foot})
    dark(:tokens)
  end

  palette do
    tab(:steps, label: "Steps", entries: {MishkaCmsBuilder.Dev.GraphDemo.Document, :entries})
  end

  rail do
    tab(:record, label: "Workflow", icon: "sliders", render: Tab)
    tab(:note, label: "Note", icon: "box", render: {Document, :empty})
  end

  toolbar do
    action :open_window, label: "Window", run: {:window, Window}
  end
end

defmodule MishkaCmsBuilder.Test.TokensKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.TokensKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [MishkaCmsBuilder.Test.TokensKind]}}
end
