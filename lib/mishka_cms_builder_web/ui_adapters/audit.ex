# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.UIAdapters.Audit do
  @moduledoc """
  The UI adapter of the Audit both editors draw (`MishkaCmsBuilder.AuditFinding`): how each
  piece `MishkaCmsBuilderWeb.Templates.Audit` lays out looks, in the editor's own look.

    * `audit_summary/1`: the score card: a ring of the passed checks over all checks with the score
      in its middle, the title, how many blockers and warnings are open, the note, Re-run (or "Checked as
      you edit") and, with nothing left to fix, Publish;
    * `audit_chip/1`: one filter chip;
    * `audit_group_head/1`: a group's title and its badge ("2 issues", "healthy");
    * `audit_row/1`: one finding: how bad it is, the part it is about (icon and name), the message,
      the reason, the suggestion, its fix buttons (its `fixes` slot) and a refusal under them;
    * `audit_passed_row/1`: a check that passed, a green card;
    * `audit_fix_button/1`: one fix, or "Show me";
    * `audit_note/1`: a quiet sentence, such as "Nothing to report.".

  A level is one of `:error`, `:warning`, `:note` and `:ok`. Every other component, such as the
  `skeleton/1` drawn while the rows are read, is `MishkaCmsCoreWeb.UIAdapters.Admin`'s.

  An editor kind names its own adapter in its `audit` section, and the Audit is mounted with it.
  That adapter falls back to this one, which passes its `audit_*` pieces on, so it overrides only
  what it wants to look different:

      defmodule MyKindWeb.AuditAdapter do
        use MishkaGervaz.Behaviours.UIAdapter, fallback: MishkaCmsBuilderWeb.UIAdapters.Audit

        def audit_chip(assigns), do: ...
      end
  """

  use MishkaGervaz.Behaviours.UIAdapter,
    fallback: MishkaCmsCoreWeb.UIAdapters.Admin,
    pieces: [
      :audit_summary,
      :audit_chip,
      :audit_group_head,
      :audit_row,
      :audit_passed_row,
      :audit_fix_button,
      :audit_note
    ]

  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilderWeb.Live.Panels

  @levels [:error, :warning, :note, :ok]

  attr(:id, :string, required: true, doc: "the panel's id; each part's id starts with it")
  attr(:counts, :map, required: true, doc: "`%{error, warning, note, ok}`, as the rows count")
  attr(:passed, :integer, required: true, doc: "the checks the score counts as passed")
  attr(:open, :integer, required: true, doc: "what is left to fix: errors and warnings")
  attr(:worst, :atom, default: :ok, values: @levels, doc: "the worst level, the ring's colour")
  attr(:heading, :string, default: nil, doc: "what is audited, for a piece that draws it")

  attr(:title, :string,
    required: true,
    doc: "\"Page score\", or how much is left to fix where no check says that it passed"
  )

  attr(:summary, :string, required: true, doc: "what stops a publish and how many warnings")
  attr(:note, :string, default: nil, doc: "a sentence after the summary, such as who publishes")
  attr(:rerun_event, :string, default: nil, doc: "Re-run; with none, \"Checked as you edit\"")
  attr(:publish_event, :string, default: nil, doc: "the all-clear Publish; none when `nil`")
  attr(:may_publish?, :boolean, default: true)

  @doc "The summary card over the findings."
  def audit_summary(assigns) do
    ~H"""
    <section
      id={"#{@id}-summary-card"}
      class="flex-none rounded-[14px] border border-[#ecebe6] bg-[#faf9f6] p-3"
    >
      <div class="flex items-center gap-3">
        <.audit_ring
          id={"#{@id}-score"}
          passed={@passed}
          checks={@passed + @open}
          open={@open}
          level={@worst}
        />
        <div class="min-w-0 flex-1">
          <div id={"#{@id}-title"} class="text-[13px] font-bold leading-tight text-[#1b1a18]">
            {@title}
          </div>
          <div
            id={"#{@id}-summary"}
            class="mt-1 text-[11.5px] font-medium leading-[1.45] text-[#6d6a63]"
          >
            {@summary}
          </div>
          <div
            :if={@note}
            id={"#{@id}-note"}
            class="mt-0.5 text-[11px] font-medium leading-[1.45] text-[#6d6a63]"
          >
            {@note}
          </div>
          <span
            :if={!@rerun_event}
            class="mt-1 flex items-center gap-1 text-[10.5px] font-medium text-[#6d6a63]"
          >
            <span class="size-1.5 flex-none rounded-full bg-[#1f9d6b]" />{gettext(
              "Checked as you edit"
            )}
          </span>
        </div>
        <button
          :if={@rerun_event}
          type="button"
          id={"#{@id}-rerun"}
          phx-click={@rerun_event}
          title={gettext("Check the document again")}
          class="inline-flex h-7 flex-none items-center rounded-[8px] border border-[#ecebe6] bg-white px-3 text-[11px] font-bold text-[#3a382f] hover:border-[#c3c1f0] hover:text-[#4f4bcc] max-md:h-11"
        >
          {gettext("Re-run")}
        </button>
      </div>
      <button
        :if={(@open == 0 and @publish_event) && @may_publish?}
        type="button"
        id={"#{@id}-publish"}
        phx-click={@publish_event}
        class="mt-3 inline-flex h-8 w-full items-center justify-center gap-1.5 rounded-[9px] bg-[linear-gradient(140deg,#6d69e6,#4f4bcc)] text-[12px] font-semibold text-white shadow-[0_1px_2px_rgba(30,28,24,.12)] hover:brightness-105 max-md:h-11"
      >
        <Panels.icon name={:rocket} size={14} />{gettext("Publish")}
      </button>
    </section>
    """
  end

  attr(:id, :string, required: true)
  attr(:passed, :integer, required: true, doc: "the checks that passed")
  attr(:checks, :integer, required: true, doc: "every check: passed, errors and warnings")
  attr(:open, :integer, required: true, doc: "what is left to fix")
  attr(:level, :atom, default: :ok, values: @levels, doc: "the worst level, the sweep's colour")

  @doc """
  The ring: its sweep is `passed` over `checks`, and its middle says that score out of 100, or shows a
  tick when nothing is left to fix. Where no check says that it passed there is no score: the middle is
  then a "!", since a number there reads as one, and the title beside it says how many things are left. Its colour is green from 80, amber from 50 and red under that.
  """
  def audit_ring(assigns) do
    sweep = sweep(assigns.passed, assigns.checks, assigns.open)

    assigns =
      assign(assigns,
        sweep: sweep,
        colour: colour(assigns, sweep),
        said: if(assigns.passed == 0, do: "!", else: sweep)
      )

    ~H"""
    <span
      id={@id}
      data-passed={@passed}
      data-checks={@checks}
      data-open={@open}
      class="grid size-[46px] flex-none place-items-center rounded-full"
      style={"background:conic-gradient(#{@colour} 0 #{@sweep}%, #e6e4de #{@sweep}% 100%)"}
      title={gettext("{$passed} of {$checks} checks pass", passed: @passed, checks: @checks)}
    >
      <span class="grid size-[36px] place-items-center rounded-full bg-[#faf9f6]">
        <span
          :if={@open > 0}
          class="font-['Space_Grotesk'] text-[13px] font-bold leading-none"
          style={"color:#{@colour}"}
        >
          {@said}
        </span>
        <Panels.icon :if={@open == 0} name={:check} size={20} class="text-[#1f9d6b]" />
      </span>
    </span>
    """
  end

  defp sweep(_passed, 0, 0), do: 100
  defp sweep(_passed, 0, _open), do: 0
  defp sweep(passed, checks, _open), do: round(passed * 100 / checks)

  defp colour(%{passed: 0, level: :error}, _sweep), do: "#c3373c"
  defp colour(%{passed: 0, level: :warning}, _sweep), do: "#a5691a"
  defp colour(_scored, sweep) when sweep >= 80, do: "#177a53"
  defp colour(_scored, sweep) when sweep >= 50, do: "#a5691a"
  defp colour(_scored, _sweep), do: "#c3373c"

  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:count, :integer, required: true)

  attr(:value, :string,
    required: true,
    doc: "the chip's name, `all`, `errors`, `warnings` or `passed`"
  )

  attr(:level, :string,
    required: true,
    doc: "the level it shows, pushed as `level`; `\"\"` for all"
  )

  attr(:on, :boolean, default: false)
  attr(:target, :any, required: true, doc: "the table, whose own `filter` event the chip pushes")
  attr(:tone, :atom, default: :neutral, values: [:neutral | @levels])

  @doc "A filter chip: its words, how many rows it shows, and whether it is on."
  def audit_chip(assigns) do
    ~H"""
    <button
      type="button"
      id={@id}
      data-testid="audit-filter"
      data-filter={@value}
      aria-pressed={to_string(@on)}
      phx-click="filter"
      phx-value-level={@level}
      phx-target={@target}
      class={[
        "inline-flex h-[26px] flex-none items-center gap-1.5 rounded-[8px] border px-2 text-[11px] font-semibold transition-colors",
        (@on && "border-[#d9d7f6] bg-[#f2f1fc] text-[#4f4bcc]") ||
          "border-[#ecebe6] bg-white text-[#5c5a54] hover:bg-[#f7f6f2]",
        @count == 0 && !@on && "opacity-55"
      ]}
    >
      <span :if={@tone != :neutral} class={["size-1.5 flex-none rounded-full", dot(@tone)]} />
      {@label}
      <span class="font-['Space_Grotesk'] text-[10.5px] font-bold opacity-75">{@count}</span>
    </button>
    """
  end

  attr(:id, :string, required: true)
  attr(:badge_id, :string, required: true)
  attr(:title, :string, required: true)
  attr(:issues, :integer, required: true, doc: "errors and warnings in the group")
  attr(:notes, :integer, default: 0)

  attr(:checked?, :boolean,
    default: true,
    doc: "whether any check of the group applied; with none it says \"nothing to check\""
  )

  @doc ~s(A group's head: its title and a badge, "2 issues", "1 note", "healthy" or "nothing to check".)
  def audit_group_head(assigns) do
    ~H"""
    <div id={@id} class="mb-2.5 flex items-center gap-2">
      <span class="min-w-0 truncate text-[11px] font-bold uppercase tracking-[0.08em] text-[#5c5a54]">
        {@title}
      </span>
      <span
        id={@badge_id}
        class={[
          "flex-none rounded-[6px] px-2 py-0.5 text-[10px] font-bold",
          badge_tone(@issues, @notes, @checked?)
        ]}
      >
        {badge(@issues, @notes, @checked?)}
      </span>
    </div>
    """
  end

  defp badge(0, 0, false), do: gettext("nothing to check")
  defp badge(0, 0, true), do: gettext("healthy")

  defp badge(0, notes, _checked?),
    do:
      gettext(
        ".input {$count :number}\n.match $count\none {{{$count} note}}\n* {{{$count} notes}}",
        count: notes
      )

  defp badge(issues, _notes, _checked?),
    do:
      gettext(
        ".input {$count :number}\n.match $count\none {{{$count} issue}}\n* {{{$count} issues}}",
        count: issues
      )

  defp badge_tone(0, 0, false), do: "bg-[#f2f1ec] text-[#6d6a63]"
  defp badge_tone(0, 0, true), do: "bg-[#e6f6ee] text-[#177a53]"
  defp badge_tone(0, _notes, _checked?), do: "bg-[#f2f1fc] text-[#4f4bcc]"
  defp badge_tone(_issues, _notes, _checked?), do: "bg-[#fbf0e3] text-[#8a5514]"

  attr(:id, :string, required: true)
  attr(:level, :atom, required: true, values: @levels)
  attr(:message, :string, required: true)
  attr(:detail, :string, default: nil, doc: "why it matters")
  attr(:suggestion, :string, default: nil, doc: "what to do about it")

  attr(:part, :map,
    default: nil,
    doc: "the part it is about: `%{label, icon}`, with `svg` a kind's own icon path"
  )

  attr(:count, :integer, default: 1, doc: "how many equal findings the row stands for")
  attr(:at, :integer, default: nil, doc: "which of them is chosen now, from 1")

  attr(:select, :map,
    default: nil,
    doc: "what a press on the row pushes: `%{event, type, id}`, and `field` to focus"
  )

  attr(:refused, :string, default: nil, doc: "why the last fix pressed here was not made")
  attr(:aside, :boolean, default: false, doc: "whether its one fix stands beside the words")
  slot(:fixes, doc: "the row's `audit_fix_button/1`s")

  @doc """
  One finding. A press on its words pushes `select` (the row's next part, for a row that stands
  for several). Its one fix stands beside the words, several stand under them.
  """
  def audit_row(assigns) do
    ~H"""
    <div
      id={@id}
      data-testid="kind-finding"
      data-level={@level}
      data-count={@count}
      class={[
        "group/finding relative flex gap-2.5 rounded-[12px] border px-3 py-3 transition-colors",
        card(@level),
        @select && "hover:border-[#c3c1f0]"
      ]}
    >
      <.level_mark level={@level} />
      <div class="min-w-0 flex-1">
        <.go id={"#{@id}-go"} select={@select} title={@count > 1 && position(@at, @count)}>
          <span :if={@part || @count > 1} class="mb-1 flex min-w-0 items-center gap-1.5">
            <span
              :if={@part}
              data-testid="audit-part"
              class="inline-flex min-w-0 items-center gap-1 rounded-[6px] bg-white/80 px-1.5 py-0.5 text-[10.5px] font-semibold text-[#5c5a54] ring-1 ring-[#ecebe6]"
            >
              <svg
                :if={@part[:svg]}
                width="11"
                height="11"
                viewBox="0 0 24 24"
                aria-hidden="true"
                fill="none"
                stroke="currentColor"
                stroke-width="1.9"
                stroke-linecap="round"
                stroke-linejoin="round"
                data-part-svg
                class="flex-none text-[#8a877f]"
              >
                <path d={@part.svg} />
              </svg>
              <Panels.icon
                :if={!@part[:svg]}
                name={@part.icon}
                size={11}
                class="flex-none text-[#8a877f]"
              />
              <span class="truncate">{@part.label}</span>
            </span>
            <span
              :if={@count > 1}
              data-testid="audit-repeat"
              class="flex-none rounded-[6px] bg-[#1b1a18] px-1.5 py-0.5 font-['Space_Grotesk'] text-[10px] font-bold text-white"
            >
              ×{@count}
            </span>
            <span :if={@count > 1 && @at} class="flex-none text-[10px] font-semibold text-[#8a877f]">
              {position(@at, @count)}
            </span>
          </span>
          <span class={[
            "block text-[12.5px] font-bold leading-[1.4] text-[#1b1a18]",
            @select && "group-hover/finding:text-[#4f4bcc]"
          ]}>
            {@message}
          </span>
          <span
            :if={@detail}
            class="mt-0.5 block text-[11.5px] font-medium leading-[1.5] text-[#5c5a54]"
          >
            {@detail}
          </span>
          <span
            :if={@suggestion}
            data-testid="audit-suggestion"
            class="mt-1 flex gap-1 text-[11px] font-medium leading-[1.5] text-[#6d6a63]"
          >
            <Panels.icon name={:arrow_right} size={11} class="mt-[3px] flex-none" />
            <span>{@suggestion}</span>
          </span>
        </.go>
        <div :if={@fixes != [] and not @aside} class="mt-2 flex flex-wrap items-center gap-1.5">
          {render_slot(@fixes)}
        </div>
        <p
          :if={@refused}
          role="alert"
          data-testid="audit-refused"
          class="m-0 mt-1.5 text-[11px] font-semibold leading-[1.45] text-[#a3302f]"
        >
          {@refused}
        </p>
      </div>
      <div :if={@fixes != [] and @aside} class="flex-none self-start">
        {render_slot(@fixes)}
      </div>
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:select, :map, default: nil)
  attr(:title, :any, default: nil)
  slot(:inner_block, required: true)

  defp go(%{select: nil} = assigns) do
    ~H"""
    <div id={@id} class="block min-w-0">{render_slot(@inner_block)}</div>
    """
  end

  defp go(assigns) do
    ~H"""
    <button
      type="button"
      id={@id}
      data-testid="audit-go"
      phx-click={@select.event}
      phx-value-type={@select.type}
      phx-value-id={@select.id}
      phx-value-field={@select[:field]}
      title={@title}
      class="block w-full min-w-0 rounded-[6px] text-left outline-none focus-visible:ring-2 focus-visible:ring-[#8b87ea]"
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  defp position(nil, count),
    do: gettext(".input {$count :number}\n.match $count\n* {{{$count} like it}}", count: count)

  defp position(at, count), do: gettext("{$at} of {$count}", at: at, count: count)

  attr(:id, :string, required: true)
  attr(:message, :string, required: true)
  attr(:detail, :string, default: nil)

  @doc "A check that passed: a green card with its tick, its message and the reason."
  def audit_passed_row(assigns) do
    ~H"""
    <div
      id={@id}
      data-testid="kind-finding"
      data-level="ok"
      class={["flex gap-2.5 rounded-[12px] border px-3 py-3", card(:ok)]}
    >
      <.level_mark level={:ok} />
      <div class="min-w-0 flex-1">
        <span class="block text-[12.5px] font-bold leading-[1.4] text-[#1b1a18]">{@message}</span>
        <span
          :if={@detail}
          class="mt-0.5 block text-[11.5px] font-medium leading-[1.5] text-[#5c5a54]"
        >
          {@detail}
        </span>
      </div>
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:label, :string, required: true)
  attr(:event, :any, required: true, doc: "pushed with `values`")
  attr(:values, :map, default: %{}, doc: "`phx-value-*` pairs")
  attr(:kind, :atom, default: :fix, values: [:fix, :show], doc: "`:show` is \"Show me\"")
  attr(:rule, :string, default: nil, doc: "the finding's rule, on the first fix of a row")
  attr(:fix, :string, default: nil, doc: "the fix's key")
  attr(:hint, :string, default: nil, doc: "who makes it, such as the assistant, on hover")

  @doc "One fix: a solid violet button for a fix, a quiet one for \"Show me\"."
  def audit_fix_button(assigns) do
    assigns = assign(assigns, :pairs, Enum.map(assigns.values, &value_pair/1))

    ~H"""
    <button
      type="button"
      id={@id}
      data-rule={@rule}
      data-fix={@fix}
      phx-click={@event}
      title={@hint}
      class={[
        "inline-flex min-h-[26px] items-center gap-1 rounded-[8px] px-2.5 py-1 text-start text-[11px] leading-[1.4] font-bold transition-[filter,color] motion-reduce:transition-none phx-click-loading:opacity-60 relative max-md:after:absolute max-md:after:-inset-x-1 max-md:after:-inset-y-[9px]",
        (@kind == :fix &&
           "bg-[linear-gradient(140deg,#6d69e6,#4f4bcc)] text-white shadow-[0_1px_2px_rgba(30,28,24,.12)] hover:brightness-105") ||
          "border border-[#ecebe6] bg-white text-[#5c5a54] hover:text-[#1b1a18]"
      ]}
      {@pairs}
    >
      <Panels.icon :if={@kind == :show} name={:eye} size={12} class="flex-none" />
      {@label}
    </button>
    """
  end

  defp value_pair({key, value}), do: {"phx-value-#{key}", value}

  attr(:id, :string, default: nil)
  attr(:text, :string, required: true)
  attr(:wide, :boolean, default: false, doc: "under the whole panel rather than inside a group")

  @doc "A quiet sentence, such as \"Nothing to report.\" in an empty group."
  def audit_note(assigns) do
    ~H"""
    <p
      id={@id}
      class={[
        "m-0 font-medium text-[#8a877f]",
        (@wide && "px-1 text-[11.5px]") || "px-2 py-1 text-[11px]"
      ]}
    >
      {@text}
    </p>
    """
  end

  attr(:level, :atom, required: true)

  defp level_mark(assigns) do
    ~H"""
    <span
      aria-label={level_word(@level)}
      class={[
        "mt-px grid size-[18px] flex-none place-items-center rounded-full font-['Space_Grotesk'] text-[11px] font-bold text-white",
        dot(@level)
      ]}
    >
      <Panels.icon :if={@level == :error} name={:close} size={10} />
      <span :if={@level == :warning}>!</span>
      <span :if={@level == :note}>i</span>
      <Panels.icon :if={@level == :ok} name={:check} size={10} />
    </span>
    """
  end

  defp level_word(:error), do: gettext("Stops a publish")
  defp level_word(:warning), do: gettext("Warning")
  defp level_word(:note), do: gettext("Note")
  defp level_word(_ok), do: gettext("Passed")

  defp dot(:error), do: "bg-[#c3373c]"
  defp dot(:warning), do: "bg-[#cf8a24]"
  defp dot(:note), do: "bg-[#6d69e6]"
  defp dot(_ok), do: "bg-[#1f9d6b]"

  defp card(:error), do: "border-[#f5d3d0] bg-[#fdf0ef]"
  defp card(:warning), do: "border-[#f0e1b8] bg-[#fdf8ea]"
  defp card(:note), do: "border-[#e4e2f7] bg-[#f8f7ff]"
  defp card(_ok), do: "border-[#cfe6d8] bg-[#edf7f1]"
end
