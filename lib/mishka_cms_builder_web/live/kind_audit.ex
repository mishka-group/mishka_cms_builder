# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindAudit do
  @moduledoc """
  The Audit panel both editors draw in their right rail: an editor kind's
  (`MishkaCmsBuilderWeb.Live.KindChrome`) and the page editor's
  (`MishkaCmsBuilderWeb.Live.PageAudit`).

  It takes findings in either editor's shape and reads them through `normalize/1`, so one panel
  draws both:

  | Key | An editor kind (`MishkaCmsCore.Builder.Kind.Document` `t:problem/0`) | The page editor |
  |---|---|---|
  | how bad | `level`: `:error`, `:warning`, `:note`, `:ok` | `severity`: `:blocker`, `:warning`, `:note`, `:ok` |
  | the part | `node`, `container` or `edge` (an id) | `node_id` |
  | the heading | `group` (a string) | `group` (an atom) |
  | the rest | `rule`, `message`, `detail`, `suggestion`, `fixes` | `rule`, `message`, `detail`, `fixes` |

  A fix is `%{fix: key, label: words}`, with `run: {module, function}` for a plugin's own finding
  and, where the editor cannot run it now, `disabled: true` and a `title` saying why. A press on
  one pushes `fix_event` with `rule`, `fix` and `targets` (`"node:a,node:b"` for a folded row);
  the host runs the finding's `run`, else a `builder:audit:fixes` plugin's (`fixes/2`), else the
  kind's `fix/5`.

  `findings/2` collects an editor kind's findings: its `problems/2`, then what
  `builder:audit:checks` plugins add. `insights/2` collects the cards `builder:audit:insights`
  plugins draw over the findings, and `fixes/2` the fixes `builder:audit:fixes` plugins add to any
  rule.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsCore.Builder.Descriptor
  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Builder.Kind.Info

  @typedoc "A finding as the panel reads it, whichever editor it came from."
  @type row :: %{
          rule: String.t() | nil,
          level: :error | :warning | :note | :ok,
          group: String.t() | atom() | nil,
          message: String.t(),
          detail: String.t() | nil,
          suggestion: String.t() | nil,
          target: {:node | :container | :edge, String.t()} | nil,
          fixes: [map()],
          finding: map()
        }

  @doc """
  What is wrong with an editor kind's document: its `problems/2`, then what `builder:audit:checks`
  plugins add for the kind. Each is a `MishkaCmsCore.Builder.Kind.Document` `t:problem/0`.
  """
  @spec findings(module(), [map()]) :: [map()]
  def findings(kind, problems) do
    key = Info.editor_key!(kind)

    seed =
      problems
      |> Enum.with_index()
      |> Enum.map(fn {problem, index} ->
        Map.merge(problem, %{key: "problem-#{index}", priority: index, editors: [key]})
      end)

    :audit_checks
    |> Events.collect(seed)
    |> Descriptor.for_editor(key)
  end

  @doc """
  The cards `builder:audit:insights` plugins draw over the findings in the editor `editor` (a
  kind's key, or a page section), that `actor` may see. Empty when nobody adds one, and then the
  panel draws no card at all.
  """
  @spec insights(String.t(), map() | nil) :: [Descriptor.t()]
  def insights(editor, actor), do: collected(:audit_insights, editor, actor)

  @doc """
  The fixes `builder:audit:fixes` plugins add in the editor `editor` that `actor` may see, for the
  finding kind `rule`: those whose `config.rules` names it, or names no rule.
  """
  @spec fixes(String.t(), map() | nil, String.t() | nil) :: [Descriptor.t()]
  def fixes(editor, actor, rule) do
    plugins = collected(:audit_fixes, editor, actor)
    Enum.filter(plugins, &fixes?(&1, rule))
  end

  defp fixes?(%{config: %{rules: rules}}, rule) when is_list(rules), do: rule in rules
  defp fixes?(_fix, _rule), do: true

  defp collected(registry, editor, actor) do
    registry
    |> Events.collect([])
    |> Descriptor.for_editor(editor)
    |> Descriptor.permitted(actor)
  end

  @doc """
  A finding of either editor as one `t:row/0`. The finding itself is kept under `finding`, for
  what a fix is handed.
  """
  @spec normalize(map()) :: row()
  def normalize(finding) do
    %{
      rule: finding[:rule] && to_string(finding[:rule]),
      level: level(finding),
      group: finding[:group],
      message: finding[:message],
      detail: finding[:detail],
      suggestion: finding[:suggestion],
      target: target(finding),
      fixes: finding[:fixes] || [],
      finding: finding
    }
  end

  defp level(%{level: level}) when level in [:error, :warning, :note, :ok], do: level
  defp level(%{severity: :blocker}), do: :error
  defp level(%{severity: severity}) when severity in [:warning, :note, :ok], do: severity
  defp level(_finding), do: :error

  defp target(%{node: id}) when is_binary(id), do: {:node, id}
  defp target(%{container: id}) when is_binary(id), do: {:container, id}
  defp target(%{edge: id}) when is_binary(id), do: {:edge, id}
  defp target(%{node_id: id}) when is_binary(id), do: {:node, id}
  defp target(_finding), do: nil

  attr(:session, :map, required: true, doc: "the `MishkaCmsBuilder.DocumentSession` state")
  attr(:kind, :atom, required: true)
  attr(:findings, :list, required: true, doc: "the document's findings (`findings/2`)")
  attr(:current_user, :map, default: nil)
  attr(:overlay, :map, default: %{})

  @doc """
  An editor kind's Audit tab in its right rail, handed what every rail tab is
  (`MishkaCmsBuilderWeb.Live.KindChrome`): it reads the rest (the parts' names, the plugins'
  insights and fixes, who may publish) itself and draws `panel/1`.
  """
  def tab(assigns) do
    ~H"""
    <.panel findings={@findings} />
    """
  end

  attr(:id, :string, default: "pb-kind-checks")
  attr(:findings, :list, required: true, doc: "either editor's findings; see `normalize/1`")

  attr(:groups, :list,
    default: [],
    doc:
      "`[{key, title}]`: the headings in their order; a finding's other group follows them, one with none sits under \"Other\""
  )

  attr(:parts, :map,
    default: %{},
    doc: "the name and icon of each part a finding names: `%{{:node, id} => %{label, icon}}`"
  )

  attr(:heading, :string, default: nil, doc: "the summary card's title, the panel's own without")

  attr(:note, :string,
    default: nil,
    doc: "a sentence after the summary line, such as \"A project publisher publishes it.\""
  )

  attr(:filter, :string,
    default: "all",
    values: ["all", "errors", "warnings", "passed"],
    doc: "the filter chip that is on"
  )

  attr(:filter_event, :string, default: "audit_filter", doc: "pushed with `filter`")
  attr(:select_event, :string, default: "select", doc: "a row's press: pushed with `type`, `id`")

  attr(:fix_event, :string,
    default: "audit_fix",
    doc: "a fix's press: pushed with `rule`, `fix` and `targets`"
  )

  attr(:rerun_event, :string, default: "audit_rerun", doc: "Re-run; no button when `nil`")

  attr(:publish_event, :string,
    default: nil,
    doc: "the all-clear state's Publish button; none when `nil`"
  )

  attr(:may_publish?, :boolean, default: true)
  attr(:insights, :list, default: [], doc: "`insights/2`: the cards over the findings")
  attr(:insight_assigns, :map, default: %{}, doc: "what each insight card is handed")

  @doc """
  The panel: the summary, the insight cards, the filter chips, the findings in their groups with
  their fixes, and the all-clear state.
  """
  def panel(assigns) do
    assigns = assign(assigns, :rows, Enum.map(assigns.findings, &normalize/1))

    ~H"""
    <div id={@id} class="space-y-2 p-3.5">
      <p :if={@rows == []} class="text-[12px] font-medium text-[#6d6a63]">
        {gettext("Nothing to fix.")}
      </p>
      <button
        :for={row <- @rows}
        type="button"
        data-testid="kind-finding"
        phx-click={row.target && @select_event}
        phx-value-type={row.target && elem(row.target, 0)}
        phx-value-id={row.target && elem(row.target, 1)}
        class={[
          "flex w-full items-start gap-2 rounded-[10px] border px-3 py-2 text-left text-[12px] font-semibold",
          (row.level == :error && "border-[#f1c4b4] bg-[#fdf3ef] text-[#9a3412]") ||
            "border-[#efe1bd] bg-[#fdf8ea] text-[#7a5200]"
        ]}
      >
        {row.message}
      </button>
    </div>
    """
  end
end
