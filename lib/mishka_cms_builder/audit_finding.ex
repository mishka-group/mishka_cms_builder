# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.AuditFinding do
  @moduledoc """
  One row of the Audit both editors draw in their right rail: a finding, or several equal ones
  folded into one row. The Audit is a MishkaGervaz table over this resource
  (`MishkaCmsBuilderWeb.Live.KindAudit`), drawn by `MishkaCmsBuilderWeb.Templates.Audit` and
  painted by `MishkaCmsBuilderWeb.UIAdapters.Audit`; an editor kind may name its own template and
  adapter in its `audit` section.

  ## A resource with no table behind it

  Findings are worked out in memory each time the document changes (the kind's `problems/2` and
  the `builder:audit:checks` plugins, or the page editor's checks), never stored. So this resource
  has no data layer: Ash runs it on `Ash.DataLayer.Simple`, and its `:read` takes the findings and
  the parts they name as arguments (both optional: a read handed nothing returns no row) and hands
  the folded rows to the data layer. Simple then
  applies the table's filter (the level chips) and its sort in memory, and the read costs no
  query. Simple cannot count, so the table shows no total and reads every row in one page, as a
  document's findings are a few dozen at most.

  The table finds those arguments in its `path_params`, which the Audit's live component fills
  with what the panel shows (`t:context/0`). When the findings change, the component hands the
  table new `path_params` and the table reads again by itself, as any MishkaGervaz table does when
  its path changes.

  ## Either editor's findings

  `normalize/1` reads a finding in either editor's shape:

  | Key | An editor kind (`MishkaCmsCore.Builder.Kind.Document` `t:problem/0`) | The page editor |
  |---|---|---|
  | how bad | `level`: `:error`, `:warning`, `:note`, `:ok` | `severity`: `:blocker`, `:warning`, `:note`, `:ok` |
  | the part | `node`, `container` or `edge` (an id) | `node_id` |
  | the heading | `group` (a string) | `group` (an atom) |
  | the rest | `rule`, `message`, `detail`, `suggestion`, `fixes` | `rule`, `message`, `detail`, `fixes` |

  A `:warning` with `holds: true` stops a publish and not a preview, such as a first try that is due or a
  service nobody connected yet (`stops?/1`): the Audit and the top bar count and draw it as an error, while
  Preview still starts.

  `rows/2` folds them: findings with the same group, level, rule, message and part name are one
  row with every part in `targets` and their number in `count`, worst first (errors, warnings,
  notes, then what passed), each level in the order its findings came. Two rows can still share a
  rule and a first part (their messages differ), so each row carries its `occurrence`: 1 for the
  first row of its rule on its first part, 2 for the next, and so on. The Audit's template adds it
  to a row's DOM ids from the second on, so every row's ids differ and the first keeps its own. `summary/2` counts them for
  the summary card, the chips and the group heads.
  """

  use Ash.Resource,
    otp_app: :mishka_cms_builder,
    domain: MishkaCmsBuilder,
    extensions: [MishkaGervaz.Resource],
    primary_read_warning?: false

  use MishkaGervaz.Messages, backend: MishkaCmsCore.Gettext

  @levels [:error, :warning, :note, :ok]
  @ranks %{error: 0, warning: 1, note: 2, ok: 3}

  @typedoc "A finding as the Audit reads it, whichever editor it came from."
  @type finding :: %{
          rule: String.t() | nil,
          level: :error | :warning | :note | :ok,
          group: String.t() | atom() | nil,
          message: String.t(),
          detail: String.t() | nil,
          suggestion: String.t() | nil,
          target: {:node | :container | :edge, String.t()} | nil,
          field: String.t() | nil,
          fixes: [map()]
        }

  @typedoc """
  What the Audit's table is handed in its `path_params`: the findings and their `parts` the read
  folds, the `groups` its headings stand in, the `summary` of them, the editor's words (`heading`,
  `note`), its events (`rerun_event`, `publish_event`), the words of a draft that is already live
  (`live`, such as "v2 is live", `nil` while there is something to publish), whether this person
  `may_publish?`, the part chosen now (`selection`) and the refusals said under rows (`refused`).
  """
  @type context :: %{
          findings: [map()],
          parts: map(),
          groups: [{term(), String.t()}],
          summary: map(),
          heading: String.t() | nil,
          note: String.t() | nil,
          rerun_event: String.t() | nil,
          publish_event: String.t() | nil,
          live: String.t() | nil,
          may_publish?: boolean(),
          selection: {atom(), String.t()} | nil,
          refused: %{String.t() => String.t()}
        }

  mishka_gervaz do
    table do
      identity do
        name :builder_audit
        route "/admin/dashboard/runtime/builder"
        stream_name :builder_audit
      end

      source do
        actions do
          read :read
          get :read
        end
      end

      pagination do
        type :load_more
        page_size 1000

        ui do
          show_total false
        end
      end

      columns do
        default_sort [{:rank, :asc}, {:at, :asc}]

        column :message do
          label fn -> dgettext("mishka_gervaz", "Finding") end
        end
      end

      filters do
        filter :level, :select do
          options fn ->
            [
              {dgettext("mishka_gervaz", "Stops a publish"), "error"},
              {dgettext("mishka_gervaz", "Warnings"), "warning"},
              {dgettext("mishka_gervaz", "Notes"), "note"},
              {dgettext("mishka_gervaz", "Passed"), "ok"}
            ]
          end

          ui do
            label fn -> dgettext("mishka_gervaz", "Show") end
          end
        end
      end

      # Off: no resource stores or announces a finding. The findings are worked out from the
      # document the editor holds in memory, unsaved edits included, and reach the table in its
      # `path_params`, so the table reads again whenever they change.
      realtime do
        enabled false
      end

      url_sync do
        enabled false
      end

      hooks do
        on_load fn query, state -> {:cont, __MODULE__.audited(query, state)} end
      end

      presentation do
        template MishkaCmsBuilderWeb.Templates.Audit
        ui_adapter MishkaCmsBuilderWeb.UIAdapters.Audit
        keep_loaded_records true
      end
    end
  end

  actions do
    read :read do
      primary? true

      argument :findings, {:array, :map}, default: []
      argument :parts, :map, default: %{}

      pagination offset?: true,
                 required?: false,
                 countable: false,
                 default_limit: 1000,
                 max_page_size: 1000

      prepare fn query, _context -> __MODULE__.folded(query) end
    end
  end

  attributes do
    attribute :id, :string do
      primary_key? true
      allow_nil? false
      public? true
    end

    attribute :rule, :string, public?: true
    attribute :level, :atom, constraints: [one_of: @levels], public?: true
    attribute :rank, :integer, public?: true
    attribute :at, :integer, public?: true
    attribute :group, :term, public?: true
    attribute :message, :string, public?: true
    attribute :detail, :string, public?: true
    attribute :suggestion, :string, public?: true
    attribute :field, :string, public?: true
    attribute :targets, {:array, :term}, default: [], public?: true
    attribute :count, :integer, default: 1, public?: true
    attribute :occurrence, :integer, default: 1, public?: true
    attribute :fixes, {:array, :map}, default: [], public?: true
    attribute :part, :map, public?: true
  end

  @doc """
  The table's `on_load` hook: the findings and parts in its `path_params` become the arguments
  of its read.
  """
  @spec audited(Ash.Query.t(), map()) :: Ash.Query.t()
  def audited(query, %{path_params: %{findings: findings} = context}) when is_list(findings) do
    query
    |> Ash.Query.set_argument(:findings, findings)
    |> Ash.Query.set_argument(:parts, Map.get(context, :parts) || %{})
  end

  def audited(query, _state), do: query

  @doc "The read's preparation: the folded rows of its `findings` and `parts`, handed to the data layer."
  @spec folded(Ash.Query.t()) :: Ash.Query.t()
  def folded(%Ash.Query{arguments: arguments} = query) do
    rows = rows(arguments[:findings] || [], arguments[:parts] || %{})
    Ash.DataLayer.Simple.set_data(query, rows)
  end

  @doc """
  A finding of either editor as one `t:finding/0`. A `field` reaches the page only when it is a
  plain name.
  """
  @spec normalize(map()) :: finding()
  def normalize(finding) do
    %{
      rule: finding[:rule] && to_string(finding[:rule]),
      level: level(finding),
      group: finding[:group],
      message: finding[:message],
      detail: finding[:detail],
      suggestion: finding[:suggestion],
      target: target(finding),
      field: field(finding),
      fixes: finding[:fixes] || []
    }
  end

  @doc "Whether a finding of an editor kind stops a publish: an error, or a warning that says `holds: true`."
  @spec stops?(map()) :: boolean()
  def stops?(%{level: :error}), do: true
  def stops?(%{level: :warning, holds: true}), do: true
  def stops?(_finding), do: false

  defp level(%{level: :warning, holds: true}), do: :error
  defp level(%{level: level}) when level in @levels, do: level
  defp level(%{severity: :blocker}), do: :error
  defp level(%{severity: severity}) when severity in [:warning, :note, :ok], do: severity
  defp level(_finding), do: :error

  defp target(%{node: id}) when is_binary(id), do: {:node, id}
  defp target(%{container: id}) when is_binary(id), do: {:container, id}
  defp target(%{edge: id}) when is_binary(id), do: {:edge, id}
  defp target(%{node_id: id}) when is_binary(id), do: {:node, id}
  defp target(_finding), do: nil

  defp field(%{field: field}) when is_binary(field) do
    case Regex.match?(~r/\A[a-zA-Z0-9_]+\z/, field) do
      true -> field
      false -> nil
    end
  end

  defp field(_finding), do: nil

  @doc """
  The rows of `findings` (either editor's), folded and worst first; see the moduledoc. `parts`
  names the parts (`%{{type, id} => %{label, icon, svg}}`): two findings on parts of the same
  name fold, and each row carries its first part's name and icon in `part` and its `occurrence`
  among the rows of its rule on that part.
  """
  @spec rows([map()], map()) :: [Ash.Resource.Record.t()]
  def rows(findings, parts) do
    sorted =
      findings
      |> Enum.with_index()
      |> Enum.map(fn {finding, at} -> {normalize(finding), at} end)
      |> Enum.group_by(fn {row, _at} -> fold_key(row, parts) end)
      |> Enum.map(fn {_key, same} -> row(same, parts) end)
      |> Enum.sort_by(&{&1.rank, &1.at})

    {numbered, _seen} = Enum.map_reduce(sorted, %{}, &occurrence/2)
    numbered
  end

  defp fold_key(%{target: nil} = row, _parts),
    do: {row.group, row.level, row.rule, row.message, nil}

  defp fold_key(%{target: target} = row, parts),
    do: {row.group, row.level, row.rule, row.message, part_name(parts[target], target)}

  defp part_name(%{label: label}, _target), do: label
  defp part_name(_unnamed, target), do: target

  defp row([{first, at} | _rest] = same, parts) do
    targets = for {%{target: target}, _at} <- same, target != nil, do: target

    struct(__MODULE__, %{
      id: Integer.to_string(at),
      rule: first.rule,
      level: first.level,
      rank: @ranks[first.level],
      at: at,
      group: first.group,
      message: first.message,
      detail: first.detail,
      suggestion: first.suggestion,
      field: first.field,
      targets: targets,
      count: length(same),
      fixes: first.fixes,
      part: first_part(targets, parts)
    })
  end

  defp first_part([target | _rest], parts), do: parts[target]
  defp first_part([], _parts), do: nil

  defp occurrence(row, seen) do
    key = {row.rule, List.first(row.targets)}
    occurrence = Map.get(seen, key, 0) + 1
    {%{row | occurrence: occurrence}, Map.put(seen, key, occurrence)}
  end

  @doc """
  What the Audit counts over every row, whatever chip is on: `counts` of each level (a folded row
  counts each finding it stands for), `open` (errors and warnings), `worst` (the worst level
  there is), `passed` (the checks the score is made of: those that passed and, beside one of them,
  each check with only a note, which is counted against nothing) and `groups`, the headings in their order with what each holds. The headings are
  `groups` (`[{key, title}]`, each drawn even when it holds nothing, `listed?: true`), then a
  row's other group, then "Other" for rows with none.
  """
  @spec summary([Ash.Resource.Record.t()], [{term(), String.t()}]) :: map()
  def summary(rows, groups) do
    counts =
      Enum.reduce(
        rows,
        Map.new(@levels, &{&1, 0}),
        &Map.update!(&2, &1.level, fn n -> n + &1.count end)
      )

    %{
      counts: counts,
      open: counts.error + counts.warning,
      worst: Enum.find(@levels, :ok, &(counts[&1] > 0)),
      passed: passed(counts.ok, rows),
      groups: headings(rows, groups)
    }
  end

  defp passed(0, _rows), do: 0

  defp passed(ok, rows),
    do:
      rows
      |> Enum.filter(&(&1.level == :note))
      |> Enum.uniq_by(& &1.rule)
      |> length()
      |> Kernel.+(ok)

  defp headings(rows, groups) do
    listed = Enum.map(groups, &elem(&1, 0))

    others =
      rows
      |> Enum.map(& &1.group)
      |> Enum.uniq()
      |> Enum.reject(&(is_nil(&1) or &1 in listed))

    other = (Enum.any?(rows, &is_nil(&1.group)) && [{nil, gettext("Other")}]) || []
    named = Enum.map(others, &{&1, group_title(&1)})

    for {key, title} <- groups ++ named ++ other do
      held = Enum.filter(rows, &(&1.group == key))

      %{
        key: key,
        slug: slug(key),
        title: title,
        listed?: key in listed,
        issues: held |> Enum.filter(&(&1.level in [:error, :warning])) |> sum(),
        notes: held |> Enum.filter(&(&1.level == :note)) |> sum()
      }
    end
  end

  defp sum(rows), do: rows |> Enum.map(& &1.count) |> Enum.sum()

  defp group_title(key) when is_atom(key),
    do: key |> Atom.to_string() |> String.replace("_", " ") |> String.capitalize()

  defp group_title(key), do: to_string(key)

  @doc """
  The key a refusal is kept under in the context's `refused`: the row's rule and its targets as the
  fix button hands them (`"node:a,node:b"`), so the sentence is said under the row it was pressed on.
  """
  @spec refusal_key(String.t() | nil, String.t()) :: String.t()
  def refusal_key(rule, targets), do: "#{rule}|#{targets}"

  @doc "A heading's or a rule's key as it reads in an id: lower case, words joined by `-`."
  @spec slug(term()) :: String.t()
  def slug(nil), do: "other"

  def slug(key),
    do:
      key
      |> to_string()
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9]+/u, "-")
      |> String.trim("-")
end
