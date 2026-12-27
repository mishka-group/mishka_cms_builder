# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.PageAudit do
  @moduledoc """
  The page editor's Audit tab in its right rail (`MishkaCmsBuilderWeb.Live.Panels`), drawn by the
  Audit both editors share (`MishkaCmsBuilderWeb.Live.KindAudit`): a MishkaGervaz table over
  `MishkaCmsBuilder.AuditFinding` in the builder's own template and UI adapter. `Panels` checks the page
  (its `audit_findings/3`) and hands the findings here; this module puts them in the page's groups
  and says which fixes each offers:

    * a finding that names its `fixes` offers each by name;
    * a Forms finding (`MishkaCmsCore.Runtime.Authoring.PageForms.FormChecks`) offers one Fix, which
      the editor makes itself;
    * a finding on what the document's settings hold, such as its description, offers a Fix that opens
      them where it is set (`settings_fix?/1`);
    * a finding no edit of this document answers, such as the size of the site's stylesheet, offers none;
    * any other finding offers a Fix the site's assistant makes, when it takes one
      (`MishkaCmsBuilder.Assistant.takes?/1`), and "Show me" when it does not.

  A sample finding (`demo?: true`, `MishkaCmsBuilder.Demo`) is not drawn: the Audit lists only what
  is true of the page.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilderWeb.Live.KindAudit
  alias MishkaCmsCore.Runtime.Authoring.PageForms.FormChecks
  alias MishkaCmsCore.Runtime.Authoring.Section

  attr(:findings, :list,
    required: true,
    doc:
      "the page's findings: `%{node_id, group, severity, rule, message, detail}`, `fixes` when a finding offers more than one"
  )

  attr(:editor, :map, required: true, doc: "the editor's state; its `section` names the heading")

  attr(:ask?, :boolean,
    default: false,
    doc: "whether the site's assistant takes a finding (`MishkaCmsBuilder.Assistant.takes?/1`)"
  )

  attr(:current_user, :any, default: nil, doc: "who reads it, for what plugins add")

  @doc "The Audit tab's body."
  def panel(assigns) do
    section = Section.normalize(assigns.editor.section)
    connected? = assigns.ask?
    findings = for finding <- assigns.findings, !finding[:demo?], do: fixes(finding, connected?)

    assigns =
      assign(assigns,
        shown: findings,
        groups: groups(findings),
        heading: gettext("{$section} score", section: translate(Section.label(section))),
        insights: KindAudit.insights(section, assigns.current_user),
        insight_assigns: %{
          session: assigns.editor,
          kind: nil,
          document: assigns.editor.tree,
          findings: findings,
          ctx: nil,
          current_user: assigns.current_user
        }
      )

    ~H"""
    <.live_component
      module={KindAudit.Live}
      id="pb-audit-live"
      panel_id="pb-audit"
      findings={@shown}
      groups={@groups}
      heading={@heading}
      rerun_event="audit_rerun"
      insights={@insights}
      insight_assigns={@insight_assigns}
      current_user={@current_user}
    />
    """
  end

  defp fixes(%{severity: :ok} = finding, _connected?), do: Map.put(finding, :fixes, [])
  defp fixes(%{fixes: fixes} = finding, _connected?) when is_list(fixes), do: finding
  defp fixes(finding, connected?), do: Map.put(finding, :fixes, offered(finding, connected?))

  @settings "settings"
  @tabs %{
    "meta-description" => "seo",
    "og-image" => "seo",
    "title" => "general",
    "title-length" => "general"
  }

  # No edit of the open document makes these smaller.
  @beyond ["bundle"]

  defp offered(%{rule: rule}, connected?) do
    cond do
      FormChecks.rule?(rule) -> [%{fix: nil, label: gettext("Fix")}]
      is_map_key(@tabs, rule) -> [settings_fix()]
      connected? and rule not in @beyond -> [KindAudit.assistant_fix()]
      true -> []
    end
  end

  defp settings_fix,
    do: %{
      fix: @settings,
      label: gettext("Fix"),
      hint: gettext("Opens the settings where this is set")
    }

  @doc "Whether a pressed fix opens the document's settings."
  @spec settings_fix?(map()) :: boolean()
  def settings_fix?(params), do: params["fix"] == @settings

  @doc "The tab of the settings that holds what `rule` is about."
  @spec settings_tab(String.t()) :: String.t()
  def settings_tab(rule), do: Map.get(@tabs, rule, "general")

  # The page's headings, in their order. Accessibility and Performance are asked of every page, so
  # they stand even when clean ("nothing here" is a result); the others only when they hold a line,
  # since a page with no form, no extension block, no layout or no SEO fields has nothing to ask.
  defp groups(findings) do
    held = MapSet.new(findings, & &1.group)

    for {key, title} <- [
          {:structure, gettext("Structure")},
          {:accessibility, gettext("Accessibility")},
          {:forms, gettext("Forms")},
          {:content, gettext("Content")},
          {:seo, gettext("SEO & Meta")},
          {:performance, gettext("Performance")}
        ],
        key in [:accessibility, :performance] or MapSet.member?(held, key),
        do: {key, title}
  end

  defp translate(text), do: Gettext.gettext(MishkaCmsCore.Gettext, text)
end
