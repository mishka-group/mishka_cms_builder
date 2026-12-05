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
  `MishkaCmsBuilder.DocumentSession`), `kind`, `editable?` and `scene`. A canvas that answers
  `canvas/1` is one a kind can open on.

  `scene/2` is what the canvas draws from, worked out from the document and the kind (the graph
  canvas answers a `MishkaCmsBuilder.Graph.Scene`). The host calls it when the document changes,
  never on a render that changed only the selection, the zoom or an overlay, and hands the result
  to `canvas/1` and `event/5` as `scene`. A canvas without it is handed `nil`.

  `run/2` says what a toolbar or top bar button does to the document when its `run` is not the
  host's own (the zoom and a kind's windows are): `:tidy`, `:fit`, `{:op, kind}`, and
  `{:add, node, target}` for a node a library entry made, where `target` is a container's id, the
  place a library entry was dropped (the map `graph_drop` pushed without its `entry`: a
  `"container"` and an `"index"`, or an `"x"` and a `"y"` on the bare stage), or `nil`. `event/5`
  answers the events the canvas's own markup and hook push, with the session, the scene and the
  kind's context (`MishkaCmsCore.Builder.Kind.Document.ctx/0`, with the signed-in actor, so a
  kind's `check/3` or `new_edge/4` called from an event runs under that actor's policies), and
  `"remove"` for Delete on what is selected, `:unhandled` for the rest. Both answer with an
  outcome the host makes:

    * `{:apply, op_params}` or `{:apply_all, [op_params], label}`, through the session's funnel
      (`MishkaCmsBuilder.DocumentSession.apply_op/3`, `apply_ops/4`);
    * `{:push, event, payload}` for the canvas's hook;
    * `{:all, outcomes}`: each made in order, stopping at the first that is not (a change, then
      a push for the hook that follows it);
    * `{:then, fun}`: calls `fun` (no arguments), placed after a change in `{:all, outcomes}` to
      run only once the change was stored, such as a telemetry event that counts it;
    * `{:window, module}` or `{:window, module, params}`: opens one of the kind's windows, handed
      `params` (a form filled in ahead, such as the two ends of a line the admin dragged);
    * `{:select, selection}`: chooses a part (`{:container, id}`, `{:node, id}`, `{:edge, id}`)
      once a change before it has made it, such as the group a splice put on a line;
    * `{:reply, map}`, from `event/5` only: the map is the answer to the hook's `pushEvent`, and
      nothing else changes;
    * `{:clip, kept, outcome}`, from `event/5` only: the host keeps `kept` as the page's
      clipboard, then makes `outcome`. The clipboard stays on the server, one per page, and every
      later `event/5` finds it in the ctx as `:clip` (`nil` until something is kept);
    * `{:error, sentence}`, said in a flash, or `:none`.

  `tree/1` answers the rows of the left panel's Layers tab (`MishkaCmsBuilderWeb.Live.KindTree`)
  from the scene, in the order they are drawn, each a `t:tree_row/0`. A canvas without it has no
  Layers tab, whatever the kind's `palette tree` says.

  An event a hook pushed always gets an answer: `{:reply, map}` gives `map`, and every other
  outcome gives `%{ok: true}` when it was made and `%{ok: false}` when it was not (refused by the
  funnel, by a plugin or the kind's `check/3`, said as an error, or this page is only watching).
  A hook reads it from the promise `pushEvent` returns, so it can put back what it moved on its own
  when the server did not take the change.
  """

  @typedoc "What `run/2` and `event/5` answer, for the host to make."
  @type outcome ::
          {:apply, map()}
          | {:apply_all, [map()], String.t()}
          | {:push, String.t(), map()}
          | {:window, module()}
          | {:window, module(), map()}
          | {:all, [outcome()]}
          | {:then, (-> term())}
          | {:select, MishkaCmsBuilder.DocumentSession.selection()}
          | {:reply, map()}
          | {:clip, term(), outcome()}
          | {:error, String.t()}
          | :none

  @typedoc """
  One row of the Layers tab: the part's `id` and `type` (`:container`, `:node`, or `:edge` for a
  container's "→ target" line), its `label` and `icon`, its `depth` and `parent` (`nil` at the
  top), whether it has `children?`, the `dots` drawn beside it (problem and run states, such as
  `:error` or `:running`) and the `targets` a container's edges lead to (`[%{edge, label}]`).
  """
  @type tree_row :: %{
          required(:id) => String.t(),
          required(:type) => :container | :node | :edge,
          required(:label) => String.t(),
          required(:icon) => String.t() | nil,
          required(:depth) => non_neg_integer(),
          required(:parent) => String.t() | nil,
          required(:children?) => boolean(),
          required(:dots) => [atom()],
          required(:targets) => [%{edge: String.t(), label: String.t()}]
        }

  alias MishkaCmsCore.Builder.Descriptor
  alias MishkaCmsCore.Builder.Events

  @doc "The `MishkaCmsBuilder.Document` the canvas edits."
  @callback document_module() :: module()

  @doc "Draws the document for the `:canvas` view."
  @callback canvas(assigns :: map()) :: Phoenix.LiveView.Rendered.t()

  @doc "Draws the document as a list, for the `:outline` view."
  @callback outline(assigns :: map()) :: Phoenix.LiveView.Rendered.t()

  @doc "What the canvas draws from, worked out when the document changes."
  @callback scene(document :: term(), kind :: module()) :: term()

  @doc "What a button's `run` does to the document."
  @callback run(run :: term(), session :: struct()) :: outcome()

  @doc """
  An event the canvas's markup or hook pushed, with the session, the canvas's scene and the kind's
  context (`MishkaCmsCore.Builder.Kind.Document.ctx/0`).
  """
  @callback event(
              event :: String.t(),
              params :: map(),
              session :: struct(),
              scene :: term(),
              ctx :: map()
            ) :: outcome() | :unhandled

  @doc "The rows of the Layers tab, worked out from the scene."
  @callback tree(scene :: term()) :: [tree_row()]

  @doc """
  The ids of the Layers rows the kind keeps where they are, such as a workflow's trigger: their
  rows are not dragged. Asked with the session and the kind's context.
  """
  @callback fixed(session :: struct(), ctx :: map()) :: [String.t()]

  @optional_callbacks canvas: 1, outline: 1, scene: 2, run: 2, event: 5, tree: 1, fixed: 2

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
