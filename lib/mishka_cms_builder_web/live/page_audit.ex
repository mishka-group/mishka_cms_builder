# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.PageAudit do
  @moduledoc """
  The page editor's Audit tab in its right rail (`MishkaCmsBuilderWeb.Live.Panels`): the score
  ring, the findings in the prototype's groups, and each finding's Fix. `MishkaCmsBuilderWeb.Live.Panels`
  checks the page (its `audit_findings/3`) and hands the findings here; this module only draws
  them. The shared `MishkaCmsBuilderWeb.Live.KindAudit` reads these findings too
  (`KindAudit.normalize/1`).
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  import MishkaCmsCore.CoreComponents, only: [roadmap_notice: 1]

  alias MishkaCmsBuilder.AiBackend
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsCore.Runtime.Authoring.PageForms.FormChecks
  alias MishkaCmsCore.Runtime.Authoring.Section

  attr(:findings, :list,
    required: true,
    doc:
      "the page's findings: `%{node_id, group, severity, rule, message, detail}`, `fixes` when a finding offers more than one"
  )

  attr(:editor, :map, required: true, doc: "the editor's state; its `section` names the score")
  attr(:current_user, :any, default: nil, doc: "who reads it, for what plugins add")

  @doc "The Audit tab's body."
  def panel(assigns) do
    assigns =
      assigns
      |> assign(:groups, audit_groups(assigns.findings))
      |> then(&assign(&1, :audit_sample?, sample?(&1.findings)))
      |> assign(:ai_connected?, AiBackend.connected?())

    ~H"""
    <div class="flex min-h-0 flex-1 flex-col gap-3.5 overflow-y-auto p-3.5 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
      <.roadmap_notice
        :if={@audit_sample? or not @ai_connected?}
        id="pb-audit-roadmap"
        title={audit_roadmap_title(@ai_connected?)}
        class="flex-none"
      >
        {audit_roadmap_text(@ai_connected?, @audit_sample?)}
      </.roadmap_notice>

      <%!-- The score is a ring, not a number in a box: the sweep is the reading, and the line under
            it says what kind of problem it is. --%>
      <div class="flex items-center gap-3 rounded-[13px] border border-[#f0efea] bg-[#faf9f6] p-[13px]">
        <span
          class="grid size-11 flex-none place-items-center rounded-full"
          style={"background:conic-gradient(#{score_colour(@findings)} 0 #{audit_score(@findings)}%, #ecebe6 #{audit_score(@findings)}% 100%)"}
        >
          <span
            id="pb-audit-score"
            class="grid size-[34px] place-items-center rounded-full bg-white font-['Space_Grotesk'] text-[12.5px] font-bold text-[#1b1a18]"
          >
            {audit_score(@findings)}
          </span>
        </span>
        <div class="min-w-0">
          <div class="text-[12.5px] font-bold text-[#1b1a18]">
            {gettext("%{section} score",
              section: translate(Section.label(Section.normalize(@editor.section)))
            )}
          </div>
          <div id="pb-audit-summary" class="mt-0.5 text-[10.5px] font-medium text-[#6d6a63]">
            {audit_summary(@findings)}
          </div>
        </div>
        <span class="flex-1"></span>
        <button
          type="button"
          id="pb-audit-rerun"
          phx-click="audit_rerun"
          class="h-7 flex-none rounded-[8px] border border-[#ecebe6] bg-white px-[11px] text-[10.5px] font-semibold text-[#5c5a54] hover:bg-[#f2f1fc] hover:text-[#4f4bcc]"
        >
          {gettext("Re-run")}
        </button>
      </div>

      <div :for={{key, title, badge, items} <- @groups} id={"pb-audit-group-#{key}"}>
        <div class="mb-2 flex items-center gap-2">
          <span class="text-[10.5px] font-bold uppercase tracking-[0.1em] text-[#6d6a63]">
            {title}
          </span>
          <span
            id={"pb-audit-badge-#{key}"}
            class={[
              "rounded-[20px] px-2 py-0.5 font-['Space_Grotesk'] text-[9.5px] font-bold",
              (issue_count(items) == 0 && "bg-[#e6f6ee] text-[#177a53]") ||
                "bg-[#fdf9ec] text-[#8a5514]"
            ]}
          >
            {badge}
          </span>
        </div>

        <div class="flex flex-col gap-[7px]">
          <div
            :for={finding <- items}
            class={[
              "flex items-start gap-[9px] rounded-[11px] border px-[11px] py-[10px]",
              severity_card(finding.severity)
            ]}
          >
            <span class={[
              "grid size-[18px] flex-none place-items-center rounded-full text-white",
              severity_dot(finding.severity)
            ]}>
              <Panels.icon name={severity_icon(finding.severity)} size={11} />
            </span>
            <div class="min-w-0 flex-1">
              <div class="flex min-w-0 flex-wrap items-center gap-1.5">
                <button
                  :if={finding.node_id}
                  type="button"
                  phx-click="select"
                  phx-value-id={finding.node_id}
                  class="block text-left text-[11.5px] font-semibold text-[#1b1a18] hover:text-[#4f4bcc]"
                >
                  {finding.message}
                </button>
                <span
                  :if={!finding.node_id}
                  class="block text-[11.5px] font-semibold text-[#1b1a18]"
                >
                  {finding.message}
                </span>
                <span
                  :if={sample?(finding)}
                  id={sample_badge_id(finding)}
                  data-role="pb-sample-badge"
                  class="flex-none rounded-[5px] bg-[#f4f3ef] px-1.5 py-0.5 font-['Space_Grotesk'] text-[9px] font-bold text-[#6d6a63]"
                >
                  {gettext("Sample")}
                </span>
              </div>
              <div class="mt-0.5 text-[10.5px] font-medium leading-[1.45] text-[#6d6a63]">
                {finding.detail}
              </div>
            </div>
            <button
              :if={finding.severity != :ok and !finding[:fixes]}
              type="button"
              id={Panels.fix_id(finding)}
              data-rule={finding.rule}
              phx-click={!fix_off?(finding, @ai_connected?) && "audit_fix"}
              phx-value-rule={finding.rule}
              phx-value-id={finding.node_id}
              disabled={fix_off?(finding, @ai_connected?)}
              title={fix_title(finding, @ai_connected?)}
              class="h-[22px] flex-none rounded-[6px] border border-[#ecebe6] bg-white px-2 text-[9.5px] font-bold text-[#4f4bcc] hover:bg-[#f2f1fc] disabled:cursor-not-allowed disabled:opacity-45 disabled:hover:bg-white"
            >
              {gettext("Fix")}
            </button>
            <%!-- A finding with more than one way out offers each by name; the first keeps the
                  finding's own Fix id. --%>
            <div :if={finding[:fixes]} class="flex flex-none flex-col items-end gap-1">
              <button
                :for={{fix, at} <- Enum.with_index(finding[:fixes] || [])}
                type="button"
                id={(at == 0 && Panels.fix_id(finding)) || "#{Panels.fix_id(finding)}-#{fix.fix}"}
                data-rule={(at == 0 && finding.rule) || nil}
                data-fix={fix.fix}
                phx-click={!fix_off?(finding, @ai_connected?) && "audit_fix"}
                phx-value-rule={finding.rule}
                phx-value-id={finding.node_id}
                phx-value-fix={fix.fix}
                disabled={fix_off?(finding, @ai_connected?)}
                title={fix_title(finding, @ai_connected?)}
                class="h-[22px] rounded-[6px] border border-[#ecebe6] bg-white px-2 text-[9.5px] font-bold text-[#4f4bcc] hover:bg-[#f2f1fc] disabled:cursor-not-allowed disabled:opacity-45 disabled:hover:bg-white"
              >
                {fix.label}
              </button>
            </div>
          </div>

          <p :if={items == []} class="text-[10.5px] font-medium text-[#6d6a63]">
            {gettext("Nothing to report.")}
          </p>
        </div>
      </div>
    </div>
    """
  end

  defp audit_roadmap_title(true), do: gettext("Some checks are not available yet")

  defp audit_roadmap_title(false),
    do: gettext("Some checks and automatic fixes are not available yet")

  defp audit_roadmap_text(connected?, sample?) do
    [
      {not connected?,
       gettext("Fix hands a finding to the AI Assistant, which is on our roadmap.")},
      {sample?,
       gettext("Findings marked Sample show how they will look; they are on our roadmap.")}
    ]
    |> Enum.filter(&elem(&1, 0))
    |> Enum.map_join(" ", &elem(&1, 1))
  end

  # A Forms finding is mended by `FormChecks`; Fix on any other is handed to the assistant.
  defp assistant_fix?(%{rule: rule}), do: not FormChecks.rule?(rule)

  defp fix_off?(finding, connected?),
    do: sample?(finding) or (assistant_fix?(finding) and not connected?)

  defp fix_title(finding, connected?) do
    case fix_off?(finding, connected?) and not sample?(finding) do
      true -> gettext("Needs the AI Assistant, which is on our roadmap")
      false -> nil
    end
  end

  defp sample_badge_id(%{rule: rule, node_id: nil}), do: "pb-audit-sample-#{rule}"
  defp sample_badge_id(%{rule: rule, node_id: node_id}), do: "pb-audit-sample-#{rule}-#{node_id}"

  # The prototype's three headings. Every group is shown, including a clean one — "nothing here" is a
  # result, and a group that vanishes when it passes reads as a check that never ran.
  defp audit_groups(findings) do
    for {key, title} <- [
          {:structure, gettext("Structure")},
          {:accessibility, gettext("Accessibility")},
          {:forms, gettext("Forms")},
          {:content, gettext("Content")},
          {:seo, gettext("SEO & Meta")},
          {:performance, gettext("Performance")}
        ],
        items = Enum.filter(findings, &(&1.group == key)),
        shown?(key, items) do
      {key, title, group_badge(items), items}
    end
  end

  # Forms is the one heading that is not always about this page: a document with no form and no
  # field raises nothing here and earns no ticks either, and an empty "Forms" group reads as a
  # warning about something that is not on the page.
  defp shown?(:forms, items), do: items != []

  # Content is what an extension says about a block it ships — a product that was archived, a list
  # pointed at something gone. A page with nothing to say has no heading for it, as Forms has none.
  defp shown?(:content, items), do: items != []

  # Structure asks a question only a layout has an answer to, so on a page there is nothing to show
  # and an empty heading would read as a check that failed to run.
  defp shown?(:structure, items), do: items != []

  # And SEO asks nothing at all of a record with no SEO fields — an error page, a component — so the
  # heading goes with the lines rather than standing over an empty box. Anything that DOES have them
  # keeps the group whether it is clean or not.
  defp shown?(:seo, items), do: items != []
  defp shown?(_group, _items), do: true

  # A passing row is not an issue, so it must not be counted as one — a group of four green ticks is
  # "healthy", not "4 issues". A note is not an issue either, and is counted on its own.
  defp group_badge(items),
    do: items |> issue_count() |> badge(Enum.count(items, &(&1.severity == :note)))

  defp issue_count(items), do: Enum.count(items, &(&1.severity in [:blocker, :warning]))

  defp badge(0, 0), do: gettext("healthy")
  defp badge(0, notes), do: ngettext("%{count} note", "%{count} notes", notes)
  defp badge(count, _notes), do: ngettext("%{count} issue", "%{count} issues", count)

  defp audit_summary(findings) do
    blockers = Enum.count(findings, &(&1.severity == :blocker))
    warnings = Enum.count(findings, &(&1.severity == :warning))

    case blockers + warnings do
      0 ->
        gettext("No blockers, no warnings")

      _any ->
        gettext("%{blockers} · %{warnings}",
          blockers: ngettext("%{count} blocker", "%{count} blockers", blockers),
          warnings: ngettext("%{count} warning", "%{count} warnings", warnings)
        )
    end
  end

  defp score_colour(findings) do
    case audit_score(findings) do
      score when score >= 90 -> "#1f9d6b"
      score when score >= 70 -> "#cf8a24"
      _low -> "#c3373c"
    end
  end

  defp severity_dot(:blocker), do: "bg-[#c3373c]"
  defp severity_dot(:warning), do: "bg-[#cf8a24]"
  defp severity_dot(:note), do: "bg-[#6d69e6]"
  defp severity_dot(_ok), do: "bg-[#1f9d6b]"

  defp severity_icon(:blocker), do: :close
  defp severity_icon(:warning), do: :minus
  defp severity_icon(:note), do: :code
  defp severity_icon(_ok), do: :check

  # A blocker costs more than a warning, and the score stays a number so the ring can sweep to it.
  defp audit_score([]), do: 100

  defp audit_score(findings) do
    penalty =
      Enum.reduce(findings, 0, fn
        %{severity: :blocker}, total -> total + 12
        %{severity: :warning}, total -> total + 6
        _ok, total -> total
      end)

    max(0, 100 - penalty)
  end

  defp severity_card(:blocker), do: "border-[#f5dcd8] bg-[#fdf3f1]"
  defp severity_card(:warning), do: "border-[#f0e6c8] bg-[#fdf9ec]"
  defp severity_card(:note), do: "border-[#dcdbf5] bg-[#f6f5ff]"
  defp severity_card(_ok), do: "border-[#d7eddf] bg-[#f2faf5]"

  # `Demo` marks every sample entry `demo?: true`; a finding with a key of its own, or none, is a
  # real one.
  defp sample?(%{} = entry), do: Map.get(entry, :demo?) == true
  defp sample?(entries) when is_list(entries), do: Enum.any?(entries, &sample?/1)

  defp translate(text) when is_binary(text), do: Gettext.gettext(MishkaCmsCore.Gettext, text)
  defp translate(other), do: other
end
