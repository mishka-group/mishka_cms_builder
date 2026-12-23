# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindTree do
  @moduledoc """
  The Layers tab of an editor kind's left panel: the document as a tree, drawn from the rows the
  canvas answers (`MishkaCmsBuilderWeb.Canvas.tree/1`), shown when the kind's
  `MishkaCmsCore.Builder.Kind.Info.tree?/1` holds.

  A row is pressed to choose its part (`tree_select` `{type, id}`), double-pressed (or F2) to
  rename it (`tree_rename` `{type, id, value}`: Enter keeps, Escape leaves), folded (`tree_toggle`
  `{id}`), dragged to move it (`tree_drop` `{type, id, parent, index}`: a step before or after
  another, or into a group; a group into another, with a drop line) and right-pressed for the
  canvas's menu (`ctx` `{action, type, id}`), and its trash button, shown under the pointer and
  on the chosen row, removes it (`ctx` `remove`). The box above the rows filters them
  (`tree_filter` `{value}`; ⌘F puts the cursor in it): a row shows when its name, or a node's
  type, matches, with the groups it sits in, and a matching row is marked on its left edge. The
  two buttons beside the box fold and unfold every group (`tree_fold_all` `{fold}`). A pipe's row
  shows an arrow and the pipe's target in the colour of the pipe's tone, lined up with the steps'
  names; a colour of its own (`#rrggbb`) is the arrow's, and its words take it mixed with the
  text's ink. When the module of the kind's `edge_label_component` answers `rule_text/2` (the edge and
  its siblings, the edges that leave the same container in their list order, as the canvas's
  label gets them) or `rule_text/1` (the edge), with the rule its words leave out or `nil`, the
  rule shows under them, cut to the row, so a named pipe
  still says when a run takes it. The focused row answers the arrow keys (Up and Down move, Left folds, Right unfolds), Enter
  (choose), F2 (rename) and Delete (remove), and Alt+Up and Alt+Down move a step past the row above
  or below it, out of its group at the group's ends (the same `tree_drop` a drag sends). A row shows a dot for what is wrong with its part
  (`findings`, the kind's problems) and for its run state (the row's `dots`). A node's row that
  carries its node (`item`) is drawn with the kind's `graph` `node_component`, handed the node,
  `selected?: false`, the `overlay`, its `marks` and `tree?: true`, the same face its card has,
  so steps that share a name are told apart by their type's icon; with `tree?` the face leaves out
  what the row draws itself, such as a run dot beside the row's own. The row draws the selection itself, full width
  and rounded as the page editor's Layers row does, so the face's own margins and tint are left
  out. A node component is drawn twice on the page (the card and the row), so it sets no DOM `id`.

  The pointer, the keys and the renaming field are the graph canvas's hook (`PbGraph`, which
  listens on the page for `[data-tree-row]`), so a drag in the tree and a drag on the canvas are
  the same hand. `MishkaCmsBuilderWeb.Live.KindHost` answers each event, the canvas the ones that
  change the document.

  Tab reaches the chosen row, else the first, and a row's problem dot shows the worst level
  pinned to its part.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.Graph.Op
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsBuilderWeb.Live.Shell
  alias MishkaCmsCore.Builder.Kind.Info

  attr(:id, :string, default: "pb-kind-tree")
  attr(:rows, :list, required: true, doc: "the canvas's `tree/1` rows, in the order drawn")
  attr(:selection, :any, default: nil, doc: "what is chosen, `{type, id}` or `nil`")
  attr(:filter, :string, default: "", doc: "the words the rows are filtered by")
  attr(:collapsed, :list, default: [], doc: "the ids of the folded rows")

  attr(:actions, :list,
    default: [],
    doc: "the right-press menu's items, `KindParts.context_actions/2`"
  )

  attr(:editable?, :boolean, default: true, doc: "`false` for a watcher: rows are chosen only")

  attr(:fixed, :list,
    default: [],
    doc: "the ids of the rows the kind keeps where they are (`Canvas.fixed/2`): never dragged"
  )

  attr(:kind, :atom,
    default: nil,
    doc: "the `MishkaCmsCore.Builder.Kind`, for its node component"
  )

  attr(:overlay, :map, default: %{}, doc: "the live state the kind draws over its nodes")
  attr(:library?, :boolean, default: false, doc: "whether the kind has a Library to add from")

  attr(:marks, :map,
    default: %{},
    doc: "the kind's `marks/2` by part id, a node's handed to its face as `marks`"
  )

  attr(:findings, :list,
    default: [],
    doc: "the kind's problems, each pinned to its `node` or `edge`, drawn as a dot on its row"
  )

  @doc "The tree: its filter box and its rows."
  def tree(assigns) do
    assigns =
      assign(assigns,
        shown: shown(assigns.rows, assigns.filter, assigns.collapsed),
        flagged: flagged(assigns.findings),
        node_component: node_component(assigns.kind),
        rule_text: rule_text(assigns.kind),
        hits: hits(assigns.rows, assigns.filter),
        tones: tones(assigns.kind),
        focus: focus_id(assigns.rows, assigns.selection)
      )

    ~H"""
    <div
      id={@id}
      data-graph-tree
      data-editable={to_string(@editable?)}
      class="flex min-h-0 flex-1 flex-col"
    >
      <form
        id={"#{@id}-filter"}
        phx-change="tree_filter"
        phx-submit="tree_filter"
        class="flex flex-none items-center gap-1 px-3.5 pt-3"
      >
        <input
          type="search"
          name="value"
          value={@filter}
          data-tree-filter
          data-kind-find
          data-testid="kind-tree-filter"
          phx-debounce="80"
          aria-label={gettext("Find a step or a group")}
          placeholder={gettext("Find…")}
          autocomplete="off"
          class="h-8 w-full min-w-0 flex-1 rounded-[9px] border border-(--pb-border) bg-(--pb-subtle) px-2.5 text-[12px] outline-none focus:border-(--pb-focus-glow)"
        />
        <button
          :for={{fold, label, path} <- folds()}
          type="button"
          id={"#{@id}-#{fold}"}
          phx-click="tree_fold_all"
          phx-value-fold={fold}
          title={label}
          aria-label={label}
          class="grid size-8 flex-none place-items-center rounded-[9px] text-(--pb-text-muted) hover:bg-(--pb-fill) hover:text-(--pb-focus)"
        >
          <svg width="13" height="13" viewBox="0 0 24 24" fill="none" aria-hidden="true">
            <path d={path} stroke="currentColor" stroke-width="2" stroke-linecap="round" />
          </svg>
        </button>
      </form>
      <Panels.empty_card
        :if={@rows == []}
        id={"#{@id}-empty"}
        words={Op.words(@kind)}
        library?={@library?}
        editable?={@editable?}
        class="mx-3.5 mt-3"
      />
      <p
        :if={@shown == [] and @rows != []}
        class="px-3.5 py-6 text-center text-[12px] font-medium text-(--pb-text-muted)"
      >
        {gettext("Nothing matches.")}
      </p>
      <div
        role="tree"
        aria-label={gettext("Layers")}
        data-pb-island
        class={["min-h-0 flex-1 overflow-y-auto px-2 py-2", Shell.island()]}
      >
        <div
          :for={row <- @shown}
          id={"#{@id}-#{row.type}-#{row.id}"}
          role="treeitem"
          data-testid="kind-tree-row"
          data-tree-row={row.id}
          data-tree-type={row.type}
          data-tree-label={row.label}
          data-tree-parent={row.parent}
          data-tree-depth={row.depth}
          data-tree-fixed={row.id in @fixed && "true"}
          data-tree-hit={MapSet.member?(@hits, row.id) && "true"}
          aria-level={row.depth + 1}
          aria-selected={to_string(selected?(@selection, row))}
          aria-expanded={row.children? && to_string(row.id not in @collapsed)}
          tabindex={(row.id == @focus && "0") || "-1"}
          class={[
            "group/row relative flex min-h-[30px] select-none items-center gap-1 rounded-[9px] border py-[3px] pr-[9px] text-[12px] outline-none data-[tree-hit]:shadow-[inset_3px_0_0_var(--pb-warning-hit)] focus-visible:ring-2 focus-visible:ring-(--pb-focus-glow) data-[tree-lifted]:opacity-40 data-[tree-into]:bg-(--pb-focus-soft) data-[tree-into]:ring-2 data-[tree-into]:ring-(--pb-focus-glow) data-[chosen]:bg-(--pb-focus-soft)",
            (selected?(@selection, row) &&
               "border-(--pb-focus-line) bg-(--pb-focus-soft) text-(--pb-focus)") ||
              "border-transparent text-(--pb-text-2) hover:bg-(--pb-hover)"
          ]}
          style={"padding-left:#{6 + row.depth * 14}px"}
        >
          <button
            :if={row.children?}
            type="button"
            tabindex="-1"
            data-tree-toggle
            phx-click="tree_toggle"
            phx-value-id={row.id}
            aria-label={(row.id in @collapsed && gettext("Unfold")) || gettext("Fold")}
            class="grid size-4 flex-none place-items-center text-(--pb-text-faint-2) hover:text-(--pb-text-2)"
          >
            <svg
              width="10"
              height="10"
              viewBox="0 0 10 10"
              aria-hidden="true"
              class={["transition-transform", row.id not in @collapsed && "rotate-90"]}
            >
              <path d="M3 1.5 L7 5 L3 8.5" fill="none" stroke="currentColor" stroke-width="1.6" />
            </svg>
          </button>
          <span :if={!row.children?} class="size-4 flex-none" />
          <button
            type="button"
            tabindex="-1"
            data-tree-pick
            phx-click="tree_select"
            phx-value-type={row.type}
            phx-value-id={row.id}
            class={[
              "min-w-0 flex-1 truncate text-left [&>*]:mx-0!",
              row.type == :container && "font-bold",
              row.type == :node && "font-medium",
              row.type == :edge && "text-(--pb-text-muted)"
            ]}
          >
            <.node_face
              :if={@node_component && row.type == :node && row[:item]}
              component={@node_component}
              node={row.item}
              selected?={false}
              overlay={@overlay}
              marks={Map.get(@marks, row.id, [])}
              tree?={true}
            />
            <span
              :if={row.type == :edge}
              data-tree-pipe={row[:tone] || "plain"}
              class="flex min-w-0 items-center gap-[9px]"
              style={"color:#{edge_ink(@tones, row[:tone])}"}
            >
              <span class="grid size-7 flex-none place-items-center" style={arrow_colour(row[:tone])}>
                <Panels.icon name={:arrow_right} size={13} />
              </span>
              <span class="flex min-w-0 flex-col">
                <span class="truncate text-[11.5px] font-semibold">{edge_text(row.label)}</span>
                <span
                  :for={rule <- List.wrap(edge_rule(@rule_text, row))}
                  data-tree-rule
                  class="truncate font-['JetBrains_Mono',monospace] text-[10.5px] font-medium text-(--pb-text-muted)"
                >
                  {rule}
                </span>
              </span>
            </span>
            <span :if={!(@node_component && row[:item]) && row.type != :edge}>{row.label}</span>
          </button>
          <span
            :for={dot <- dots(row, @flagged)}
            data-testid="kind-tree-dot"
            data-dot={dot}
            title={dot_title(dot)}
            class={["size-2 flex-none rounded-full", dot_colour(dot)]}
          />
          <button
            :if={@editable? && row.id not in @fixed}
            type="button"
            tabindex="-1"
            data-tree-remove
            phx-click="ctx"
            phx-value-action="remove"
            phx-value-type={row.type}
            phx-value-id={row.id}
            title={gettext("Remove")}
            aria-label={gettext("Remove {$name}", name: row.label)}
            class={[
              "size-5 flex-none place-items-center rounded-[6px] text-(--pb-text-faint) hover:bg-(--pb-danger-soft-3) hover:text-(--pb-danger-5)",
              "group-hover/row:grid group-focus-within/row:grid",
              (selected?(@selection, row) && "grid") || "hidden"
            ]}
          >
            <Panels.icon name={:trash} size={12} />
          </button>
        </div>
      </div>
    </div>
    """
  end

  defp node_face(%{component: {module, function}} = assigns),
    do: apply(module, function, [Map.delete(assigns, :component)])

  defp folds,
    do: [
      {"fold", gettext("Fold every group"), "M7 9l5-5 5 5M7 15l5 5 5-5"},
      {"unfold", gettext("Unfold every group"), "M7 4l5 5 5-5M7 20l5-5 5 5"}
    ]

  defp tones(nil), do: %{}
  defp tones(kind), do: Info.edge_tones(kind)

  # A pipe of a colour of its own writes its words in that colour mixed with the text's ink, so a
  # pale colour still reads on the panel; a named tone uses its own ink.
  defp edge_ink(tones, tone) do
    case MishkaCmsBuilder.Graph.Edge.hex?(tone) do
      true -> "color-mix(in oklab, #{tone} 70%, var(--pb-text))"
      false -> (tones[tone] || tones[:plain] || %{ink: "var(--pb-text-muted)"}).ink
    end
  end

  # A pipe of a colour of its own shows it, unmixed, on its arrow.
  defp arrow_colour(tone) do
    case MishkaCmsBuilder.Graph.Edge.hex?(tone) do
      true -> "color:#{tone}"
      false -> nil
    end
  end

  defp edge_text("→ " <> text), do: text
  defp edge_text(text), do: text

  # The kind's own words for a pipe's rule, when the module of its edge label says them.
  defp rule_text(nil), do: nil

  defp rule_text(kind) do
    with {:ok, {module, _function}} <- Info.graph_edge_label_component(kind),
         true <- Code.ensure_loaded?(module) do
      rule_with(module, function_exported?(module, :rule_text, 2))
    else
      _none -> nil
    end
  end

  defp rule_with(module, true), do: &module.rule_text/2

  defp rule_with(module, false) do
    case function_exported?(module, :rule_text, 1) do
      true -> fn edge, _siblings -> module.rule_text(edge) end
      false -> nil
    end
  end

  defp edge_rule(nil, _row), do: nil
  defp edge_rule(rule_text, %{item: edge} = row), do: rule_text.(edge, row[:siblings] || [edge])
  defp edge_rule(_rule_text, _row), do: nil

  defp node_component(nil), do: nil

  defp node_component(kind) do
    case Info.graph_node_component(kind) do
      {:ok, component} -> component
      _none -> nil
    end
  end

  defp shown(rows, filter, collapsed) do
    rows
    |> matching(String.trim(filter || ""))
    |> unfolded(MapSet.new(collapsed))
  end

  defp matching(rows, ""), do: rows

  defp matching(rows, filter) do
    needle = String.downcase(filter)
    parents = Map.new(rows, &{&1.id, &1.parent})

    hits = for row <- rows, hit?(row, needle), do: row.id

    kept = Enum.reduce(hits, MapSet.new(), &with_parents(&1, parents, &2))
    Enum.filter(rows, &MapSet.member?(kept, &1.id))
  end

  defp hits(rows, filter) do
    case String.trim(filter || "") do
      "" -> MapSet.new()
      words -> MapSet.new(for row <- rows, hit?(row, String.downcase(words)), do: row.id)
    end
  end

  # A row matches by its name, and a node's row by its type too, the kind its face shows.
  defp hit?(row, needle) do
    [row.label, get_in(row, [:item, Access.key(:type)])]
    |> Enum.any?(&(is_binary(&1) and String.contains?(String.downcase(&1), needle)))
  end

  defp with_parents(nil, _parents, kept), do: kept

  defp with_parents(id, parents, kept) do
    case MapSet.member?(kept, id) do
      true -> kept
      false -> with_parents(Map.get(parents, id), parents, MapSet.put(kept, id))
    end
  end

  defp unfolded(rows, collapsed) do
    {kept, _hiding} =
      Enum.reduce(rows, {[], nil}, fn row, {kept, hiding} ->
        cond do
          is_integer(hiding) and row.depth > hiding -> {kept, hiding}
          MapSet.member?(collapsed, row.id) -> {[row | kept], row.depth}
          true -> {[row | kept], nil}
        end
      end)

    Enum.reverse(kept)
  end

  defp selected?({type, id}, %{type: type, id: id}), do: true
  defp selected?(_selection, _row), do: false

  defp focus_id(rows, {_type, id}) do
    case Enum.any?(rows, &(&1.id == id)) do
      true -> id
      false -> focus_id(rows, nil)
    end
  end

  defp focus_id([%{id: id} | _rest], nil), do: id
  defp focus_id(_rows, _selection), do: nil

  defp flagged(findings) do
    Enum.reduce(findings, %{}, fn finding, acc ->
      level = Map.get(finding, :level, :warning)

      case finding[:node] || finding[:edge] do
        id when is_binary(id) -> Map.update(acc, id, level, &worst(&1, level))
        _none -> acc
      end
    end)
  end

  defp worst(:error, _level), do: :error
  defp worst(_level, level), do: level

  defp dots(row, flagged), do: Enum.uniq(List.wrap(flagged[row.id]) ++ (row.dots || []))

  defp dot_colour(:error), do: "bg-(--pb-danger-4)"
  defp dot_colour(:warning), do: "bg-(--pb-warning-solid)"
  defp dot_colour(:running), do: "bg-(--pb-focus) animate-pulse"
  defp dot_colour(:waiting), do: "bg-(--pb-warning-solid)"
  defp dot_colour(:done), do: "bg-(--pb-success-dot)"
  defp dot_colour(:failed), do: "bg-(--pb-danger-4)"
  defp dot_colour(_dot), do: "bg-(--pb-text-faint-2)"

  defp dot_title(:error), do: gettext("Something here must be fixed")
  defp dot_title(:warning), do: gettext("Something here could be better")
  defp dot_title(:running), do: gettext("Running")
  defp dot_title(:waiting), do: gettext("Waiting")
  defp dot_title(:done), do: gettext("Done")
  defp dot_title(:failed), do: gettext("Failed")
  defp dot_title(dot), do: to_string(dot)
end
