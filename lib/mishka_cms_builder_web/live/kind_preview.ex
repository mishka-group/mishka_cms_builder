# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindPreview do
  @moduledoc """
  Preview mode of an editor kind, and the read-only look at a snapshot: the two ways the builder
  page (`MishkaCmsBuilderWeb.Live.KindHost`) shows a document nobody may change.

  ## Preview

  A kind previews when its document answers `preview/4` (`MishkaCmsCore.Builder.Kind.Info.preview?/1`):
  for a workflow, a sandbox run of the draft drawn on the canvas. `preview_toggle` (the Preview
  button, ⌘P) saves what is not saved yet and stops while `problems/2` finds an `:error`. With a
  `preview form {:window, module}` the kind's form opens next and sends the sample input with
  `MishkaCmsBuilderWeb.Live.KindHost.preview/1`; without one the preview starts at once with
  `%{}`. `start/4` runs `builder:preview:document` (a plugin changes the params or refuses) and
  the kind's `preview(:start, …)`; the page follows the `topics` it answers, every message heard
  there goes to the kind's `overlay/3` as any of its own topics' do, and the canvas is read-only
  until "Back to editing" (`preview_leave`), which calls `preview(:stop, …)` and stops following
  them. The overlay the run drew stays. The Preview button does the same while a preview is open,
  and for a kind with a `preview form` it opens the form again, for the next one.

  The bar (`bar/1`) shows the kind's `said`, then the overlay's `:line` once the kind's
  `overlay/3` sets one ("Sandbox run #12 · running Fetch"), and `:link` (`{label, path}`) as a
  link ("Open the run").

  ## Looking at a snapshot

  `snapshot_look` `{ref}` draws a named draft or a version (`snapshot/2`) on the canvas in place of
  the working draft, read-only, under `looking_bar/1`: "You are looking at v2", with "Use it as the
  draft" and "Back to the draft".

  ## Telemetry

    * `[:mishka_cms, :builder, :preview, :started]` once `start/4` is answered. Measurement
      `%{system_time}`, metadata `%{kind, resource_id, outcome}` (`kind` the editor kind's key,
      `outcome` `:started` or `:refused`).
    * `[:mishka_cms, :builder, :preview, :stopped]` once `stop/4` is answered. Measurement
      `%{duration}` (native time since the preview started), metadata `%{kind, resource_id,
      outcome}` (`:stopped` or `:refused`).
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Builder.Kind.Info

  @doc """
  Starts the kind's preview of `document` (plain maps) with `params`, through
  `builder:preview:document`. Answers what the page keeps while it lasts: the topics to follow,
  the sentence and the params it started with, and when and on what it started (`told`,
  `started_at`) for the telemetry `stop/4` sends.
  """
  @spec start(module(), map(), map(), {map(), map()}) :: {:ok, map()} | {:error, String.t()}
  def start(kind, document, params, {ctx, meta}) do
    told = %{kind: meta.section, resource_id: meta.resource_id}

    started =
      with {:ok, params} <-
             Events.before_preview(Map.merge(meta, %{params: params, document: document})),
           {:ok, %{topics: topics, said: said}} <-
             Info.editor_document!(kind).preview(:start, params, document, ctx) do
        {:ok,
         %{
           topics: topics,
           said: said,
           params: params,
           told: told,
           started_at: System.monotonic_time()
         }}
      else
        {:error, reason} when is_binary(reason) -> {:error, reason}
        _other -> {:error, gettext("The preview could not start.")}
      end

    :telemetry.execute(
      [:mishka_cms, :builder, :preview, :started],
      %{system_time: System.system_time()},
      Map.put(told, :outcome, (match?({:ok, _preview}, started) && :started) || :refused)
    )

    started
  end

  @doc "Stops the kind's preview, as `preview(:stop, …)` answers it; a refusal is its sentence."
  @spec stop(module(), map(), map(), map()) :: {:ok, String.t()} | {:error, String.t()}
  def stop(kind, document, preview, ctx) do
    stopped =
      case Info.editor_document!(kind).preview(:stop, preview.params, document, ctx) do
        {:ok, %{said: said}} -> {:ok, said}
        {:error, reason} when is_binary(reason) -> {:error, reason}
        _other -> {:error, gettext("The preview could not be stopped.")}
      end

    :telemetry.execute(
      [:mishka_cms, :builder, :preview, :stopped],
      %{
        duration: System.monotonic_time() - Map.get(preview, :started_at, System.monotonic_time())
      },
      Map.merge(Map.get(preview, :told, %{}), %{
        outcome: (match?({:ok, _said}, stopped) && :stopped) || :refused
      })
    )

    stopped
  end

  @doc "Follows (`:on`) or stops following (`:off`) the topics a preview answered."
  @spec follow(:on | :off, [String.t()]) :: :ok
  def follow(:on, topics),
    do: Enum.each(topics, &Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, &1))

  def follow(:off, topics),
    do: Enum.each(topics, &Phoenix.PubSub.unsubscribe(MishkaCmsCore.PubSub, &1))

  attr(:id, :string, default: "pb-kind-preview-bar")
  attr(:preview, :map, default: nil, doc: "the preview under way, `nil` when there is none")
  attr(:overlay, :map, default: %{})
  attr(:label, :string, default: nil, doc: "the kind's `preview label`")

  @doc """
  The Preview bar at the head of the canvas, under its toolbar: what the try is doing, and the way
  back to editing. It takes its own row, so it covers neither the toolbar nor the cards. On a narrow
  canvas the line and its link go under the label and the button.
  """
  def bar(assigns) do
    ~H"""
    <div
      :if={@preview}
      id={@id}
      role="status"
      aria-live="polite"
      data-testid="kind-preview-bar"
      class="flex flex-none justify-center border-b border-(--pb-border-strong) bg-(--pb-work) px-4 py-2"
    >
      <div class="flex min-w-0 max-w-[760px] items-center gap-2.5 @max-[560px]/canvas:flex-wrap rounded-[12px] border border-(--pb-focus-line-2) bg-(--pb-toast) py-1.5 pl-3 pr-1.5 text-white shadow-[0_14px_40px_rgba(20,18,26,.28)]">
        <span class="relative flex size-2.5 flex-none">
          <span class="absolute inline-flex size-full animate-ping rounded-full bg-(--pb-code-focus) opacity-60"></span>
          <span class="relative inline-flex size-2.5 rounded-full bg-(--pb-code-focus)"></span>
        </span>
        <span class="flex-none font-['Space_Grotesk'] text-[11px] font-bold uppercase tracking-[0.1em] text-(--pb-code-violet)">
          {@label || gettext("Preview")}
        </span>
        <span
          id={"#{@id}-line"}
          class="min-w-0 flex-1 truncate text-[12.5px] font-semibold @max-[560px]/canvas:order-1 @max-[560px]/canvas:basis-[60%]"
        >
          {@overlay[:line] || @preview.said}
        </span>
        <a
          :if={match?({_label, _path}, @overlay[:link])}
          id={"#{@id}-link"}
          href={elem(@overlay[:link], 1)}
          target="_blank"
          class="flex-none rounded-[8px] px-2 py-1 text-[11.5px] font-bold text-(--pb-code-violet) underline-offset-2 hover:underline @max-[560px]/canvas:order-1"
        >
          {elem(@overlay[:link], 0)}
        </a>
        <button
          type="button"
          id={"#{@id}-back"}
          phx-click="preview_leave"
          class="ml-auto h-[28px] flex-none rounded-[8px] bg-(--pb-toast-action) px-3 text-[11.5px] font-bold text-(--pb-code) hover:bg-(--pb-toast-action-hover) focus-visible:outline-2 focus-visible:outline-(--pb-code-focus)"
        >
          {gettext("Back to editing")}
        </button>
      </div>
    </div>
    """
  end

  attr(:id, :string, default: "pb-kind-looking")
  attr(:looking, :map, default: nil, doc: "`%{ref, label}` of the snapshot drawn, or `nil`")
  attr(:editable?, :boolean, default: true, doc: "whether this page may put it in place")

  @doc """
  The bar at the head of a snapshot drawn read-only, under the canvas's toolbar: what it is, and
  the two ways out, which go under the line on a narrow canvas. The line is never cut: it wraps.
  """
  def looking_bar(assigns) do
    ~H"""
    <div
      :if={@looking}
      id={@id}
      role="status"
      data-testid="kind-looking-bar"
      class="flex flex-none justify-center border-b border-(--pb-border-strong) bg-(--pb-work) px-4 py-2"
    >
      <div class="flex min-w-0 max-w-[760px] items-center gap-2.5 @max-[560px]/canvas:flex-wrap @max-[560px]/canvas:justify-end rounded-[12px] border border-(--pb-warning-line-2) bg-(--pb-warning-soft) py-1.5 pl-3 pr-1.5 text-(--pb-warning-2) shadow-[0_14px_40px_rgba(20,18,26,.18)]">
        <Panels.icon name={:eye} size={15} class="flex-none text-(--pb-warning-4)" />
        <span class="min-w-0 flex-1 text-[12.5px] font-semibold leading-[1.35] [overflow-wrap:anywhere] @max-[560px]/canvas:basis-[80%]">
          {gettext("You are looking at {$name}. Nothing here can be changed.", name: @looking.label)}
        </span>
        <button
          :if={@editable?}
          type="button"
          id={"#{@id}-use"}
          phx-click="snapshot_use"
          phx-value-ref={@looking.ref}
          class="h-[28px] flex-none rounded-[8px] border border-(--pb-warning-line-3) bg-(--pb-float) px-3 text-[11.5px] font-bold text-(--pb-warning-2) hover:bg-(--pb-warning-soft-4)"
        >
          {gettext("Use it as the draft")}
        </button>
        <button
          type="button"
          id={"#{@id}-back"}
          phx-click="snapshot_leave"
          class="h-[28px] flex-none rounded-[8px] bg-(--pb-inverse) px-3 text-[11.5px] font-bold text-(--pb-on-inverse) hover:bg-(--pb-inverse-hover)"
        >
          {gettext("Back to the draft")}
        </button>
      </div>
    </div>
    """
  end
end
