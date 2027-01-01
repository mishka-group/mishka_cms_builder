# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindAudit do
  @moduledoc """
  The Audit both editors draw in their right rail: an editor kind's
  (`MishkaCmsBuilderWeb.Live.KindChrome`, through `tab/1`) and the page editor's
  (`MishkaCmsBuilderWeb.Live.PageAudit`). It is a MishkaGervaz table over
  `MishkaCmsBuilder.AuditFinding`, held by the `KindAudit.Live` component: the resource folds the
  findings into rows, `MishkaCmsBuilderWeb.Templates.Audit` lays the panel out and
  `MishkaCmsBuilderWeb.UIAdapters.Audit` paints its pieces. An editor kind names its own template
  and adapter in its `audit` section (`MishkaCmsCore.Builder.Kind.Info.audit_template/1`,
  `audit_ui_adapter/1`).

  Top to bottom: a summary card (a ring of the passed checks over all checks, the number left to
  fix, a line saying how many stop a publish and how many are warnings, Re-run), the cards
  `builder:audit:insights` plugins draw (nothing at all when there is none), the filter chips (All,
  Stops a publish, Warnings, Passed), then the findings in their groups. Each row shows the part it
  is about (icon and name), the message, the reason, the suggestion and its fix buttons, or "Show
  me" when it has none. A finding nobody has a fix for offers a Fix the site's assistant makes, when it
  takes one (`assistant_fix/0`, `ask/2`). Findings with the same rule, message and part name fold into one row with
  "×2": a press on it chooses the next of them, and its fix says "Fix all 2" and is handed every
  part at once. With nothing left to fix the card says so and offers Publish.

  A fix is `%{fix: key, label: words}`, with `run: {module, function}` for a plugin's own finding.
  A press on one pushes `audit_fix` with `rule`, `fix`, `targets` (`"node:a,node:b"` for a folded
  row) and `id` (the first part's id). In an editor kind the host hands that to `fix/2`, which runs
  the finding's own `run`, else a `builder:audit:fixes` plugin's, else the kind's `fix/5`; a
  refusal is said under the row.

  `findings/4` collects an editor kind's findings: its `problems/2`, then what
  `builder:audit:checks` plugins add. `insights/2` collects the cards `builder:audit:insights`
  plugins draw over the findings, and `fixes/3` the fixes `builder:audit:fixes` plugins add to any
  rule.

  Telemetry: `[:mishka_cms, :builder, :audit, :listed]` when an editor kind's findings change
  (measurements: the count of each level; metadata: `editor`), and
  `[:mishka_cms, :builder, :audit, :fixed]` for each fix pressed (measurements: `count`, the parts
  it was handed; metadata: `editor`, `rule`, `fix`, `outcome` `:ops | :window | :asked | :refused`).
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  require Logger

  alias MishkaCmsBuilder.{Assistant, AuditFinding, DocumentSession, Graph}
  alias MishkaCmsBuilderWeb.Live.KindAudit.Live
  alias MishkaCmsBuilderWeb.Live.KindHost
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsCore.Builder.Descriptor
  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Builder.Kind.Info
  alias MishkaCmsCore.Localized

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

  attr(:session, :map, required: true, doc: "the `MishkaCmsBuilder.DocumentSession` state")
  attr(:kind, :atom, required: true)
  attr(:findings, :list, required: true, doc: "the document's findings (`findings/4`)")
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

  attr(:refusal, :string,
    default: nil,
    doc:
      "why this page may not publish now (it only watches, or a preview or a version is shown): the Audit offers no Publish and says it"
  )

  attr(:stage, :map,
    default: %{},
    doc:
      "the stage (`KindPublish.stage/2`): at `state: :live` the draft is what is live, so the Audit offers no Publish and says its `label`"
  )

  attr(:asks?, :boolean,
    default: false,
    doc: "whether the site's assistant takes a finding that has no fix"
  )

  @doc """
  An editor kind's Audit tab in its right rail, handed what every rail tab is
  (`MishkaCmsBuilderWeb.Live.KindChrome`). Its `KindAudit.Live` component reads the rest itself
  (the parts' names and icons, the plugins' insights and fixes, who may publish, the kind's own
  template and adapter) and hands it to the Audit's table.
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
      refusal={@refusal}
      locked={@locked}
      stage={@stage}
      audited={@overlay[:audited] || 0}
      asks?={@asks?}
    />
    """
  end

  @assistant "assistant"

  @doc "The Fix of a finding nobody has a fix for: the site's assistant is asked to make it."
  @spec assistant_fix() :: %{fix: String.t(), label: String.t(), hint: String.t()}
  def assistant_fix,
    do: %{
      fix: @assistant,
      label: gettext("Fix"),
      hint: gettext("The assistant fixes it, and you see its work in the Assistant tab")
    }

  @doc "Whether a pressed fix is the assistant's (`assistant_fix/0`)."
  @spec assistant_fix?(map()) :: boolean()
  def assistant_fix?(params), do: params["fix"] == @assistant

  @doc """
  Hands the finding pressed in an editor kind's Audit to the assistant the site uses now
  (`MishkaCmsBuilder.Assistant.take/4`), as the person on the page: its message and what to do about it, with
  its rule and every part it stands for. A refusal is said under the row.
  """
  @spec ask(map(), map()) :: :ok | :refused
  def ask(%{"rule" => rule} = params, %{kind_host: %{kind: kind}, session: session} = assigns) do
    editor = Info.editor_key!(kind)
    actor = assigns[:current_user]
    targets = targets(params["targets"])
    asked = %{rule: rule, fix: @assistant, targets: targets}
    finding = Enum.find(assigns[:findings] || [], &found?(&1, rule, targets))

    with %{} <- finding,
         {:ok, assistant} <- Assistant.pick(editor, DocumentSession.record_site(session), actor),
         :ok <- Assistant.take(assistant, session, wish(finding, params), actor) do
      fixed(editor, asked, :asked)
      :ok
    else
      {:error, sentence} ->
        told({:error, sentence}, editor, asked, params["targets"])

      _gone ->
        told(
          {:error, gettext("This site does not use that assistant now, so nothing was changed.")},
          editor,
          asked,
          params["targets"]
        )
    end
  end

  defp found?(finding, rule, targets),
    do: to_string(finding[:rule]) == rule and pinned?(finding, targets)

  defp wish(finding, %{"rule" => rule, "targets" => pressed} = params) do
    targets = targets(pressed)

    %{
      text: finding |> prompt() |> everywhere(params),
      node_id: Enum.find_value(targets, fn {type, id} -> if(type == :node, do: id) end),
      rule: rule,
      targets: targets,
      reason: :audit
    }
  end

  @doc "`text`, what is asked about a finding, with how many parts the pressed row stands for."
  @spec everywhere(String.t(), map()) :: String.t()
  def everywhere(text, params) do
    case params["targets"] |> targets() |> length() do
      count when count > 1 ->
        Localized.plain(
          "default",
          gettext_noop("{$text} It is so in {$count} places: fix each of them."),
          text: text,
          count: count
        )

      _one_or_none ->
        text
    end
  end

  @doc "What the assistant is asked about `finding`: its message and what to do about it."
  @spec prompt(map()) :: String.t()
  def prompt(finding) do
    %{message: message, detail: detail, suggestion: suggestion} = AuditFinding.normalize(finding)

    words =
      [message, detail, suggestion]
      |> Enum.filter(&is_binary/1)
      |> Enum.uniq()
      |> Enum.map_join(" ", &sentence/1)

    Localized.plain("default", gettext_noop("Fix this: {$finding}"), finding: words)
  end

  defp sentence(words) do
    case String.ends_with?(words, [".", "!", "?", "…", "؟", "。"]) do
      true -> words
      false -> words <> "."
    end
  end

  @doc "Says `sentence` under the row of the Audit `panel` whose fix was pressed with `params`."
  @spec refused(String.t(), map(), String.t()) :: term()
  def refused(panel, params, sentence) do
    Phoenix.LiveView.send_update(Live,
      id: panel,
      refused: {AuditFinding.refusal_key(params["rule"], params["targets"]), sentence}
    )
  end

  @doc """
  What a fix pressed in an editor kind's Audit makes, for its host
  (`MishkaCmsBuilderWeb.Live.KindHost`) to run through the gate every change passes: `params` are
  the fix button's (`rule`, `fix`, `targets`), `assigns` the host's (`kind_host`, `session`,
  `findings`, `current_user`).

  The fix is the finding's own `run`, else a `builder:audit:fixes` plugin's whose key is `fix`,
  else the kind's `fix/5`; `run` functions are handed
  `%{kind, rule, fix, targets, findings, document, ctx}`. The answer is the `fix/5` one; its label is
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
      kind: kind,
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
  defp pinned?(finding, targets), do: AuditFinding.normalize(finding).target in targets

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

    refused("pb-kind-audit", %{"rule" => asked.rule, "targets" => key}, sentence)
    :refused
  end

  defp fixed(editor, asked, outcome) do
    :telemetry.execute(
      [:mishka_cms, :builder, :audit, :fixed],
      %{count: max(length(asked.targets), 1)},
      %{editor: editor, rule: asked.rule, fix: asked.fix, outcome: outcome}
    )
  end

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
        target = AuditFinding.normalize(finding).target,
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
      gettext("{$from} → {$to}",
        from: graph |> Graph.get(edge.from) |> end_name(edge.from),
        to: graph |> Graph.get(edge.to) |> end_name(edge.to)
      )

  defp end_name(%{label: label}, id), do: named(label, id)
  defp end_name(_none, id), do: id

  defp named(label, _id) when is_binary(label) and label != "", do: label
  defp named(_label, id), do: id
end

defmodule MishkaCmsBuilderWeb.Live.KindAudit.Live do
  @moduledoc """
  The Audit's state, around its MishkaGervaz table (`MishkaCmsBuilder.AuditFinding`): the
  refusals said under the rows, and what the table is handed in its `path_params`
  (`t:MishkaCmsBuilder.AuditFinding.context/0`). The filter chip that is on is the table's own.

  Handed an editor kind's `session`, `kind`, `findings` and `current_user` (`KindAudit.tab/1`), it
  works the rest out each time the findings change: the parts' names, the fixes
  `builder:audit:fixes` plugins add, the insight cards, who may publish, and the kind's own Audit
  template and UI adapter. Handed the panel's own values instead (the page editor's
  `MishkaCmsBuilderWeb.Live.PageAudit`: `panel_id`, `findings`, `groups`, `heading`,
  `rerun_event`, `insights`, `insight_assigns`, and `parts`, `selection` and `publish_event` when
  it has them), it hands them on as they are.

  When the findings, the part chosen or a refusal change, the table is handed new `path_params`
  and reads its rows again by itself. The insight cards are the table's `before_table` slot, so
  they follow every change of the document without a read.
  """
  use Phoenix.LiveComponent

  alias MishkaCmsBuilder.AuditFinding
  alias MishkaCmsBuilderWeb.Live.KindAudit
  alias MishkaCmsBuilderWeb.Live.KindHost
  alias MishkaCmsBuilderWeb.Live.KindPublish
  alias MishkaCmsCore.Builder.Descriptor
  alias MishkaCmsCore.Builder.Kind.Info

  @impl true
  def update(%{refused: {key, sentence}}, socket) do
    next =
      socket
      |> update(:refused, &Map.put(&1, key, sentence))
      |> in_context()

    {:ok, next}
  end

  def update(assigns, socket) do
    before = {socket.assigns[:findings], socket.assigns[:asks?]}

    next =
      socket
      |> assign(assigns)
      |> assign_new(:panel_id, fn -> "pb-kind-checks" end)
      |> assign_new(:refused, fn -> %{} end)
      |> assign_new(:groups, fn -> [] end)
      |> assign_new(:insights, fn -> [] end)
      |> assign_new(:insight_assigns, fn -> %{} end)
      |> assign_new(:template, fn -> nil end)
      |> assign_new(:ui_adapter, fn -> nil end)
      |> assign_new(:current_user, fn -> nil end)
      |> assign_new(:asks?, fn -> false end)
      |> changed(before)
      |> in_context()

    {:ok, next}
  end

  defp changed(%{assigns: %{findings: same, asks?: asks?}} = socket, {same, asks?}),
    do: kind_side(socket, false)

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

    case changed? or not Map.has_key?(socket.assigns, :summary) do
      true -> kind_listed(socket, kind, editor, actor, findings)
      false -> insighted(socket, kind, actor)
    end
  end

  defp kind_side(socket, true),
    do: listed(socket, socket.assigns.findings, socket.assigns[:parts] || %{})

  defp kind_side(socket, false), do: socket

  defp kind_listed(socket, kind, editor, actor, findings) do
    told(editor, findings)
    session = socket.assigns.session
    parts = KindAudit.parts(session.document, findings, socket.assigns[:palette] || [])

    socket
    |> assign(
      insights: KindAudit.insights(editor, actor),
      publish_event: (Info.stage?(kind) && "stage_publish") || nil,
      template: own(Info.audit_template(kind)),
      ui_adapter: own(Info.audit_ui_adapter(kind))
    )
    |> listed(Enum.map(findings, &offered(&1, editor, actor, socket.assigns[:asks?])), parts)
    |> insighted(kind, actor)
  end

  defp own({:ok, module}), do: module
  defp own(:error), do: nil

  defp listed(socket, findings, parts) do
    summary =
      findings
      |> AuditFinding.rows(parts)
      |> AuditFinding.summary(socket.assigns.groups)

    assign(socket, panel_findings: findings, parts: parts, summary: summary)
  end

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

  defp in_context(%{assigns: assigns} = socket) do
    live = live(assigns[:stage])

    assign(socket, :context, %{
      findings: assigns.panel_findings,
      parts: assigns.parts,
      groups: assigns.groups,
      summary: assigns.summary,
      heading: assigns[:heading],
      note: assigns[:refusal] || assigns[:note],
      rerun_event: assigns[:rerun_event],
      publish_event: (live == nil && assigns[:refusal] == nil && assigns[:publish_event]) || nil,
      live: live,
      may_publish?: assigns[:may_publish?] != false,
      selection: assigns[:selection],
      refused: assigns.refused
    })
  end

  defp live(%{state: :live, label: label}) when is_binary(label), do: label
  defp live(_stage), do: nil

  defp note(true, _locked), do: nil
  defp note(false, locked) when is_binary(locked), do: locked
  defp note(false, _locked), do: KindPublish.not_yours()

  defp offered(finding, editor, actor, asks?) do
    fixed = with_plugin_fixes(finding, editor, actor)

    case asks? and fixable?(fixed) do
      true -> Map.put(fixed, :fixes, [KindAudit.assistant_fix()])
      _own_fix_or_none -> fixed
    end
  end

  # A note asks nothing of anyone, and what passed needs no fix.
  defp fixable?(finding) do
    finding[:rule] != nil and finding[:fixes] in [nil, []] and
      AuditFinding.normalize(finding).level in [:error, :warning]
  end

  defp with_plugin_fixes(%{rule: rule} = finding, editor, actor) when not is_nil(rule) do
    added =
      for plugin <- KindAudit.fixes(editor, actor, to_string(rule)),
          do: %{fix: plugin.key, label: Gettext.gettext(MishkaCmsCore.Gettext, plugin.label)}

    Map.put(finding, :fixes, (finding[:fixes] || []) ++ added)
  end

  defp with_plugin_fixes(finding, _editor, _actor), do: finding

  defp told(editor, findings) do
    counts = Enum.frequencies_by(findings, &AuditFinding.normalize(&1).level)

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
  def render(assigns) do
    ~H"""
    <div class="flex min-h-0 flex-1 flex-col">
      <.live_component
        module={MishkaGervaz.Table.Web.Live}
        id={@panel_id}
        resource={AuditFinding}
        current_user={@current_user}
        template={@template}
        ui_adapter={@ui_adapter}
        url_state={%{path_params: @context}}
      >
        <:before_table :for={insight <- @insights}>
          <.insight insight={insight} assigns_for={@insight_assigns} />
        </:before_table>
      </.live_component>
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
end
