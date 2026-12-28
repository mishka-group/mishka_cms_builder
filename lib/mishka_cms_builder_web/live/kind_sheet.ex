# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindSheet do
  @moduledoc """
  The History sheet of an editor kind: its History tab (the session's undo steps, newest first,
  each with "Go back to here"; the row the document stands at is marked "Now", and the rows above
  it, undone, are drawn faded because a redo brings them back) and the tabs `builder:sheet:tabs` plugins add, such as a kind's
  named drafts and versions (`MishkaCmsBuilderWeb.Live.KindParts.sheet_tabs/2`). It is the page
  editor's sheet (`MishkaCmsBuilderWeb.Live.Panels.sheet/1`): the same side panel over a dimmed
  page, the same header, the same tab strip.

  `open_sheet` `{tab, entry}` opens it on a tab, with the step `entry` marked when it names one,
  `close_sheet` closes it and `history_go` `{index}` moves the document to a step of the History
  tab; `MishkaCmsBuilderWeb.Live.KindHost` answers each. A plugin's tab is its descriptor's `render`: a LiveComponent, handed `ctx`, `document`,
  `kind`, `editable?`, `session` and `current_user`, or a `{module, function}` component handed
  the same.

  A tab that keeps the kind's named drafts says so with `config: %{drafts: true}`; its `run`
  saves one (`MishkaCmsBuilderWeb.Live.KindPublish`). A row of such a tab, or of a versions tab,
  opens a snapshot with the host's events, its `ref` a string the kind's `snapshot/2` gets back
  as `{:draft, id}`, `{:version, id}` or `:live` (`MishkaCmsBuilderWeb.Live.KindHost.snapshot_ref/1`):

      <button phx-click="snapshot_look" phx-value-ref={"version:" <> version.id}>Look at it</button>
      <button phx-click="snapshot_use" phx-value-ref={"draft:" <> draft.id}>Open</button>

  `shortcuts/1` is the sheet of keys `?` opens.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.Presence
  alias MishkaCmsBuilderWeb.Live.KindParts
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsBuilderWeb.Live.Shell
  alias MishkaCmsCore.Builder.Descriptor
  alias MishkaCmsCore.Localized
  alias MishkaCmsCoreWeb.Live.Admin.Windows
  alias Phoenix.LiveView.JS

  attr(:id, :string, default: "pb-kind-sheet")
  attr(:tab, :string, default: nil, doc: "the open tab's key, `nil` while the sheet is closed")
  attr(:tabs, :list, required: true, doc: "`KindParts.sheet_tabs/2`, History first")

  attr(:entries, :list,
    default: [],
    doc: "the History tab's rows, `MishkaCmsBuilder.DocumentSession.entries/1`, newest first"
  )

  attr(:marked, :string,
    default: nil,
    doc: "the id of the step the History tab was opened on: marked, focused and scrolled to"
  )

  attr(:ctx, :map, required: true, doc: "the kind's ctx (`MishkaCmsCore.Builder.Kind.Document`)")
  attr(:document, :map, default: %{}, doc: "the document as plain maps")
  attr(:kind, :atom, required: true)
  attr(:editable?, :boolean, default: true, doc: "`false` for a watcher: nothing can be changed")
  attr(:session, :any, default: nil, doc: "the open session, for a plugin's tab")
  attr(:current_user, :any, default: nil, doc: "who looks, for a plugin's tab")

  attr(:zone, :string,
    default: nil,
    doc: "the time zone the times are in; `nil` puts them in the reader's own clock"
  )

  @doc "The sheet, open on `tab`; nothing while `tab` is `nil` or names no tab."
  def sheet(assigns) do
    assigns = assign(assigns, :open, Enum.find(assigns.tabs, &(&1.key == assigns.tab)))

    ~H"""
    <div
      :if={@open}
      id={@id}
      data-role="pb-sheet"
      data-pb-modal
      class="fixed inset-0 z-[80] flex justify-end bg-(--pb-scrim)/30"
      phx-mounted={Panels.overlay_in("##{@id} > section")}
      phx-remove={Panels.overlay_out("##{@id} > section")}
      phx-window-keydown={close_sheet(@id)}
      phx-key="Escape"
    >
      <section
        phx-click-away={Shell.close_outside("##{@id} > section", "close_sheet")}
        data-close={JS.push("close_sheet")}
        class={[
          "flex h-full w-[440px] max-w-[94vw] flex-col border-l border-(--pb-border-strong) bg-(--pb-float) shadow-[-18px_0_50px_rgba(20,18,26,.18)]",
          Shell.full_bleed(:box)
        ]}
      >
        <header class="flex flex-none items-center gap-3 border-b border-(--pb-divider) px-[18px] py-4">
          <h2 class="flex-1 font-['Space_Grotesk'] text-[14px] font-bold text-(--pb-ink)">
            {gettext("History and versions")}
          </h2>
          <button
            type="button"
            id={"#{@id}-close"}
            phx-click={close_sheet(@id)}
            title={gettext("Close")}
            aria-label={gettext("Close")}
            class="grid size-[30px] flex-none place-items-center rounded-[9px] text-(--pb-text-muted) hover:bg-(--pb-hover) hover:text-(--pb-text) focus-visible:outline-2 focus-visible:outline-(--pb-focus)"
          >
            <Panels.icon name={:close} size={18} />
          </button>
        </header>
        <div class="min-h-0 flex-1 overflow-y-auto px-[18px] pb-[18px] pt-3.5 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
          <div
            :if={length(@tabs) > 1}
            role="tablist"
            class="mb-3.5 flex gap-1 rounded-[9px] bg-(--pb-fill) p-[3px]"
          >
            <button
              :for={tab <- @tabs}
              type="button"
              role="tab"
              id={"#{@id}-tab-#{tab.key}"}
              aria-selected={to_string(tab.key == @tab)}
              phx-click="open_sheet"
              phx-value-tab={tab.key}
              class={[
                "h-7 min-w-0 flex-1 truncate rounded-[7px] px-2 font-['Space_Grotesk'] text-[11.5px] font-bold focus-visible:outline-2 focus-visible:outline-(--pb-focus)",
                (tab.key == @tab &&
                   "bg-(--pb-float) text-(--pb-text) shadow-[0_1px_2px_rgba(30,28,24,.1)]") ||
                  "text-(--pb-text-muted) hover:text-(--pb-text)"
              ]}
            >
              {tab_label(tab)}
            </button>
          </div>
          <.history
            :if={@open.render == nil}
            id={@id}
            entries={@entries}
            marked={@marked}
            editable?={@editable?}
            ctx={@ctx}
            zone={@zone}
          />
          <.plugin_tab
            :if={@open.render != nil}
            tab={@open}
            ctx={@ctx}
            document={@document}
            kind={@kind}
            editable?={@editable?}
            session={@session}
            current_user={@current_user}
          />
        </div>
      </section>
    </div>
    """
  end

  # A field still waiting its `phx-debounce` is sent first, so the page knows it would be lost.
  defp close_sheet(id), do: id |> Windows.send_typing() |> JS.push("close_sheet")

  attr(:id, :string, required: true)
  attr(:clock, :any, required: true, doc: "`MishkaCmsBuilderWeb.Live.KindParts.clock/2`")

  defp moment(%{clock: {:reader, at}} = assigns) do
    assigns = assign(assigns, :at, at)

    ~H"""
    <time
      id={@id}
      phx-hook="PbLocalTime"
      datetime={DateTime.to_iso8601(@at)}
      data-utc={Localized.time(@at, :Hms)}
    >{Localized.time(@at, :Hms)}</time>
    """
  end

  defp moment(%{clock: {:zone, at}} = assigns) do
    assigns = assign(assigns, :at, at)

    ~H"""
    <time id={@id} datetime={DateTime.to_iso8601(@at)}>{Localized.time(@at, :Hms)}</time>
    """
  end

  defp tab_label(%{key: "history"}), do: gettext("History")

  defp tab_label(%{label: label}) when is_binary(label),
    do: Gettext.gettext(MishkaCmsCore.Gettext, label)

  defp tab_label(%{key: key}), do: key

  attr(:id, :string, required: true)
  attr(:entries, :list, required: true)
  attr(:marked, :string, required: true)
  attr(:editable?, :boolean, required: true)
  attr(:ctx, :map, required: true)
  attr(:zone, :string, required: true)

  defp history(assigns) do
    ~H"""
    <p class="-mt-1 mb-3 text-[11px] font-medium leading-[1.5] text-(--pb-text-muted)">
      {gettext(
        "Every change made since the editor opened. Going back keeps the later ones: Redo brings them again, until you make a new change."
      )}
    </p>
    <p
      :if={@entries == []}
      id={"#{@id}-history-empty"}
      class="py-8 text-center text-[12px] font-medium text-(--pb-text-faint)"
    >
      {gettext("No changes yet. Each change you make shows here.")}
    </p>
    <ol :if={@entries != []} id={"#{@id}-history"} class="flex flex-col gap-1.5">
      <li
        :for={entry <- @entries}
        id={"#{@id}-history-#{entry.index || "note-#{entry[:id]}"}"}
        data-testid="kind-history-row"
        data-index={entry.index}
        data-note={entry.index == nil}
        data-current={to_string(entry.current?)}
        data-undone={to_string(entry.undone?)}
        data-marked={marked?(entry, @marked)}
        tabindex={marked?(entry, @marked) && "-1"}
        phx-mounted={marked?(entry, @marked) && JS.focus()}
        class={[
          "group flex items-start gap-2.5 rounded-[10px] border px-3 py-2.5",
          (entry.current? && "border-(--pb-focus-line-3) bg-(--pb-focus-soft-3)") ||
            "border-(--pb-divider) bg-(--pb-float)",
          entry.undone? && "opacity-60",
          marked?(entry, @marked) &&
            "outline-2 outline-offset-1 outline-(--pb-focus) focus:outline-2"
        ]}
      >
        <span class={[
          "mt-0.5 grid size-[22px] flex-none place-items-center rounded-[7px] font-['Space_Grotesk'] text-[10px] font-bold",
          (entry.current? && "bg-(--pb-focus) text-(--pb-on-signal)") ||
            "bg-(--pb-fill) text-(--pb-text-muted)"
        ]}>
          {entry.index || "·"}
        </span>
        <span class="min-w-0 flex-1">
          <span class="block truncate text-[12.5px] font-semibold text-(--pb-text)">
            {sentence(entry)}
          </span>
          <span class="mt-0.5 block truncate text-[10.5px] font-medium text-(--pb-text-muted-2)">
            {who(entry, @ctx)} ·
            <.moment
              id={"#{@id}-history-#{entry.index || "note-#{entry[:id]}"}-at"}
              clock={KindParts.clock(entry.at, @zone)}
            />
            <span :if={entry.undone?}>· {gettext("undone")}</span>
          </span>
        </span>
        <span
          :if={entry.current?}
          class="flex-none rounded-full bg-(--pb-focus) px-2 py-0.5 text-[9.5px] font-bold uppercase tracking-[0.08em] text-(--pb-on-signal)"
        >
          {gettext("Now")}
        </span>
        <button
          :if={not entry.current? and entry.index != nil and @editable?}
          type="button"
          id={"#{@id}-go-#{entry.index}"}
          phx-click="history_go"
          phx-value-index={entry.index}
          class="h-[24px] flex-none rounded-[7px] border border-(--pb-border-strong) bg-(--pb-float) px-2 text-[10.5px] font-bold text-(--pb-text-2) opacity-0 hover:bg-(--pb-hover) focus-visible:opacity-100 focus-visible:outline-2 focus-visible:outline-(--pb-focus) group-hover:opacity-100"
        >
          {gettext("Go back to here")}
        </button>
      </li>
      <li :if={@editable?} class="pt-1">
        <button
          type="button"
          id={"#{@id}-go-0"}
          phx-click="history_go"
          phx-value-index="0"
          class="text-[10.5px] font-bold text-(--pb-text-muted) underline-offset-2 hover:text-(--pb-text) hover:underline"
        >
          {gettext("Go back to how it was when the editor opened")}
        </button>
      </li>
    </ol>
    """
  end

  defp marked?(%{id: id}, marked), do: is_binary(marked) and id == marked

  defp sentence(%{label: label, target: target}) when is_binary(target) and target != "",
    do: gettext("{$change} · {$part}", change: label, part: target)

  defp sentence(%{label: label}), do: label

  defp who(%{assistant: assistant, actor_id: id}, %{actor: %{id: id}}) when is_binary(assistant),
    do: gettext("Assistant, asked by you")

  defp who(%{assistant: assistant, asked_by: person}, %{actor: reader}) when is_binary(assistant),
    do: gettext("Assistant, asked by {$person}", person: Presence.name(person, reader))

  defp who(%{agent: agent, actor_id: id}, %{actor: %{id: id}}) when is_binary(agent),
    do: gettext("{$agent}, as you", agent: agent)

  defp who(%{agent: agent}, _ctx) when is_binary(agent), do: agent
  defp who(%{actor_id: id}, %{actor: %{id: id}}), do: gettext("You")
  defp who(_entry, _ctx), do: gettext("Someone else")

  attr(:tab, :map, required: true)
  attr(:ctx, :map, required: true)
  attr(:document, :map, required: true)
  attr(:kind, :atom, required: true)
  attr(:editable?, :boolean, required: true)
  attr(:session, :any, required: true)
  attr(:current_user, :any, required: true)

  defp plugin_tab(%{tab: %{render: module}} = assigns) when is_atom(module) do
    ~H"""
    <.live_component
      module={@tab.render}
      id={"pb-kind-sheet-body-#{@tab.key}"}
      ctx={@ctx}
      document={@document}
      kind={@kind}
      editable?={@editable?}
      session={@session}
      current_user={@current_user}
    />
    """
  end

  defp plugin_tab(%{tab: tab} = assigns), do: Descriptor.render(tab, assigns)

  attr(:id, :string, default: "pb-kind-shortcuts")
  attr(:open?, :boolean, default: false)

  attr(:commands, :list,
    default: [],
    doc: "the kind's ⌘K commands; each one with a `shortcut` is listed"
  )

  @doc """
  The sheet of keys, opened with `?`: the editor's own keys, then every ⌘K command of the kind's
  that names a `shortcut`.
  """
  def shortcuts(assigns) do
    assigns = assign(assigns, :groups, shortcut_groups(assigns.commands))

    ~H"""
    <div
      :if={@open?}
      id={@id}
      data-pb-modal
      role="dialog"
      aria-modal="true"
      aria-labelledby={"#{@id}-title"}
      class={[
        "fixed inset-0 z-[95] flex items-start justify-center bg-(--pb-scrim)/[.44] px-5 pt-[9vh]",
        Shell.full_bleed(:shade)
      ]}
      phx-mounted={Panels.modal_in("##{@id} > div")}
      phx-remove={Panels.modal_out("##{@id} > div")}
      phx-window-keydown="close_shortcuts"
      phx-key="Escape"
    >
      <div
        phx-click-away="close_shortcuts"
        class={[
          "flex max-h-[78vh] w-full max-w-[600px] flex-col overflow-hidden rounded-[16px] bg-(--pb-float) shadow-[0_30px_80px_rgba(20,18,26,.42)]",
          Shell.full_bleed(:box)
        ]}
      >
        <header class="flex flex-none items-center gap-3 border-b border-(--pb-divider) px-5 py-3.5">
          <h2
            id={"#{@id}-title"}
            class="flex-1 font-['Space_Grotesk'] text-[14px] font-bold text-(--pb-ink)"
          >
            {gettext("Keyboard shortcuts")}
          </h2>
          <button
            type="button"
            phx-click="close_shortcuts"
            title={gettext("Close")}
            aria-label={gettext("Close")}
            class="grid size-[30px] place-items-center rounded-[9px] text-(--pb-text-muted) hover:bg-(--pb-hover)"
          >
            <Panels.icon name={:close} size={18} />
          </button>
        </header>
        <div class="grid min-h-0 flex-1 grid-cols-2 gap-x-6 gap-y-4 overflow-y-auto px-5 py-4 max-[620px]:grid-cols-1">
          <section :for={{title, keys} <- @groups}>
            <h3 class="mb-1.5 text-[9.5px] font-bold uppercase tracking-[0.11em] text-(--pb-text-muted)">
              {title}
            </h3>
            <dl class="flex flex-col">
              <div
                :for={{label, key} <- keys}
                data-testid="kind-shortcut"
                class="flex items-center justify-between gap-3 border-b border-(--pb-divider-2) py-1.5 last:border-0"
              >
                <dt class="min-w-0 truncate text-[12px] font-medium text-(--pb-text-2)">{label}</dt>
                <dd class="flex-none">
                  <kbd class="rounded-[6px] border border-(--pb-border-strong) bg-(--pb-hover) px-1.5 py-0.5 font-['Space_Grotesk'] text-[10.5px] font-bold text-(--pb-text-2)">
                    {key}
                  </kbd>
                </dd>
              </div>
            </dl>
          </section>
        </div>
      </div>
    </div>
    """
  end

  defp shortcut_groups(commands) do
    own = [
      {gettext("Editing"),
       [
         {gettext("Undo"), "⌘Z"},
         {gettext("Redo"), "⇧⌘Z"},
         {gettext("Copy"), "⌘C"},
         {gettext("Cut"), "⌘X"},
         {gettext("Paste"), "⌘V"},
         {gettext("Duplicate"), "⌘D"},
         {gettext("Choose everything"), "⌘A"},
         {gettext("Remove what is chosen"), "Delete"}
       ]},
      {gettext("Groups and steps"),
       [
         {gettext("Group what is chosen"), "⌘G"},
         {gettext("Ungroup, its parts kept in place"), "⇧⌘G"},
         {gettext("Go into a group"), "↵"},
         {gettext("Go to its group"), "⇧↵"},
         {gettext("Rename"), "F2"},
         {gettext("Move a group on the canvas"), "← ↑ → ↓"},
         {gettext("Move it further"), "⇧ ← ↑ → ↓"}
       ]},
      {gettext("The editor"),
       [
         {gettext("Save a named draft"), "⌘S"},
         {gettext("Command palette"), "⌘K"},
         {gettext("Code of what is chosen"), "⌘/"},
         {gettext("Preview"), "⌘P"},
         {gettext("Find a part"), "⌘F"},
         {gettext("Fit everything in view"), "⇧1"},
         {gettext("Close, or stop"), "Esc"},
         {gettext("These shortcuts"), "?"}
       ]}
    ]

    theirs =
      for %{shortcut: key, label: label} <- commands, is_binary(key) and key != "" do
        {Gettext.gettext(MishkaCmsCore.Gettext, label || key), key}
      end

    case theirs do
      [] -> own
      _some -> own ++ [{gettext("Commands"), theirs}]
    end
  end
end
