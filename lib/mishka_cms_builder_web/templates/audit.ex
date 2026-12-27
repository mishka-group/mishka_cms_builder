# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Templates.Audit do
  @moduledoc """
  A MishkaGervaz custom table template: the Audit both editors draw in their right rail, over
  `MishkaCmsBuilder.AuditFinding`.

  Top to bottom: the summary card, the insight cards (the table's `before_table` slot, which
  `MishkaCmsBuilderWeb.Live.KindAudit` fills from `builder:audit:insights`; nothing at all when
  there is none), the filter chips (All, Stops a publish, Warnings, Passed; a chip with nothing to
  show is left out unless it is on), then the rows in their groups, each group's head with its
  badge, and "Nothing to report." in a listed group that holds nothing.

  ## What it reads

  The rows are the read's: `state.loaded_records` (`keep_loaded_records true`), already folded and
  filtered by the level chip. What is counted over every row, whatever chip is on (the summary,
  the chips' numbers, the group badges), and the editor's words and events come from the table's
  `path_params` (`t:MishkaCmsBuilder.AuditFinding.context/0`), so they show at once, even while
  the rows are read.

  ## Which presses go where

  The chips push the table's own `filter` event (`phx-target={@myself}`), with `level` empty for
  All. A row's press (`select`), its fixes (`audit_fix`, with `rule`, `fix`, `targets` and `id`),
  "Show me", Re-run and Publish carry no target and land in the editor's page.

  ## How it looks

  Each piece is drawn by the table's UI adapter's `audit_*` function: the adapter the Audit is
  mounted with (an editor kind's `audit ui_adapter`), else the resource's,
  `MishkaCmsBuilderWeb.UIAdapters.Audit`, whose pieces a kind's adapter takes by falling back to
  it. The skeleton drawn while the rows are read is the same adapter's `skeleton/1`.
  """

  use MishkaGervaz.Table.Behaviours.Template
  use Gettext, backend: MishkaCmsCore.Gettext

  import MishkaGervaz.Helpers, only: [dynamic_component: 1]

  alias MishkaCmsBuilder.AuditFinding
  alias MishkaGervaz.Table.Templates.Shared

  @words %{"error" => "errors", "warning" => "warnings", "note" => "notes", "ok" => "passed"}

  @impl true
  def name, do: :builder_audit

  @impl true
  def label, do: gettext("Audit")

  @impl true
  def icon, do: "hero-shield-check"

  @impl true
  def description, do: gettext("What to fix in the document before it is published")

  @impl true
  def features, do: [:filter]

  @impl true
  def default_options, do: []

  @impl true
  def render_loading(assigns), do: panel(assign(assigns, :rows, nil))

  @impl true
  def render(assigns), do: panel(assign(assigns, :rows, assigns.state.loaded_records || []))

  @impl true
  def render_item(%{record: record, static: static, state: state} = assigns) do
    assigns =
      assign(assigns,
        row: record,
        id: static.id,
        ui: static.ui_adapter,
        context: state.path_params
      )

    finding(assigns)
  end

  defp panel(%{state: state, static: static} = assigns) do
    context = state.path_params
    summary = context[:summary] || AuditFinding.summary([], [])
    filter = filter_word(state.filter_values)

    assigns =
      assign(assigns,
        id: static.id,
        context: context,
        summary: summary,
        filter: filter,
        ui: static.ui_adapter,
        findings?: (context[:findings] || []) != [],
        insights: assigns[:before_table] || [],
        shown: shown(summary.groups, assigns.rows, filter)
      )

    ~H"""
    <div
      id={@id}
      data-testid="audit-panel"
      data-filter={@filter}
      class="flex min-h-0 flex-1 flex-col gap-3.5 overflow-y-auto p-3.5 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
    >
      <.dynamic_component
        module={@ui}
        function={:audit_summary}
        id={@id}
        counts={@summary.counts}
        passed={@summary.passed}
        open={@summary.open}
        worst={@summary.worst}
        heading={@context[:heading] || gettext("Audit")}
        title={title(@summary.counts, @context[:heading])}
        summary={summary_line(@summary.counts, @context[:publish_event], @context[:live])}
        note={@context[:note]}
        rerun_event={@context[:rerun_event]}
        publish_event={@context[:publish_event]}
        may_publish?={Map.get(@context, :may_publish?, true)}
      />

      <div :if={@insights != []} id={"#{@id}-insights"} class="flex flex-none flex-col gap-2.5">
        {render_slot(@insights)}
      </div>

      <div
        :if={@findings?}
        id={"#{@id}-filters"}
        role="toolbar"
        aria-label={gettext("Show")}
        class="flex flex-none flex-wrap gap-1.5"
      >
        <.dynamic_component
          :for={{value, level, label, tone, count} <- chips(@summary.counts, @filter)}
          module={@ui}
          function={:audit_chip}
          id={"#{@id}-filter-#{value}"}
          label={label}
          value={value}
          level={level}
          count={count}
          tone={tone}
          on={@filter == value}
          target={@myself}
        />
      </div>

      <.dynamic_component
        :if={is_nil(@rows) and @findings?}
        module={@static.ui_adapter}
        function={:skeleton}
        rows={3}
        row_class="mb-[7px] h-[54px] rounded-[12px] border border-[#f0efea] bg-[#faf9f6]"
      />

      <section :for={group <- @shown} id={"#{@id}-group-#{group.slug}"} class="flex-none">
        <.dynamic_component
          module={@ui}
          function={:audit_group_head}
          id={"#{@id}-group-#{group.slug}-head"}
          badge_id={"#{@id}-badge-#{group.slug}"}
          title={group.title}
          issues={group.issues}
          notes={group.notes}
          checked?={group.rows != []}
        />
        <div class="flex flex-col gap-[7px]">
          <.render_item :for={row <- group.rows} record={row} static={@static} state={@state} />
          <.dynamic_component
            :if={group.rows == []}
            module={@ui}
            function={:audit_note}
            text={gettext("No check applies to this document yet.")}
          />
        </div>
      </section>

      <.dynamic_component
        :if={@rows != nil and @shown == [] and @findings?}
        module={@ui}
        function={:audit_note}
        id={"#{@id}-empty-filter"}
        text={empty_filter(@filter)}
        wide
      />

      {Shared.render_overlays(assigns)}
    </div>
    """
  end

  attr(:row, :map, required: true)
  attr(:id, :string, required: true)
  attr(:ui, :atom, required: true)
  attr(:context, :map, required: true)

  defp finding(%{row: %{level: :ok}} = assigns) do
    ~H"""
    <.dynamic_component
      module={@ui}
      function={:audit_passed_row}
      id={row_id(@id, @row)}
      message={@row.message}
      detail={@row.detail}
    />
    """
  end

  defp finding(assigns) do
    selection = assigns.context[:selection]
    refused = assigns.context[:refused] || %{}

    assigns =
      assign(assigns,
        at: at(assigns.row, selection),
        select: select(assigns.row, selection),
        refused: refused[AuditFinding.refusal_key(assigns.row.rule, joined(assigns.row.targets))],
        show: select_values(assigns.row, selection)
      )

    ~H"""
    <.dynamic_component
      module={@ui}
      function={:audit_row}
      id={row_id(@id, @row)}
      level={@row.level}
      message={@row.message}
      detail={@row.detail}
      suggestion={@row.suggestion}
      part={@row.part}
      count={@row.count}
      at={@at}
      select={@select}
      refused={@refused}
      aside={aside?(@row)}
    >
      <:fixes :if={fixes?(@row)}>
        <.dynamic_component
          :for={{fix, index} <- Enum.with_index(@row.fixes)}
          module={@ui}
          function={:audit_fix_button}
          id={fix_id(@id, @row, fix, index)}
          label={fix_label(fix, @row.count)}
          event="audit_fix"
          rule={(index == 0 && @row.rule) || nil}
          fix={fix[:fix]}
          hint={fix[:hint]}
          values={fix_values(@row, fix)}
        />
      </:fixes>
      <:fixes :if={@row.fixes == [] and @row.targets != []}>
        <.dynamic_component
          module={@ui}
          function={:audit_fix_button}
          id={"#{row_id(@id, @row)}-show"}
          kind={:show}
          label={gettext("Show me")}
          event="select"
          values={@show}
        />
      </:fixes>
    </.dynamic_component>
    """
  end

  defp filter_word(%{level: level}), do: Map.get(@words, to_string(level), "all")
  defp filter_word(_values), do: "all"

  defp shown(_groups, nil, _filter), do: []

  defp shown(groups, rows, filter) do
    held = Enum.group_by(rows, & &1.group)

    for group <- groups,
        group_rows = Map.get(held, group.key, []),
        group_rows != [] or (filter == "all" and group.listed?),
        do: Map.put(group, :rows, group_rows)
  end

  # A short Fix stands beside the words; a longer name would squeeze them, so it goes under.
  @short 9

  defp aside?(%{fixes: [%{label: label}], count: 1}), do: String.length(label) <= @short
  defp aside?(%{fixes: fixes}), do: fixes == []

  # A score is the passed checks over all: an editor whose checks only say what is wrong has none, and
  # its title says how much that is.
  defp title(%{ok: passed}, heading) when passed > 0, do: heading || gettext("Score")
  defp title(counts, _heading), do: title(counts)

  defp title(%{error: 0, warning: 0}), do: gettext("Nothing to fix.")

  defp title(%{error: 0, warning: warnings}),
    do:
      gettext(
        ".input {$count :number}\n.match $count\none {{1 warning}}\n* {{{$count} warnings}}",
        count: warnings
      )

  # As the ring counts: the line under it says how many of them stop a publish.
  defp title(%{error: errors, warning: warnings}),
    do:
      gettext(
        ".input {$count :number}\n.match $count\none {{1 thing to fix}}\n* {{{$count} things to fix}}",
        count: errors + warnings
      )

  defp summary_line(%{error: 0, warning: 0}, _publish, live) when is_binary(live),
    do: gettext("{$live}, nothing new to publish.", live: live)

  defp summary_line(%{error: 0, warning: 0}, nil, _live), do: gettext("Every check passes.")
  defp summary_line(%{error: 0, warning: 0}, _publish, _live), do: gettext("Ready to publish.")

  defp summary_line(%{error: 0, warning: warnings, ok: passed}, _publish, _live) when passed > 0,
    do:
      gettext(
        ".input {$count :number}\n.match $count\none {{{$count} warning, nothing stops a publish}}\n* {{{$count} warnings, nothing stops a publish}}",
        count: warnings
      )

  defp summary_line(%{error: 0}, _publish, _live), do: gettext("Nothing stops a publish.")

  defp summary_line(%{error: errors, warning: warnings}, _publish, _live) do
    [
      gettext(
        ".input {$count :number}\n.match $count\none {{{$count} blocker}}\n* {{{$count} blockers}}",
        count: errors
      ),
      warnings > 0 &&
        gettext(
          ".input {$count :number}\n.match $count\none {{{$count} warning}}\n* {{{$count} warnings}}",
          count: warnings
        )
    ]
    |> Enum.filter(& &1)
    |> Enum.join(" · ")
  end

  defp chips(counts, filter) do
    [
      {"all", "", gettext("All"), :neutral,
       counts.error + counts.warning + counts.note + counts.ok},
      {"errors", "error", gettext("Stops a publish"), :error, counts.error},
      {"warnings", "warning", gettext("Warnings"), :warning, counts.warning},
      {"notes", "note", gettext("Notes"), :note, counts.note},
      {"passed", "ok", gettext("Passed"), :ok, counts.ok}
    ]
    |> Enum.filter(fn {value, _level, _label, _tone, count} ->
      value == "all" or value == filter or count > 0
    end)
  end

  defp empty_filter("errors"), do: gettext("Nothing stops a publish.")
  defp empty_filter("warnings"), do: gettext("No warnings.")
  defp empty_filter("notes"), do: gettext("No notes.")
  defp empty_filter("passed"), do: gettext("No check has passed yet.")
  defp empty_filter(_all), do: gettext("Nothing to report.")

  defp row_id(id, row) do
    tail =
      case row.targets do
        [{_type, part} | _rest] -> "-#{part}"
        [] -> "-#{row.at}"
      end

    "#{id}-row-#{AuditFinding.slug(row.rule || "finding")}#{tail}#{occurrence(row)}"
  end

  defp fix_id(id, row, _fix, 0), do: base_fix_id(id, row)
  defp fix_id(id, row, fix, _index), do: base_fix_id(id, row) <> "-#{fix[:fix]}"

  defp base_fix_id(id, %{rule: rule, targets: [{_type, part} | _rest]} = row),
    do: "#{id}-fix-#{rule}-#{part}#{occurrence(row)}"

  defp base_fix_id(id, %{rule: rule} = row), do: "#{id}-fix-#{rule}#{occurrence(row)}"

  defp occurrence(%{occurrence: occurrence}) when is_integer(occurrence) and occurrence > 1,
    do: "-#{occurrence}"

  defp occurrence(_first), do: ""

  defp fixes?(%{rule: rule, fixes: [_ | _]}) when is_binary(rule), do: true
  defp fixes?(_row), do: false

  defp fix_label(fix, 1), do: fix.label
  defp fix_label(fix, count), do: gettext("{$fix} · all {$count}", fix: fix.label, count: count)

  defp fix_values(row, fix),
    do: %{rule: row.rule, fix: fix[:fix], targets: joined(row.targets), id: first_id(row.targets)}

  defp joined(targets), do: Enum.map_join(targets, ",", fn {type, id} -> "#{type}:#{id}" end)

  defp first_id([{_type, id} | _rest]), do: id
  defp first_id([]), do: nil

  defp at(%{targets: targets}, selection) do
    case Enum.find_index(targets, &(&1 == selection)) do
      nil -> nil
      index -> index + 1
    end
  end

  defp select(%{targets: []}, _selection), do: nil

  defp select(row, selection) do
    {type, id} = next(row.targets, selection)
    %{event: "select", type: type, id: id, field: row.field}
  end

  defp select_values(%{targets: []}, _selection), do: %{}

  defp select_values(row, selection) do
    {type, id} = next(row.targets, selection)

    case row.field do
      nil -> %{type: type, id: id}
      field -> %{type: type, id: id, field: field}
    end
  end

  defp next([first | _rest] = targets, selection) do
    case Enum.find_index(targets, &(&1 == selection)) do
      nil -> first
      index -> Enum.at(targets, rem(index + 1, length(targets)))
    end
  end
end
