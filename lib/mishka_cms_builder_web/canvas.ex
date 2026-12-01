# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Canvas do
  @moduledoc """
  A canvas type: what fills the middle of the builder for an editor kind
  (`MishkaCmsCore.Builder.Kind`), and the document it edits.

  The canvas types are the `builder:canvases` registry (`MishkaCmsCore.Builder.Events`). Each entry
  is a `kind: :canvas` `MishkaCmsCore.Builder.Descriptor` whose `key` is the name a kind's
  `canvas` option says and whose `run` is a module implementing this behaviour. The builder seeds
  the registry with its own two, the same way it seeds every other registry:

    * `"flow"`, the page editor's canvas (`MishkaCmsBuilderWeb.Live.CanvasLive`), which draws a
      page, layout, component or error page in its iframe. It edits the page sections only, so it
      answers `document_module/0` and nothing else, and a kind cannot open on it yet;
    * `"graph"`, containers, nodes and edges (`MishkaCmsBuilderWeb.Live.GraphCanvas`).

  A plugin adds a canvas type the same way:

      use MishkaInstaller.Event.Hook, event: "builder:canvases"

      def call(%{canvases: canvases} = payload) do
        {:ok, sheet} =
          Descriptor.builder(%{key: "sheet", kind: :canvas, label: "Sheet", run: MyCanvas})

        {:reply, %{payload | canvases: canvases ++ [sheet]}}
      end

  ## The contract

  `document_module/0` names the `MishkaCmsBuilder.Document` the canvas edits, which
  `MishkaCmsBuilder.DocumentSession` drives. `canvas/1` and `outline/1` are function components
  the builder's host draws for the `:canvas` and `:outline` views, with `session` (the
  `MishkaCmsBuilder.DocumentSession`), `kind` and `editable?`. A canvas that answers `canvas/1` is
  one a kind can open on.
  """

  alias MishkaCmsCore.Builder.Descriptor
  alias MishkaCmsCore.Builder.Events

  @doc "The `MishkaCmsBuilder.Document` the canvas edits."
  @callback document_module() :: module()

  @doc "Draws the document for the `:canvas` view."
  @callback canvas(assigns :: map()) :: Phoenix.LiveView.Rendered.t()

  @doc "Draws the document as a list, for the `:outline` view."
  @callback outline(assigns :: map()) :: Phoenix.LiveView.Rendered.t()

  @optional_callbacks canvas: 1, outline: 1

  @doc "The builder's own canvas types, what `builder:canvases` starts from."
  @spec seed() :: [Descriptor.t()]
  def seed do
    [
      canvas("flow", "Page", MishkaCmsBuilderWeb.Live.CanvasLive, 10),
      canvas("graph", "Graph", MishkaCmsBuilderWeb.Live.GraphCanvas, 20)
    ]
  end

  defp canvas(key, label, run, priority) do
    {:ok, canvas} =
      Descriptor.builder(%{key: key, kind: :canvas, label: label, run: run, priority: priority})

    canvas
  end

  @doc "Every canvas type: the builder's own, then what plugins add."
  @spec all() :: [Descriptor.t()]
  def all, do: Events.collect(:canvases, seed())

  @doc """
  The module of the canvas type `name` names, when it is one a kind can open on: it is on
  `builder:canvases` and draws a `canvas/1`.
  """
  @spec fetch(atom() | String.t()) :: {:ok, module()} | :error
  def fetch(name) do
    key = to_string(name)

    with %{run: run} when is_atom(run) <- Enum.find(all(), &(Descriptor.key(&1) == key)),
         {:module, ^run} <- Code.ensure_loaded(run),
         true <- function_exported?(run, :canvas, 1) do
      {:ok, run}
    else
      _none -> :error
    end
  end
end
