# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.TopbarKind.Document do
  @moduledoc """
  Test document: the graph demo's, loaded with two crumbs and a scope chip, and the words and tint
  of the kind's top bar controls (`MishkaCmsBuilder.Test.TopbarKind`). `level/1` and `tone/1`
  read what a test set with `level/2`, `may?/1` what it set with `may/2`, `load/1` the zone it set with `zone/1`.
  """
  @behaviour MishkaCmsCore.Builder.Kind.Document

  alias MishkaCmsBuilder.Dev.GraphDemo

  @impl true
  def load(ctx) do
    {:ok, loaded} = GraphDemo.Document.load(ctx)

    {:ok,
     Map.merge(loaded, %{
       saved_at: ~U[2026-01-05 20:30:00.000000Z],
       zone: :persistent_term.get({__MODULE__, :zone}, nil),
       title: "Walk C",
       crumbs: [{"Automation", "/admin/dashboard/automation"}, {"Workflows", "/admin/workflows"}],
       back: "/admin/workflows",
       chips: [%{label: "Blog", title: "The project", tone: :info}]
     })}
  end

  @impl true
  defdelegate save(document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate check(op, document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate problems(document, ctx), to: GraphDemo.Document

  @impl true
  defdelegate new_node(entry, document, ctx), to: GraphDemo.Document

  @doc "The time zone `load/1` names from now on, `nil` for none."
  def zone(zone), do: :persistent_term.put({__MODULE__, :zone}, zone)

  @doc "The Level chip's words, from the ctx's session and what a test set."
  def level(%{session: %{resource_id: _id}}),
    do: "L" <> to_string(:persistent_term.get({__MODULE__, :level}, 1)) <> " · asks every time"

  @doc "The Level chip's tint: amber at level 1, the ctx carries the actor."
  def tone(%{actor: %{id: _id}}) do
    case :persistent_term.get({__MODULE__, :level}, 1) do
      1 -> :warning
      _other -> :ok
    end
  end

  @doc "Sets the level the next `level/1` and `tone/1` read; `nil` puts 1 back."
  def level(nil, :set) do
    :persistent_term.erase({__MODULE__, :level})
    :ok
  end

  def level(level, :set), do: :persistent_term.put({__MODULE__, :level}, level)

  @doc "Whether this person sees Share and Export: the ctx carries the actor and the session."
  def may?(%{actor: %{id: _id}, session: %{resource_id: _resource}}),
    do: :persistent_term.get({__MODULE__, :may}, true)

  @doc "Sets what the next `may?/1` answers; `nil` puts `true` back."
  def may(nil, :set) do
    :persistent_term.erase({__MODULE__, :may})
    :ok
  end

  def may(may, :set), do: :persistent_term.put({__MODULE__, :may}, may)
end

defmodule MishkaCmsBuilder.Test.TopbarKind.Window do
  @moduledoc "The window the kind's top bar controls open: it names which one."
  use Phoenix.LiveComponent

  @impl true
  def render(assigns), do: ~H"<p id={@id} data-window>A window</p>"
end

defmodule MishkaCmsBuilder.Test.TopbarKind do
  @moduledoc """
  Test editor kind for the top bar: the title's press renames (`place: :title`), a Level chip on
  the status line tinted by `tone` (`place: :status`), a button in the bar and an Export entry of
  the More menu (`place: :more`), both shown only when `may?/1` answers `true`.
  """
  use MishkaCmsCore.Builder.Kind

  alias MishkaCmsBuilder.Test.TopbarKind.Document
  alias MishkaCmsBuilder.Test.TopbarKind.Window

  editor do
    key "test.topbar"
    label "Topbar graph"
    canvas(:graph)
    views([:canvas, :outline])
    document(Document)
  end

  topbar do
    action(:rename, label: "Rename", place: :title, run: {:window, Window})

    action(:level,
      label: {Document, :level},
      place: :status,
      tone: {Document, :tone},
      run: {:window, Window}
    )

    action(:share,
      label: "Share",
      icon: "hero-link",
      shown: {Document, :may?},
      run: {:window, Window}
    )

    action(:archive,
      label: "Archive",
      icon: "hero-archive-box",
      priority: 3,
      run: {:window, Window}
    )

    action(:export,
      label: "Export",
      icon: "hero-arrow-down-tray",
      place: :more,
      shown: {Document, :may?},
      run: {:window, Window}
    )
  end
end

defmodule MishkaCmsBuilder.Test.TopbarKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.TopbarKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [MishkaCmsBuilder.Test.TopbarKind]}}

  def call(payload), do: {:reply, payload}
end
