# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindAudit do
  @moduledoc """
  The Audit panel both editors draw in their right rail: an editor kind's
  (`MishkaCmsBuilderWeb.Live.KindChrome`, through `tab/1`) and the page editor's
  (`MishkaCmsBuilderWeb.Live.PageAudit`).

  Top to bottom: a summary card (a ring of the passed checks over all checks, the number left to
  fix, a line saying how many stop a publish and how many are warnings, Re-run), the cards
  `builder:audit:insights` plugins draw (nothing at all when there is none), the filter chips (All,
  Stops a publish, Warnings, Passed), then the findings in their groups. Each row shows the part it
  is about (icon and name), the message, the reason, the suggestion and its fix buttons, or "Show
  me" when it has none. Findings with the same rule, message and part name fold into one row with
  "×2": a press on it chooses the next of them, and its fix says "Fix all 2" and is handed every
  part at once. With nothing left to fix the card says so and offers Publish.

  It takes findings in either editor's shape and reads them through `normalize/1`, so one panel
  draws both:

  | Key | An editor kind (`MishkaCmsCore.Builder.Kind.Document` `t:problem/0`) | The page editor |
  |---|---|---|
  | how bad | `level`: `:error`, `:warning`, `:note`, `:ok` | `severity`: `:blocker`, `:warning`, `:note`, `:ok` |
  | the part | `node`, `container` or `edge` (an id) | `node_id` |
  | the heading | `group` (a string) | `group` (an atom) |
  | the rest | `rule`, `message`, `detail`, `suggestion`, `fixes` | `rule`, `message`, `detail`, `fixes` |

  A fix is `%{fix: key, label: words}`, with `run: {module, function}` for a plugin's own finding.
  A press on one pushes `fix_event` with `rule`, `fix`, `targets` (`"node:a,node:b"` for a folded
  row) and `id` (the first part's id). In an editor kind the host hands that to `fix/2`, which runs
  the finding's own `run`, else a `builder:audit:fixes` plugin's, else the kind's `fix/5`; a
  refusal is said under the row.

  `findings/2` collects an editor kind's findings: its `problems/2`, then what
  `builder:audit:checks` plugins add. `insights/2` collects the cards `builder:audit:insights`
  plugins draw over the findings, and `fixes/3` the fixes `builder:audit:fixes` plugins add to any
  rule.

  Telemetry: `[:mishka_cms, :builder, :audit, :listed]` when an editor kind's findings change
  (measurements: the count of each level; metadata: `editor`), and
  `[:mishka_cms, :builder, :audit, :fixed]` for each fix pressed (measurements: `count`, the parts
  it was handed; metadata: `editor`, `rule`, `fix`, `outcome` `:ops | :window | :refused`).
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  require Logger

  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilderWeb.Live.AuditParts
  alias MishkaCmsBuilderWeb.Live.KindAudit.Live
  alias MishkaCmsBuilderWeb.Live.KindHost
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsCore.Builder.Descriptor
  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Builder.Kind.Info

  @filters ["all", "errors", "warnings", "passed"]
  @ranks %{error: 0, warning: 1, note: 2, ok: 3}

  @typedoc "A finding as the panel reads it, whichever editor it came from."
  @type row :: %{
          rule: String.t() | nil,
          level: :error | :warning | :note | :ok,
          group: String.t() | atom() | nil,
          message: String.t(),
          detail: String.t() | nil,
          suggestion: String.t() | nil,
          target: {:node | :container | :edge, String.t()} | nil,
          field: String.t() | nil,
          fixes: [map()],
          finding: map()
        }

  @doc """
  What is wrong with an editor kind's document: its `problems/2`, then what `builder:audit:checks`
  plugins add for the kind, each handed the document (`document`, plain data) and `ctx` to look
  at (`MishkaCmsCore.Builder.Events.audit_checks/2`). Each is a
  `MishkaCmsCore.Builder.Kind.Document` `t:problem/0`.
  """
  @spec findings(module(), [map()], term(), map()) :: [map()]
  def findings(kind, problems, document, ctx) do
    key = Info.editor_key!(kind)

    seed =
      problems
      |> Enum.with_index()
      |> Enum.map(fn {problem, index} ->
        Map.merge(problem, %{key: "problem-#{index}", priority: index, editors: [key]})
      end)

    seed
    |> Events.audit_checks(%{editor: key, document: document, ctx: ctx})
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
      field: field(finding),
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

  # Only a plain name reaches the page's selector.
  defp field(%{field: field}) when is_binary(field) do
    case Regex.match?(~r/\A[a-zA-Z0-9_]+\z/, field) do
      true -> field
      false -> nil
    end
  end

  defp field(_finding), do: nil

  @typedoc """
  A row as the panel draws it: a `t:row/0` that stands for `count` equal findings, about the parts
  `targets` (in their order), in its group `group_id`.
  """
  @type folded :: %{
          required(:targets) => [{atom(), String.t()}],
          required(:count) => pos_integer(),
          optional(atom()) => term()
        }

  @doc """
  The rows of `findings` (either editor's), folded: findings with the same group, level, rule,
  message and part name are one row with their parts in `targets` and their number in `count`.
  The rows come worst first (errors, warnings, notes, then what passed), each level in the order
  its findings came. `parts` names the parts (`%{{type, id} => %{label, icon}}`).
  """
  @spec folded([map()], map()) :: [folded()]
  def folded(findings, parts \\ %{}) do
    findings
    |> Enum.map(&normalize/1)
    |> Enum.group_by(&fold_key(&1, parts))
    |> Enum.map(fn {_key, [first | _rest] = same} ->
      targets = same |> Enum.map(& &1.target) |> Enum.reject(&is_nil/1)
      Map.merge(first, %{targets: targets, count: length(same), at: first_at(findings, first)})
    end)
    |> Enum.sort_by(&{@ranks[&1.level], &1.at})
  end

  defp fold_key(row, parts) do
    name =
      case row.target do
        nil -> nil
        target -> (parts[target] && parts[target].label) || target
      end

    {row.group, row.level, row.rule, row.message, name}
  end

  defp first_at(findings, row), do: Enum.find_index(findings, &(&1 == row.finding))

  attr(:session, :map, required: true, doc: "the `MishkaCmsBuilder.DocumentSession` state")
  attr(:kind, :atom, required: true)
  attr(:findings, :list, required: true, doc: "the document's findings (`findings/2`)")
  attr(:current_user, :map, default: nil)
  attr(:overlay, :map, default: %{})

  attr(:palette, :list,
    default: [],
    doc: "the kind's library (`KindParts.palette/2`), whose entries' `svg` draw a part's own icon"
  )

  attr(:may_publish?, :boolean,
    default: nil,
    doc: "whether this person may publish, as the page knows it now; read here when left out"
  )

  attr(:locked, :string,
    default: nil,
    doc: "what a person who may not publish is told (the kind's `stage locked`)"
  )

  @doc """
  An editor kind's Audit tab in its right rail, handed what every rail tab is
  (`MishkaCmsBuilderWeb.Live.KindChrome`). Its `KindAudit.Live` component reads the rest itself
  (the parts' names and icons, the plugins' insights and fixes, who may publish, the filter that is
  on) and draws `panel/1`.
  """
  def tab(assigns) do
    ~H"""
    <.live_component
      module={Live}
      id="pb-kind-audit"
      session={@session}
      kind={@kind}
      findings={@findings}
      current_user={@current_user}
      palette={@palette}
      may_publish?={@may_publish?}
      locked={@locked}
      audited={@overlay[:audited] || 0}
    />
    """
  end

  @doc """
  What a fix pressed in an editor kind's Audit makes, for its host
  (`MishkaCmsBuilderWeb.Live.KindHost`) to run through the gate every change passes: `params` are
  the fix button's (`rule`, `fix`, `targets`), `assigns` the host's (`kind_host`, `session`,
  `findings`, `current_user`).

  The fix is the finding's own `run`, else a `builder:audit:fixes` plugin's whose key is `fix`,
  else the kind's `fix/5`; `run` functions are handed
  `%{rule, fix, targets, findings, document, ctx}`. The answer is the `fix/5` one; its label is
  the History row as it is ("Fixed: removed 2 empty groups"). A refusal is told to the panel,
  which says it under the row, and answers `:refused`.
  """
  @spec fix(map(), map()) :: {:ops, [map()], String.t()} | {:window, module()} | :refused
  def fix(%{"rule" => rule} = params, %{kind_host: %{kind: kind}, session: session} = assigns)
      when is_binary(rule) do
    fix = params["fix"] || ""
    targets = targets(params["targets"])
    actor = assigns[:current_user]
    editor = Info.editor_key!(kind)

    asked = %{
      rule: rule,
      fix: fix,
      targets: targets,
      findings: assigns[:findings] || [],
      document: session.document_module.dump(session.document),
      ctx: KindHost.ctx(actor, %{"id" => session.resource_id}, session.token)
    }

    answer = kind |> fixer(editor, actor, asked) |> run_fix(asked)
    told(answer, editor, asked, params["targets"])
  end

  def fix(_params, _assigns), do: :refused

  defp fixer(kind, editor, actor, asked) do
    own = Enum.find_value(asked.findings, &own_run(&1, asked))
    kind_fix? = function_exported?(Info.editor_document!(kind), :fix, 5)
    plugin = Enum.find(fixes(editor, actor, asked.rule), &(&1.key == asked.fix))

    fixer_of(own, unshadowed(plugin, kind_fix? && kind, asked), kind_fix? && kind)
  end

  # A KIND'S OWN FIX IS NEVER SHADOWED. When a finding offers the fix with no `run` of its own,
  # the fix is the kind's `fix/5`; a `builder:audit:fixes` plugin under the same key is told in
  # the log and left out, so a plugin's "remove" never runs in place of the kind's.
  defp unshadowed(nil, _kind, _asked), do: nil

  defp unshadowed(plugin, kind, asked) when is_atom(kind) and kind not in [nil, false] do
    case Enum.any?(asked.findings, &kind_offers?(&1, asked)) do
      true ->
        Logger.warning(
          "[Builder] the builder:audit:fixes plugin #{inspect(plugin.key)} has the key of " <>
            "#{inspect(kind)}'s own fix for #{inspect(asked.rule)}; the kind's fix runs"
        )

        nil

      false ->
        plugin
    end
  end

  defp unshadowed(plugin, _kind, _asked), do: plugin

  defp kind_offers?(finding, %{rule: rule, fix: fix, targets: targets}) do
    to_string(finding[:rule]) == rule and pinned?(finding, targets) and
      Enum.any?(finding[:fixes] || [], &(&1[:fix] == fix and is_nil(&1[:run])))
  end

  defp fixer_of({_m, _f} = run, _plugin, _kind), do: {:run, run}
  defp fixer_of(nil, %{run: {_m, _f} = run}, _kind), do: {:run, run}

  defp fixer_of(nil, _plugin, kind) when is_atom(kind) and kind not in [nil, false],
    do: {:kind, kind}

  defp fixer_of(nil, _plugin, _kind), do: :none

  defp own_run(finding, %{rule: rule, fix: fix, targets: targets}) do
    with true <- to_string(finding[:rule]) == rule,
         true <- pinned?(finding, targets),
         %{run: {_m, _f} = run} <- Enum.find(finding[:fixes] || [], &(&1[:fix] == fix)) do
      run
    else
      _no -> nil
    end
  end

  defp pinned?(_finding, []), do: true
  defp pinned?(finding, targets), do: normalize(finding).target in targets

  defp run_fix({:run, {module, function}}, asked), do: apply(module, function, [asked])

  defp run_fix({:kind, kind}, asked),
    do:
      Info.editor_document!(kind).fix(
        asked.rule,
        asked.fix,
        asked.targets,
        asked.document,
        asked.ctx
      )

  defp run_fix(:none, _asked), do: {:error, gettext("This cannot be fixed from here.")}

  defp told({:ops, ops, label}, editor, asked, _key) when is_list(ops) do
    fixed(editor, asked, :ops)
    {:ops, ops, label}
  end

  defp told({:window, module}, editor, asked, _key) do
    fixed(editor, asked, :window)
    {:window, module}
  end

  defp told(answer, editor, asked, key) do
    sentence =
      case answer do
        {:error, sentence} when is_binary(sentence) -> sentence
        _other -> gettext("This cannot be fixed from here.")
      end

    fixed(editor, asked, :refused)

    Phoenix.LiveView.send_update(Live,
      id: "pb-kind-audit",
      refused: {refusal_key(asked.rule, key), sentence}
    )

    :refused
  end

  defp fixed(editor, asked, outcome) do
    :telemetry.execute(
      [:mishka_cms, :builder, :audit, :fixed],
      %{count: max(length(asked.targets), 1)},
      %{editor: editor, rule: asked.rule, fix: asked.fix, outcome: outcome}
    )
  end

  @doc false
  def refusal_key(rule, targets), do: "#{rule}|#{targets}"

  defp targets(text) when is_binary(text) do
    text
    |> String.split(",", trim: true)
    |> Enum.flat_map(fn pair ->
      case String.split(pair, ":", parts: 2) do
        [type, id] when type in ~w(node container edge) and id != "" ->
          [{String.to_existing_atom(type), id}]

        _bad ->
          []
      end
    end)
  end

  defp targets(_text), do: []

  @doc """
  The name and icon of each part `findings` name in the graph `document`: a node's label and its
  icon, a group's, and a pipe's "From → To" when it has no name. A document that is not a graph
  names nothing.

  A node's icon the builder's set does not hold is drawn the way the kind's library draws it: the
  `svg` path of the `palette` entry (`MishkaCmsBuilderWeb.Live.KindParts.palette/2`) whose `icon`
  has that name, so a kind's own icons show in the Audit as on its cards. Else the box.
  """
  @spec parts(term(), [map()], [{String.t(), String.t(), [map()]}]) :: %{
          {atom(), String.t()} => %{label: String.t(), icon: atom(), svg: String.t() | nil}
        }
  def parts(document, findings, palette \\ [])

  def parts(%Graph{} = graph, findings, palette) do
    glyphs = glyphs(palette)

    for finding <- findings,
        target = normalize(finding).target,
        target != nil,
        part = part(graph, target, glyphs),
        into: %{},
        do: {target, part}
  end

  def parts(_document, _findings, _palette), do: %{}

  defp glyphs(palette) do
    for {_name, _label, entries} <- palette,
        %{icon: icon, config: %{svg: svg}} when is_binary(svg) and not is_nil(icon) <- entries,
        into: %{},
        do: {to_string(icon), svg}
  end

  defp part(graph, {:node, id}, glyphs) do
    case Graph.get(graph, id) do
      %Graph.Node{} = node ->
        known = Panels.known_icon(node.icon)

        %{
          label: named(node.label, id),
          icon: known || :box,
          svg: (is_nil(known) && glyphs[to_string(node.icon)]) || nil
        }

      _gone ->
        nil
    end
  end

  defp part(graph, target, _glyphs), do: part(graph, target)

  defp part(graph, {:container, id}) do
    case Graph.get(graph, id) do
      %Graph.Container{} = container -> %{label: named(container.label, id), icon: :frame}
      _gone -> nil
    end
  end

  defp part(graph, {:edge, id}) do
    case Graph.get(graph, id) do
      %Graph.Edge{} = edge -> %{label: pipe_name(graph, edge), icon: :arrow_right}
      _gone -> nil
    end
  end

  defp pipe_name(_graph, %{label: label}) when is_binary(label) and label != "", do: label

  defp pipe_name(graph, edge),
    do:
      gettext("%{from} → %{to}",
        from: graph |> Graph.get(edge.from) |> end_name(edge.from),
        to: graph |> Graph.get(edge.to) |> end_name(edge.to)
      )

  defp end_name(%{label: label}, id), do: named(label, id)
  defp end_name(_none, id), do: id

  defp named(label, _id) when is_binary(label) and label != "", do: label
  defp named(_label, id), do: id

  attr(:id, :string,
    default: "pb-kind-checks",
    doc: "the panel's id; its parts' ids start with it (`<id>-group-<key>`, `<id>-fix-<rule>`)"
  )

  attr(:findings, :list, required: true, doc: "either editor's findings; see `normalize/1`")

  attr(:groups, :list,
    default: [],
    doc:
      "`[{key, title}]`: the headings in their order, each drawn even when it holds nothing; a finding's other group follows them, one with none sits under \"Other\""
  )

  attr(:parts, :map,
    default: %{},
    doc:
      "the name and icon of each part a finding names: `%{{:node, id} => %{label, icon, svg}}`, `svg` a kind's own icon path drawn in place of `icon`"
  )

  attr(:heading, :string, default: nil, doc: "the small line over the summary's title")

  attr(:note, :string,
    default: nil,
    doc: "a sentence after the summary line, such as who publishes it"
  )

  attr(:filter, :string, default: "all", values: @filters, doc: "the filter chip that is on")
  attr(:filter_event, :string, default: "audit_filter", doc: "pushed with `filter`")
  attr(:target, :any, default: nil, doc: "`phx-target` of the filter chips")
  attr(:select_event, :string, default: "select", doc: "a row's press: pushed with `type`, `id`")

  attr(:selection, :any,
    default: nil,
    doc: "what is chosen, `{type, id}`: a folded row's press chooses the part after it"
  )

  attr(:fix_event, :string,
    default: "audit_fix",
    doc: "a fix's press: pushed with `rule`, `fix`, `targets` and `id`"
  )

  attr(:refused, :map,
    default: %{},
    doc: "why a fix was not made, by `refusal_key/2` of its rule and targets"
  )

  attr(:rerun_event, :any,
    default: "audit_rerun",
    doc: "Re-run; with `nil` the card says the checks run as you edit"
  )

  attr(:publish_event, :string,
    default: nil,
    doc: "the all-clear state's Publish button; none when `nil`"
  )

  attr(:may_publish?, :boolean, default: true)
  attr(:insights, :list, default: [], doc: "`insights/2`: the cards over the findings")
  attr(:insight_assigns, :map, default: %{}, doc: "what each insight card is handed")

  @doc """
  The panel: the summary, the insight cards, the filter chips (a chip with nothing to show is left
  out, unless it is on), the findings in their groups with their fixes, and the all-clear state.
  """
  def panel(assigns) do
    rows = folded(assigns.findings, assigns.parts)
    counts = counts(rows)

    assigns =
      assigns
      |> assign(:counts, counts)
      |> assign(:open, counts.error + counts.warning)
      |> assign(:worst, worst(counts))
      |> assign(:shown, grouped(rows, assigns.groups, assigns.filter))

    ~H"""
    <div
      id={@id}
      data-testid="audit-panel"
      data-filter={@filter}
      class="flex min-h-0 flex-1 flex-col gap-3.5 overflow-y-auto p-3.5 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
    >
      <section
        id={"#{@id}-summary-card"}
        class={[
          "flex-none rounded-[14px] border p-3.5",
          (@open == 0 && "border-[#d7eddf] bg-[#f4fbf7]") || "border-[#f0efea] bg-[#faf9f6]"
        ]}
      >
        <div class="flex items-center gap-3">
          <AuditParts.ring
            id={"#{@id}-score"}
            passed={@counts.ok}
            checks={@counts.ok + @open}
            open={@open}
            level={@worst}
          />
          <div class="min-w-0 flex-1">
            <div class="text-[10px] font-bold uppercase tracking-[0.1em] text-[#8a877f]">
              {@heading || gettext("Audit")}
            </div>
            <div
              id={"#{@id}-title"}
              class="mt-0.5 font-['Space_Grotesk'] text-[15px] font-bold leading-tight text-[#1b1a18]"
            >
              {title(@open)}
            </div>
            <div
              id={"#{@id}-summary"}
              class="mt-0.5 text-[11px] font-medium leading-[1.45] text-[#6d6a63]"
            >
              {summary(@counts, @publish_event)}
            </div>
            <div
              :if={@note}
              id={"#{@id}-note"}
              class="mt-0.5 text-[11px] font-medium leading-[1.45] text-[#8a877f]"
            >
              {@note}
            </div>
          </div>
        </div>
        <div class="mt-2.5 flex items-center gap-2 border-t border-[#ecebe6]/70 pt-2 text-[10.5px] font-medium text-[#8a877f]">
          <span :if={@counts.ok + @open > 0} id={"#{@id}-passed"}>
            {gettext("%{passed} of %{checks} checks pass",
              passed: @counts.ok,
              checks: @counts.ok + @open
            )}
          </span>
          <span class="flex-1" />
          <button
            :if={@rerun_event}
            type="button"
            id={"#{@id}-rerun"}
            phx-click={@rerun_event}
            title={gettext("Check the document again")}
            class="-my-1 inline-flex h-6 flex-none items-center gap-1 rounded-[7px] border border-[#ecebe6] bg-white px-2 text-[10.5px] font-semibold text-[#5c5a54] hover:bg-[#f2f1fc] hover:text-[#4f4bcc]"
          >
            <Panels.icon name={:refresh} size={11} />{gettext("Re-run")}
          </button>
          <span :if={!@rerun_event} class="inline-flex items-center gap-1">
            <span class="size-1.5 rounded-full bg-[#1f9d6b]" />{gettext("Checked as you edit")}
          </span>
        </div>
        <button
          :if={(@open == 0 and @publish_event) && @may_publish?}
          type="button"
          id={"#{@id}-publish"}
          phx-click={@publish_event}
          class="mt-3 inline-flex h-8 w-full items-center justify-center gap-1.5 rounded-[9px] bg-[linear-gradient(140deg,#6d69e6,#4f4bcc)] text-[12px] font-semibold text-white shadow-[0_1px_2px_rgba(30,28,24,.12)] hover:brightness-105"
        >
          <Panels.icon name={:rocket} size={14} />{gettext("Publish")}
        </button>
      </section>

      <div :if={@insights != []} id={"#{@id}-insights"} class="flex flex-none flex-col gap-2.5">
        <.insight :for={insight <- @insights} insight={insight} assigns_for={@insight_assigns} />
      </div>

      <div
        :if={@findings != []}
        id={"#{@id}-filters"}
        role="toolbar"
        aria-label={gettext("Show")}
        class="flex flex-none flex-wrap gap-1.5"
      >
        <AuditParts.filter_chip
          :for={{value, label, tone, count} <- chips(@counts, @filter)}
          id={"#{@id}-filter-#{value}"}
          label={label}
          value={value}
          count={count}
          tone={tone}
          on={@filter == value}
          event={@filter_event}
          target={@target}
        />
      </div>

      <section :for={group <- @shown} id={"#{@id}-group-#{group.slug}"} class="flex-none">
        <AuditParts.group_head
          id={"#{@id}-group-#{group.slug}-head"}
          badge_id={"#{@id}-badge-#{group.slug}"}
          title={group.title}
          issues={group.issues}
          notes={group.notes}
        />
        <div class="flex flex-col gap-[7px]">
          <%= for row <- group.rows do %>
            <AuditParts.passed_row
              :if={row.level == :ok}
              id={row_id(@id, row)}
              message={row.message}
              detail={row.detail}
            />
            <AuditParts.row
              :if={row.level != :ok}
              id={row_id(@id, row)}
              level={row.level}
              message={row.message}
              detail={row.detail}
              suggestion={row.suggestion}
              part={part_of(@parts, row)}
              count={row.count}
              at={at(row, @selection)}
              select={select(row, @selection, @select_event)}
              refused={@refused[refusal_key(row.rule, joined(row.targets))]}
            >
              <:fixes :if={fixes?(row)}>
                <AuditParts.fix_button
                  :for={{fix, index} <- Enum.with_index(row.fixes)}
                  id={fix_id(@id, row, fix, index)}
                  label={fix_label(fix, row.count)}
                  event={@fix_event}
                  data-rule={(index == 0 && row.rule) || nil}
                  data-fix={fix[:fix]}
                  values={fix_values(row, fix)}
                />
              </:fixes>
              <:fixes :if={row.fixes == [] and row.targets != []}>
                <AuditParts.fix_button
                  id={"#{row_id(@id, row)}-show"}
                  kind={:show}
                  label={gettext("Show me")}
                  event={@select_event}
                  values={select_values(row, @selection)}
                />
              </:fixes>
            </AuditParts.row>
          <% end %>
          <p
            :if={group.rows == []}
            class="m-0 px-2 py-1 text-[11px] font-medium text-[#8a877f]"
          >
            {gettext("Nothing to report.")}
          </p>
        </div>
      </section>

      <p
        :if={@shown == [] and @findings != []}
        id={"#{@id}-empty-filter"}
        class="m-0 px-1 text-[11.5px] font-medium text-[#8a877f]"
      >
        {empty_filter(@filter)}
      </p>
    </div>
    """
  end

  attr(:insight, :map, required: true)
  attr(:assigns_for, :map, required: true)

  defp insight(%{insight: %{render: module}} = assigns) when is_atom(module) and module != nil do
    ~H"""
    <.live_component
      module={@insight.render}
      id={"pb-audit-insight-#{@insight.key}"}
      {@assigns_for}
    />
    """
  end

  defp insight(assigns) do
    ~H"""
    {Descriptor.render(@insight, @assigns_for)}
    """
  end

  defp counts(rows) do
    base = %{error: 0, warning: 0, note: 0, ok: 0}
    Enum.reduce(rows, base, &Map.update!(&2, &1.level, fn n -> n + &1.count end))
  end

  defp worst(%{error: n}) when n > 0, do: :error
  defp worst(%{warning: n}) when n > 0, do: :warning
  defp worst(%{note: n}) when n > 0, do: :note
  defp worst(_counts), do: :ok

  defp title(0), do: gettext("Nothing to fix.")
  defp title(open), do: ngettext("1 thing to fix", "%{count} things to fix", open)

  defp summary(%{error: 0, warning: 0}, nil), do: gettext("Every check passes.")
  defp summary(%{error: 0, warning: 0}, _publish), do: gettext("Ready to publish.")

  defp summary(%{error: errors, warning: warnings}, _publish) do
    [
      errors > 0 && ngettext("%{count} stops a publish", "%{count} stop a publish", errors),
      warnings > 0 && ngettext("%{count} warning", "%{count} warnings", warnings),
      errors == 0 && gettext("nothing stops a publish")
    ]
    |> Enum.filter(& &1)
    |> Enum.join(" · ")
  end

  defp chips(counts, filter) do
    [
      {"all", gettext("All"), :neutral, counts.error + counts.warning + counts.note + counts.ok},
      {"errors", gettext("Stops a publish"), :error, counts.error},
      {"warnings", gettext("Warnings"), :warning, counts.warning},
      {"passed", gettext("Passed"), :ok, counts.ok}
    ]
    |> Enum.filter(fn {value, _label, _tone, count} ->
      value == "all" or value == filter or count > 0
    end)
  end

  defp empty_filter("errors"), do: gettext("Nothing stops a publish.")
  defp empty_filter("warnings"), do: gettext("No warnings.")
  defp empty_filter("passed"), do: gettext("No check has passed yet.")
  defp empty_filter(_all), do: gettext("Nothing to report.")

  defp grouped(rows, groups, filter) do
    listed = Enum.map(groups, &elem(&1, 0))

    others =
      rows
      |> Enum.map(& &1.group)
      |> Enum.uniq()
      |> Enum.reject(&(is_nil(&1) or &1 in listed))

    headings =
      groups ++
        Enum.map(others, &{&1, group_title(&1)}) ++
        ((Enum.any?(rows, &is_nil(&1.group)) && [{nil, gettext("Other")}]) || [])

    for {key, title} <- headings,
        all = Enum.filter(rows, &(&1.group == key)),
        shown = Enum.filter(all, &shown?(&1, filter)),
        shown != [] or (filter == "all" and key in listed) do
      %{
        slug: slug(key),
        title: title,
        rows: shown,
        issues: all |> Enum.filter(&(&1.level in [:error, :warning])) |> sum(),
        notes: all |> Enum.filter(&(&1.level == :note)) |> sum()
      }
    end
  end

  defp sum(rows), do: rows |> Enum.map(& &1.count) |> Enum.sum()

  defp shown?(_row, "all"), do: true
  defp shown?(row, "errors"), do: row.level == :error
  defp shown?(row, "warnings"), do: row.level == :warning
  defp shown?(row, "passed"), do: row.level == :ok

  defp group_title(key) when is_atom(key),
    do: key |> Atom.to_string() |> String.replace("_", " ") |> String.capitalize()

  defp group_title(key), do: to_string(key)

  defp slug(nil), do: "other"

  defp slug(key),
    do:
      key
      |> to_string()
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9]+/u, "-")
      |> String.trim("-")

  defp row_id(id, row) do
    tail =
      case row.targets do
        [{_type, part} | _rest] -> "-#{part}"
        [] -> "-#{row.at}"
      end

    "#{id}-row-#{slug(row.rule || "finding")}#{tail}"
  end

  defp fix_id(id, row, fix, 0), do: base_fix_id(id, row) <> fix_tail(fix, nil)
  defp fix_id(id, row, fix, _index), do: base_fix_id(id, row) <> fix_tail(fix, :named)

  defp base_fix_id(id, %{rule: rule, targets: [{_type, part} | _rest]}),
    do: "#{id}-fix-#{rule}-#{part}"

  defp base_fix_id(id, %{rule: rule}), do: "#{id}-fix-#{rule}"

  defp fix_tail(_fix, nil), do: ""
  defp fix_tail(fix, :named), do: "-#{fix[:fix]}"

  defp fixes?(%{rule: rule, fixes: [_ | _]}) when is_binary(rule), do: true
  defp fixes?(_row), do: false

  defp fix_label(fix, 1), do: fix.label

  defp fix_label(fix, count),
    do: gettext("%{fix} · all %{count}", fix: fix.label, count: count)

  defp fix_values(row, fix) do
    %{
      rule: row.rule,
      fix: fix[:fix],
      targets: joined(row.targets),
      id: first_id(row.targets)
    }
  end

  defp joined(targets), do: Enum.map_join(targets, ",", fn {type, id} -> "#{type}:#{id}" end)

  defp first_id([{_type, id} | _rest]), do: id
  defp first_id([]), do: nil

  defp part_of(parts, %{targets: [target | _rest]}), do: parts[target]
  defp part_of(_parts, _row), do: nil

  defp at(%{targets: targets}, selection) do
    case Enum.find_index(targets, &(&1 == selection)) do
      nil -> nil
      index -> index + 1
    end
  end

  defp select(%{targets: []}, _selection, _event), do: nil

  defp select(row, selection, event) do
    {type, id} = next(row.targets, selection)
    %{event: event, type: type, id: id, field: row[:field]}
  end

  defp select_values(row, selection) do
    {type, id} = next(row.targets, selection)

    case row[:field] do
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

defmodule MishkaCmsBuilderWeb.Live.KindAudit.Live do
  @moduledoc """
  The Audit panel's state (`MishkaCmsBuilderWeb.Live.KindAudit.panel/1`): the filter chip that is
  on and the refusals said under the rows.

  Handed an editor kind's `session`, `kind`, `findings` and `current_user` (`KindAudit.tab/1`), it
  works the rest out each time the findings change: the parts' names, the fixes
  `builder:audit:fixes` plugins add, the insight cards, who may publish. Handed the panel's own
  attributes instead (the page editor's `MishkaCmsBuilderWeb.Live.PageAudit`), it draws them as
  they are.
  """
  use Phoenix.LiveComponent

  alias MishkaCmsBuilderWeb.Live.KindAudit
  alias MishkaCmsBuilderWeb.Live.KindHost
  alias MishkaCmsBuilderWeb.Live.KindPublish
  alias MishkaCmsCore.Builder.Kind.Info

  @filters ["all", "errors", "warnings", "passed"]

  @impl true
  def update(%{refused: {key, sentence}}, socket),
    do: {:ok, update(socket, :refused, &Map.put(&1, key, sentence))}

  def update(assigns, socket) do
    before = socket.assigns[:findings]

    next =
      socket
      |> assign(assigns)
      |> assign_new(:filter, fn -> "all" end)
      |> assign_new(:refused, fn -> %{} end)
      |> changed(before)

    {:ok, next}
  end

  defp changed(%{assigns: %{findings: same}} = socket, same), do: kind_side(socket, false)

  defp changed(socket, _before) do
    socket
    |> assign(:refused, %{})
    |> kind_side(true)
  end

  defp kind_side(%{assigns: %{kind: kind, session: session}} = socket, changed?)
       when is_atom(kind) and not is_nil(kind) do
    editor = Info.editor_key!(kind)
    actor = socket.assigns[:current_user]
    findings = socket.assigns.findings

    may_publish? =
      case socket.assigns[:may_publish?] do
        nil ->
          KindPublish.may?(
            kind,
            KindHost.ctx(actor, %{"id" => session.resource_id}, session.token)
          )

        known ->
          known
      end

    socket =
      socket
      |> assign(:selection, session.selection)
      |> assign(:may_publish?, may_publish?)
      |> assign(:note, note(may_publish?, socket.assigns[:locked]))

    case changed? or not Map.has_key?(socket.assigns, :panel_findings) do
      true -> kind_listed(socket, kind, editor, actor, findings)
      false -> insighted(socket, kind, actor)
    end
  end

  defp kind_side(socket, _changed?), do: socket

  defp kind_listed(socket, kind, editor, actor, findings) do
    listed(editor, findings)
    session = socket.assigns.session

    assign(socket,
      panel_findings: Enum.map(findings, &with_plugin_fixes(&1, editor, actor)),
      parts: KindAudit.parts(session.document, findings, socket.assigns[:palette] || []),
      insights: KindAudit.insights(editor, actor),
      publish_event: (Info.stage?(kind) && "stage_publish") || nil
    )
    |> insighted(kind, actor)
  end

  # An insight card reads the document as it is now: its assigns follow every change of the
  # session, even one that changed no finding.
  defp insighted(
         %{
           assigns: %{
             insight_assigns: %{revision: revision, audited: audited},
             session: %{revision: revision},
             audited: audited
           }
         } = socket,
         _kind,
         _actor
       ),
       do: socket

  defp insighted(%{assigns: %{session: session, findings: findings}} = socket, kind, actor),
    do:
      assign(socket, :insight_assigns, %{
        session: session,
        kind: kind,
        document: session.document,
        findings: findings,
        revision: session.revision,
        audited: socket.assigns[:audited] || 0,
        ctx: KindHost.ctx(actor, %{"id" => session.resource_id}, session.token),
        current_user: actor
      })

  # A person who may not publish reads the kind's own `stage locked` sentence, as on the bar's
  # dulled button, else the builder's.
  defp note(true, _locked), do: nil
  defp note(false, locked) when is_binary(locked), do: locked
  defp note(false, _locked), do: KindPublish.not_yours()

  defp with_plugin_fixes(%{rule: rule} = finding, editor, actor) when not is_nil(rule) do
    added =
      for plugin <- KindAudit.fixes(editor, actor, to_string(rule)),
          do: %{fix: plugin.key, label: Gettext.gettext(MishkaCmsCore.Gettext, plugin.label)}

    Map.put(finding, :fixes, (finding[:fixes] || []) ++ added)
  end

  defp with_plugin_fixes(finding, _editor, _actor), do: finding

  defp listed(editor, findings) do
    counts = Enum.frequencies_by(findings, &KindAudit.normalize(&1).level)

    :telemetry.execute(
      [:mishka_cms, :builder, :audit, :listed],
      %{
        error: Map.get(counts, :error, 0),
        warning: Map.get(counts, :warning, 0),
        note: Map.get(counts, :note, 0),
        ok: Map.get(counts, :ok, 0)
      },
      %{editor: editor}
    )
  end

  @impl true
  def handle_event("audit_filter", %{"filter" => filter}, socket) when filter in @filters,
    do: {:noreply, assign(socket, :filter, filter)}

  def handle_event("audit_filter", _params, socket), do: {:noreply, socket}

  @impl true
  def render(%{kind: kind} = assigns) when is_atom(kind) and not is_nil(kind) do
    ~H"""
    <div class="flex min-h-0 flex-1 flex-col">
      <KindAudit.panel
        findings={@panel_findings}
        parts={@parts}
        filter={@filter}
        target={@myself}
        selection={@selection}
        refused={@refused}
        rerun_event={nil}
        publish_event={@publish_event}
        may_publish?={@may_publish?}
        note={@note}
        insights={@insights}
        insight_assigns={@insight_assigns}
      />
    </div>
    """
  end

  def render(assigns) do
    ~H"""
    <div class="flex min-h-0 flex-1 flex-col">
      <KindAudit.panel
        id={@panel_id}
        findings={@findings}
        groups={@groups}
        heading={@heading}
        filter={@filter}
        target={@myself}
        rerun_event={@rerun_event}
        insights={@insights}
        insight_assigns={@insight_assigns}
      />
    </div>
    """
  end
end
