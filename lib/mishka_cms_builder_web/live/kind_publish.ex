# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindPublish do
  @moduledoc """
  What an editor kind keeps beyond its working draft, through the builder page
  (`MishkaCmsBuilderWeb.Live.KindHost`): publishing it, and saving it as a named draft.

  ## Publish

  A kind publishes when its document answers `publish/3` (`MishkaCmsCore.Builder.Kind.Info.stage?/1`).
  `stage_publish` saves what is not saved yet, then stops while `problems/2` finds an `:error`
  ("Fix 2 things first: URL is required, and 1 more.", and the Checks tab opens). With a `stage publish {:window, module}` the
  kind's form opens next, and sends what it asked with `MishkaCmsBuilderWeb.Live.KindHost.publish/1`;
  without one the kind publishes at once with `%{}`. `publish/4` then runs `builder:publish:before`
  (a plugin refuses with its sentence), the kind's `publish/3` and `builder:publish:after`, the
  kind's `said` is shown, and the stage's words (`stage/2`) are read again.

  ## Who publishes

  A kind's `stage may` (`may?/2`) answers, with the editor's ctx, whether this person may publish.
  With a `stage read`, the page reads the record once for the stage's words, its look and `may`
  (`staged/2`), off the page's process after each save or publish.
  When it does not, the page draws no publish button and no publish entry in the stage menu or
  ⌘K, and a `stage_publish` or a window's `publish/1` that reaches the page anyway is refused with
  `not_yours/0`.

  ## A refused publish keeps the window

  When a publish the kind's window asked for is refused (the checks, a plugin, the kind's own
  `publish/3`), the window stays open, and is handed what it sent as `params.typed` (with
  `params.refused`, the sentence), so it can draw the form again with what was typed.

  ## Named drafts

  A kind keeps named drafts when one of its sheet tabs (`builder:sheet:tabs`) says
  `config: %{drafts: true}`. Its `run` `{module, function}` saves one, called with
  `%{name, replace, document, ctx}` (`replace` the id of a draft of that name to write over, or
  `nil`) and answering `{:ok, %{id, name}}`, `{:clash, %{id, name}}` when that name is taken, or
  `{:error, sentence}`. "Save a named draft" (⌘S, or the stage's menu) opens `DraftWindow`, the
  Gervaz form of `MishkaCmsBuilder.KindDraftName`; `save_draft/3` runs `builder:draft:before_save`,
  the tab's `run` and `builder:draft:after_save`. A clash asks: Update it, or Save as a copy.

  ## Telemetry

    * `[:mishka_cms, :builder, :publish, :start | :stop | :exception]`, a span around `publish/4`.
      Metadata `%{section, resource_id}`; `:stop` adds `outcome: :published | :refused` and
      `reason` when refused.
    * `[:mishka_cms, :builder, :draft, :saved]` once `save_draft/3` is answered. Measurement
      `%{count: 1}`, metadata `%{kind, resource_id, outcome}` (`kind` the editor kind's key,
      `outcome` `:saved`, `:clash` or `:refused`).
  """
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.AuditFinding
  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Builder.Kind.Info
  alias MishkaCmsCore.Localized

  @typedoc "Who acts and on what, as the gates are handed it."
  @type meta :: %{
          section: String.t(),
          resource_id: String.t() | nil,
          site_id: String.t() | nil,
          actor_id: String.t() | nil
        }

  @doc """
  The stage for `kind`: `label` ("Publish v3", the kind's `stage label`, "Publish" without one),
  `pill` (the version pill's words, `nil` without one), `locked` (what the dulled button says on
  hover to a person `stage may` refuses, the kind's `stage locked`; `nil` keeps the builder's own
  sentence) and `state`, the look the button takes
  (the kind's `stage state`: `:changes`, `:blocked` or `:live`; `:changes` without one, or when it
  answers anything else). `nil` when the kind does not publish.
  """
  @spec stage(module(), map()) ::
          %{
            label: String.t(),
            pill: String.t() | nil,
            locked: String.t() | nil,
            state: :changes | :blocked | :live
          }
          | nil
  def stage(kind, ctx) do
    ctx = read(kind, ctx)

    case Info.stage?(kind) do
      true ->
        %{
          label: label(kind, ctx),
          pill: words(Info.stage_pill(kind), ctx),
          locked: words(Info.stage_locked(kind), ctx),
          state: state(Info.stage_state(kind), ctx)
        }

      false ->
        nil
    end
  end

  @states [:changes, :blocked, :live]

  defp state({:ok, {module, function}}, ctx) do
    case apply(module, function, [ctx]) do
      state when state in @states -> state
      _other -> :changes
    end
  end

  defp state(:error, _ctx), do: :changes

  defp label(kind, ctx), do: words(Info.stage_label(kind), ctx) || gettext("Publish")

  defp words({:ok, text}, _ctx) when is_binary(text), do: text

  defp words({:ok, {module, function}}, ctx) do
    case apply(module, function, [ctx]) do
      text when is_binary(text) -> text
      _none -> nil
    end
  end

  defp words(_none, _ctx), do: nil

  @doc """
  Whether the person `ctx` names may publish: the kind's `stage may` `{module, function}` called
  with `ctx`, which must answer `true`; everyone may when the kind names none.
  """
  @spec may?(module(), map()) :: boolean()
  def may?(kind, ctx) do
    case Info.stage_may(kind) do
      {:ok, {module, function}} -> apply(module, function, [read(kind, ctx)]) == true
      :error -> true
    end
  end

  @doc """
  The stage (`stage/2`) and whether this person may publish (`may?/2`) together, from one read of
  the record: the kind's `stage read` is called once and its answer handed to every function of
  the section in its ctx under `stage`.
  """
  @spec staged(module(), map()) :: {map() | nil, boolean()}
  def staged(kind, ctx) do
    ctx = read(kind, ctx)
    {stage(kind, ctx), may?(kind, ctx)}
  end

  defp read(_kind, %{stage: _read} = ctx), do: ctx

  defp read(kind, ctx) do
    case Info.stage_read(kind) do
      {:ok, {module, function}} -> Map.put(ctx, :stage, apply(module, function, [ctx]))
      :error -> ctx
    end
  end

  @doc "What a person who may not publish is told when a publish reaches the page anyway."
  @spec not_yours() :: String.t()
  def not_yours, do: gettext("You may change this draft, but not publish it.")

  @doc """
  Why a press of the stage is refused before anything is asked, or `nil`: the page only watches,
  or the document has `:error` problems. The sentence names the first of them and counts every
  finding that stops a publish (`MishkaCmsBuilder.AuditFinding.stops?/1`), as the Audit it opens and
  the top bar do. A document with only warnings that hold is not refused here: the kind's window
  names them.
  """
  @spec refusal([map()], boolean()) :: {:watching, String.t()} | {:fix, String.t()} | nil
  def refusal(_findings, false), do: {:watching, gettext("Only the editor publishes.")}

  def refusal(findings, true) do
    case Enum.find(findings, &(&1[:level] == :error)) do
      nil -> nil
      first -> {:fix, fix(Enum.count(findings, &AuditFinding.stops?/1), first[:message])}
    end
  end

  @doc """
  What stops a publish or a preview while the document has `count` things to fix, naming the first
  error's `message`: "Fix 3 things first: URL is required, and 2 more."
  """
  @spec fix(pos_integer(), String.t() | nil) :: String.t()
  def fix(count, first) when is_binary(first) and first != "" do
    gettext(
      ".input {$count :number}\n.match $count\none {{Fix 1 thing first: {$first}.}}\n* {{Fix {$count} things first: {$first}, and {$more} more.}}",
      first: String.trim_trailing(first, "."),
      more: count - 1,
      count: count
    )
  end

  def fix(count, _first),
    do:
      gettext(
        ".input {$count :number}\n.match $count\none {{Fix 1 thing first.}}\n* {{Fix {$count} things first.}}",
        count: count
      )

  @doc """
  Publishes `document` (plain maps) with the form's `params`: `builder:publish:before`, the kind's
  `publish/3`, `builder:publish:after`. Answers the kind's sentence, or why it was refused.
  """
  @spec publish(module(), map(), map(), {map(), meta()}) ::
          {:ok, String.t()} | {:error, String.t()}
  def publish(kind, document, params, {ctx, meta}) do
    span = %{section: meta.section, resource_id: meta.resource_id}

    :telemetry.span([:mishka_cms, :builder, :publish], span, fn ->
      outcome = published(kind, document, params, {ctx, meta})
      {outcome, Map.merge(span, outcome_meta(outcome, :published))}
    end)
  end

  defp published(kind, document, params, {ctx, meta}) do
    with :ok <- Events.before_publish(Map.put(meta, :document, document)),
         {:ok, %{said: said}} <- Info.editor_document!(kind).publish(document, params, ctx) do
      Events.after_publish(%{record_id: meta.resource_id, section: meta.section, stage: :live})
      {:ok, said}
    else
      {:error, reason} when is_binary(reason) -> {:error, reason}
      _other -> {:error, gettext("It could not be published.")}
    end
  end

  defp outcome_meta({:ok, _said}, done), do: %{outcome: done}
  defp outcome_meta({:error, reason}, _done), do: %{outcome: :refused, reason: reason}

  @doc "The kind's named drafts tab (`config: %{drafts: true}`), or `nil` when it keeps none."
  @spec drafts_tab([map()]) :: map() | nil
  def drafts_tab(tabs),
    do: Enum.find(tabs, &match?(%{config: %{drafts: true}, run: {_m, _f}}, &1))

  @doc """
  Saves `document` (plain maps) as the named draft `name` through the drafts tab's `run`, between
  `builder:draft:before_save` and `builder:draft:after_save`. `replace` is the id of the draft of
  that name to write over, `nil` to make a new one.
  """
  @spec save_draft(map(), {String.t(), String.t() | nil}, {map(), map(), meta()}) ::
          {:ok, map()} | {:clash, map()} | {:error, String.t()}
  def save_draft(%{run: {module, function}}, {name, replace}, {document, ctx, meta}) do
    payload = Map.merge(meta, %{document: document, name: name})

    saved =
      with :ok <- Events.before_draft_save(payload),
           {:ok, %{id: id} = saved} <-
             apply(module, function, [
               %{name: name, replace: replace, document: document, ctx: ctx}
             ]) do
        Events.after_draft_save(Map.merge(meta, %{record_id: id, name: saved[:name] || name}))
        {:ok, Map.put_new(saved, :name, name)}
      else
        {:clash, %{} = taken} -> {:clash, Map.put_new(taken, :name, name)}
        {:error, reason} when is_binary(reason) -> {:error, reason}
        _other -> {:error, gettext("The draft could not be saved.")}
      end

    :telemetry.execute([:mishka_cms, :builder, :draft, :saved], %{count: 1}, %{
      kind: meta.section,
      resource_id: meta.resource_id,
      outcome: draft_outcome(saved)
    })

    saved
  end

  defp draft_outcome({:ok, _saved}), do: :saved
  defp draft_outcome({:clash, _taken}), do: :clash
  defp draft_outcome({:error, _reason}), do: :refused

  @doc "The name a copy of the draft `name` takes when that name is taken."
  @spec copy_name(String.t()) :: String.t()
  def copy_name(name), do: Localized.plain("default", gettext_noop("{$name} copy"), name: name)
end

defmodule MishkaCmsBuilderWeb.Live.KindPublish.DraftWindow do
  @moduledoc """
  The window "Save a named draft" opens (`MishkaCmsBuilderWeb.Live.KindPublish`): the Gervaz form
  of `MishkaCmsBuilder.KindDraftName`, and, when the name is taken (`params.clash`), the question
  the page editor asks: Update it, or Save as a copy (`draft_save_as` `{name, replace}`). Under the
  name, `PbCount` shows how many of the 60 letters are used, as they are typed (Gervaz draws the
  `maxlength` but no count).
  """
  use Phoenix.LiveComponent
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilderWeb.Live.KindHost
  alias MishkaCmsBuilderWeb.Live.KindPublish
  alias MishkaCmsBuilderWeb.Live.Panels

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :clash, assigns.params[:clash])

    ~H"""
    <div id={@id} data-testid="kind-draft-window" class="flex flex-col">
      <header class="flex items-start gap-3 border-b border-(--pb-divider) px-5 py-4">
        <span class="grid size-9 flex-none place-items-center rounded-[10px] bg-(--pb-fill) text-(--pb-focus)">
          <Panels.icon name={:layers} size={18} />
        </span>
        <span class="min-w-0 flex-1">
          <h2 class="font-['Space_Grotesk'] text-[15px] font-bold text-(--pb-ink)">
            {gettext("Save a named draft")}
          </h2>
          <p class="mt-0.5 text-[12px] font-medium leading-[1.5] text-(--pb-text-muted)">
            {gettext(
              "Keeps the canvas as it is now under a name. Open it again from History and versions."
            )}
          </p>
        </span>
        <button
          type="button"
          phx-click={KindHost.leave_window()}
          title={gettext("Close")}
          aria-label={gettext("Close")}
          class="grid size-[30px] flex-none place-items-center rounded-[9px] text-(--pb-text-muted) hover:bg-(--pb-hover)"
        >
          <Panels.icon name={:close} size={18} />
        </button>
      </header>
      <div
        :if={@clash}
        id="pb-kind-draft-clash"
        role="alert"
        class="mx-5 mt-4 rounded-[10px] border border-(--pb-warning-line-4) bg-(--pb-warning-soft-3) px-3 py-2.5"
      >
        <p class="text-[12px] font-semibold leading-[1.5] text-(--pb-warning-3)">
          {gettext("A draft called “{$name}” already exists.", name: @clash.name)}
        </p>
        <div class="mt-2 flex items-center gap-2">
          <button
            type="button"
            id="pb-kind-draft-update"
            phx-click="draft_save_as"
            phx-value-name={@clash.name}
            phx-value-replace={@clash.id}
            class="h-7 rounded-[8px] bg-(--pb-inverse) px-2.5 text-[11px] font-bold text-(--pb-on-inverse) hover:bg-(--pb-inverse-hover)"
          >
            {gettext("Update it")}
          </button>
          <button
            type="button"
            id="pb-kind-draft-copy"
            phx-click="draft_save_as"
            phx-value-name={KindPublish.copy_name(@clash.name)}
            class="h-7 rounded-[8px] border border-(--pb-border-strong) bg-(--pb-float) px-2.5 text-[11px] font-bold text-(--pb-text-3) hover:bg-(--pb-hover)"
          >
            {gettext("Save as a copy")}
          </button>
        </div>
      </div>
      <div class="px-5 pb-5 pt-3">
        <div id={"#{@id}-name"}>
          <.live_component
            module={MishkaGervaz.Form.Web.Live}
            id={"#{@id}-form"}
            resource={MishkaCmsBuilder.KindDraftName}
            current_user={@current_user}
            notify_dirty
          />
        </div>
        <p
          id={"#{@id}-count"}
          phx-hook="PbCount"
          phx-update="ignore"
          data-for={"#{@id}-name"}
          data-field="name"
          data-max="60"
          aria-live="polite"
          class="mt-1.5 text-right font-['Space_Grotesk'] text-[11px] font-bold text-(--pb-text-muted) data-[full]:text-(--pb-danger-4)"
        >
          0 / 60
        </p>
      </div>
    </div>
    """
  end
end
