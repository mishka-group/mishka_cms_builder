# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindAssistant do
  @moduledoc """
  The Assistant tab of an editor kind's right rail while no assistant is connected: an honest
  empty state, with no sample chat, no input and no Send.

  The builder seeds the tab (key `assistant`) for every kind, and the page editor draws the same
  body while no AI backend is connected (`kind` then `nil`). A plugin that hands a `:rail_tab`
  descriptor with the key `assistant` on `builder:rails`, naming the kind in `editors`, replaces
  this body with its own LiveComponent, which applies its edits through
  `MishkaCmsBuilder.DocumentSession.apply_ops/4` so they are undo steps, and asks a model only
  past `builder:ai:before_ask`.

  On a page, a layout, an error page, a component and every kind's record, the tab also leads with
  the agents banner (`agents/1`): one slim row with the state and the switch that lets agents work
  on the document (`MishkaCmsBuilder.AgentAccess`), which opens, in the browser, onto who turned it
  on, the agents connected now and what packages add on `"builder:agent:connect"`
  (`MishkaCmsBuilderWeb.Live.PageAgents`). It stays above whatever body the tab has, the
  builder's or a plugin's, and keeps the rest of the tab for it.

  ## Test ids

  `pb-agents` (`data-state` `off`, `on` or `working`), `pb-agents-more` (the row, `aria-expanded`),
  `pb-agents-status`, `pb-agents-switch`, `pb-agents-details` (`hidden` while closed),
  `pb-agents-by`, `pb-agents-connected`, `pb-agents-connect` and `pb-agents-close`.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsCore.Builder.Kind.Info
  alias Phoenix.LiveView.JS

  attr(:card, :map,
    required: true,
    doc: "`%{on?, by, at, agents, entries}` (`MishkaCmsBuilderWeb.Live.PageAgents.assign_card/4`)"
  )

  attr(:current_user, :map, default: nil, doc: "who reads it")

  @doc """
  The agents banner: one slim row at the top of the Assistant tab, under the rail's tabs, with the
  agent icon, the state (`status/1`: off, on, or on with the agents here now) and the switch,
  which sends `toggle_agents`. Pressing the row opens the details under it and pressing it again
  closes them, in the browser (`Phoenix.LiveView.JS`), so nothing is sent: what agents do here,
  who turned them on and when, the agents connected now (each a `MishkaCmsBuilder.Presence` entry
  named "Claude Code, as Sam") and the entries other packages add, such as each agent's setup and
  the address it connects to. The details scroll on their own, so the chat under the banner keeps
  its room.
  """
  def agents(assigns) do
    assigns = assign(assigns, :count, length(assigns.card.agents))

    ~H"""
    <section
      id="pb-agents"
      aria-labelledby="pb-agents-title"
      data-state={state(@card, @count)}
      class="flex flex-none flex-col border-b border-(--pb-border) bg-(--pb-float)"
    >
      <div class="flex items-center gap-2 py-2 pr-3 pl-2">
        <button
          type="button"
          id="pb-agents-more"
          aria-expanded="false"
          aria-controls="pb-agents-details"
          phx-click={
            JS.toggle_attribute({"hidden", ""}, to: "#pb-agents-details")
            |> JS.toggle_attribute({"aria-expanded", "true", "false"})
          }
          class="group flex min-w-0 flex-1 cursor-pointer items-center gap-2.5 rounded-[10px] px-1.5 py-1 text-left hover:bg-(--pb-subtle) aria-expanded:bg-(--pb-subtle) max-[640px]:min-h-11"
        >
          <span class={[
            "grid size-7 flex-none place-items-center rounded-[9px]",
            (@card.on? && "bg-(--pb-focus-soft) text-(--pb-focus)") ||
              "bg-(--pb-subtle) text-(--pb-text-3)"
          ]}>
            <Panels.icon name={:bot} size={15} />
          </span>
          <span class="min-w-0 flex-1">
            <span
              id="pb-agents-title"
              class="block font-['Space_Grotesk'] text-[12.5px] leading-[1.3] font-bold text-(--pb-text)"
            >
              {gettext("Agents")}
            </span>
            <span
              id="pb-agents-status"
              class="flex items-center gap-1.5 text-[11px] leading-[1.35] font-semibold text-(--pb-text-3)"
            >
              <span class={[
                "size-1.5 flex-none rounded-full",
                (@count > 0 && "animate-pulse bg-(--pb-success-solid)") ||
                  (@card.on? && "bg-(--pb-focus)") || "bg-(--pb-text-faint)"
              ]} />
              <span class="min-w-0 truncate">{status(@card, @count)}</span>
            </span>
          </span>
          <Panels.icon
            name={:chevron_down}
            size={13}
            class="flex-none text-(--pb-text-3) transition-transform group-aria-expanded:rotate-180"
          />
        </button>
        <button
          type="button"
          id="pb-agents-switch"
          role="switch"
          aria-checked={to_string(@card.on?)}
          aria-label={gettext("Let agents work on this")}
          phx-click="toggle_agents"
          class="grid flex-none cursor-pointer place-items-center max-[640px]:size-11"
        >
          <span class={[
            "relative block h-[22px] w-[38px] rounded-full transition-colors",
            (@card.on? && "bg-(--pb-focus)") || "bg-(--pb-border)"
          ]}>
            <span class={[
              "absolute top-[3px] size-4 rounded-full bg-white shadow transition-[left]",
              (@card.on? && "left-[19px]") || "left-[3px]"
            ]} />
          </span>
        </button>
      </div>

      <div
        id="pb-agents-details"
        hidden
        class="flex max-h-[min(55vh,440px)] flex-col gap-3 overflow-y-auto border-t border-(--pb-border) px-3 pt-2.5 pb-3"
      >
        <p class="m-0 text-[11px] font-medium leading-[1.55] text-(--pb-text-muted-3)">
          {gettext(
            "An agent such as Claude Code changes a draft through this editor: everyone here sees each change land, and each one is an undo step in History."
          )}
        </p>

        <p id="pb-agents-by" class="m-0 text-[11.5px] font-semibold leading-[1.45] text-(--pb-text-2)">
          {by(@card)}
        </p>

        <div :if={@card.on?} id="pb-agents-connected" class="flex flex-col gap-1">
          <p class="m-0 text-[10.5px] font-bold uppercase tracking-[.04em] text-(--pb-text-3)">
            {gettext("Connected now")}
          </p>
          <p
            :if={@card.agents == []}
            id="pb-agents-none"
            class="m-0 text-[11.5px] font-medium text-(--pb-text-3)"
          >
            {gettext("No agent is working on this now.")}
          </p>
          <span
            :for={agent <- @card.agents}
            id={"pb-agent-#{:erlang.phash2(agent.id)}"}
            data-role="pb-agent"
            class="flex items-center gap-2 text-[11.5px] font-semibold text-(--pb-text)"
          >
            <span class="grid size-5 flex-none place-items-center rounded-[6px] bg-(--pb-focus-soft) font-['Space_Grotesk'] text-[9px] font-bold text-(--pb-focus)">
              {agent.initials}
            </span>
            <span class="min-w-0 truncate">{agent.name}</span>
          </span>
        </div>

        <.connect :if={@card.entries != []} entries={@card.entries} />

        <button
          type="button"
          id="pb-agents-close"
          phx-click={
            JS.set_attribute({"hidden", ""}, to: "#pb-agents-details")
            |> JS.set_attribute({"aria-expanded", "false"}, to: "#pb-agents-more")
            |> JS.focus(to: "#pb-agents-more")
          }
          class="inline-flex h-7 cursor-pointer items-center justify-center gap-1.5 self-end rounded-[8px] border border-(--pb-border) bg-(--pb-float) px-2.5 text-[11px] font-semibold text-(--pb-text-2) hover:bg-(--pb-subtle) max-[640px]:h-11 max-[640px]:self-stretch"
        >
          <Panels.icon name={:chevron_up} size={12} />
          {gettext("Close")}
        </button>
      </div>
    </section>
    """
  end

  defp state(%{on?: false}, _count), do: "off"
  defp state(%{on?: true}, 0), do: "on"
  defp state(%{on?: true}, _count), do: "working"

  @doc """
  The banner's state line: off, on, or on with how many agents are here now, from the card
  `MishkaCmsBuilderWeb.Live.PageAgents.assign_card/4` builds.
  """
  @spec status(map(), non_neg_integer()) :: String.t()
  def status(%{on?: false}, _count), do: gettext("Off: no agent can read or change this")
  def status(%{on?: true}, 0), do: gettext("On: agents may work on this")

  def status(%{on?: true}, count),
    do:
      gettext(
        ".input {$count :number}\n.match $count\none {{On, {$count} agent here now}}\n* {{On, {$count} agents here now}}",
        count: count
      )

  defp by(%{on?: false}),
    do: gettext("Turn it on to let an agent you connect read and change this draft.")

  defp by(%{on?: true, by: by, at: at}) when is_binary(by),
    do: gettext("Turned on by {$name}, {$ago}.", name: by, ago: Panels.ago(at))

  defp by(%{on?: true}), do: gettext("Turned on.")

  attr(:entries, :list, required: true, doc: "the `\"builder:agent:connect\"` entries, in order")

  # "Connect an agent" inside the details: the entries in the order they came. A picker entry draws
  # its choices as chips, the first one picked, with the picked one's blocks under them; a plain
  # entry draws its value whole, with Copy. Picking is the browser's own (`Phoenix.LiveView.JS`);
  # Copy dispatches the core admin script's `mishka:copy`.
  defp connect(assigns) do
    ~H"""
    <div
      id="pb-agents-connect"
      class="flex flex-col gap-3 rounded-[10px] border border-(--pb-border) bg-(--pb-subtle) p-2.5"
    >
      <div class="flex items-center gap-2.5">
        <span class="grid size-6 flex-none place-items-center rounded-[7px] bg-(--pb-float) text-(--pb-focus) shadow-[0_1px_2px_rgba(0,0,0,.05)]">
          <Panels.icon name={:link} size={13} />
        </span>
        <span class="min-w-0 flex-1">
          <span class="block font-['Space_Grotesk'] text-[12px] font-bold text-(--pb-text)">
            {gettext("Connect an agent")}
          </span>
          <span class="block text-[10.5px] font-medium leading-[1.4] text-(--pb-text-3)">
            {gettext("Pick your agent and copy its setup.")}
          </span>
        </span>
      </div>
      <div
        :for={{entry, index} <- Enum.with_index(@entries)}
        id={"pb-agents-connect-#{index}"}
        class="flex flex-col gap-1.5"
      >
        <p
          :if={entry[:choices] || entry[:href]}
          class="m-0 text-[10.5px] font-bold uppercase tracking-[.04em] text-(--pb-text-3)"
        >
          {entry.label}
        </p>
        <.choices :if={entry[:choices]} id={"pb-agents-connect-#{index}"} choices={entry.choices} />
        <a
          :if={entry[:href]}
          href={entry.href}
          class="text-[11.5px] font-semibold break-all text-(--pb-focus) hover:underline"
        >
          {entry.value}
        </a>
        <.code :if={entry[:value] && !entry[:href]} title={entry.label} text={entry.value} />
      </div>
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:choices, :list, required: true)

  defp choices(assigns) do
    ~H"""
    <div class="flex flex-wrap gap-1.5" role="radiogroup" aria-label={gettext("Your agent")}>
      <button
        :for={{choice, index} <- Enum.with_index(@choices)}
        type="button"
        role="radio"
        id={"#{@id}-chip-#{choice.key}"}
        data-role="pb-connect-chip"
        aria-checked={to_string(index == 0)}
        phx-click={
          JS.set_attribute({"aria-checked", "false"}, to: "##{@id} [data-role=pb-connect-chip]")
          |> JS.set_attribute({"aria-checked", "true"})
          |> JS.set_attribute({"hidden", ""}, to: "##{@id} [data-role=pb-connect-choice]")
          |> JS.remove_attribute("hidden", to: "##{@id}-choice-#{choice.key}")
        }
        class="cursor-pointer rounded-[8px] border border-(--pb-border) bg-(--pb-float) px-2.5 py-1 text-[11px] font-semibold text-(--pb-text-2) hover:border-(--pb-focus-line-3) aria-checked:border-(--pb-focus) aria-checked:bg-(--pb-focus-soft) aria-checked:text-(--pb-focus) max-[640px]:min-h-11 max-[640px]:px-3"
      >
        {choice.label}
      </button>
    </div>
    <div
      :for={{choice, index} <- Enum.with_index(@choices)}
      id={"#{@id}-choice-#{choice.key}"}
      data-role="pb-connect-choice"
      data-choice={choice.key}
      hidden={index != 0}
      class="mt-1 flex flex-col gap-2"
    >
      <div :for={block <- choice.blocks} data-role="pb-connect-block">
        <.code :if={!block[:note]} title={block[:title]} sub={block[:sub]} text={block.text} />
        <p
          :if={block[:note]}
          class="m-0 rounded-[8px] bg-(--pb-subtle) px-2.5 py-2 text-[10.5px] font-medium leading-[1.55] text-(--pb-text-3)"
        >
          {block.text}
        </p>
      </div>
    </div>
    """
  end

  attr(:title, :string, default: nil)
  attr(:sub, :string, default: nil)
  attr(:text, :string, required: true)

  defp code(assigns) do
    ~H"""
    <div class="flex flex-col gap-1">
      <div class="flex items-center gap-2">
        <p class="m-0 min-w-0 flex-1 text-[11px] leading-[1.4] font-bold text-(--pb-text)">
          {@title}
          <span :if={@sub} class="block text-[10.5px] font-medium text-(--pb-text-3)">{@sub}</span>
        </p>
        <button
          type="button"
          data-role="pb-connect-copy"
          phx-click={
            JS.dispatch("mishka:copy", detail: %{text: @text})
            |> JS.transition("pb-copied", time: 1500)
          }
          class="group inline-flex h-6 flex-none cursor-pointer items-center gap-1 rounded-[7px] border border-(--pb-border) bg-(--pb-float) px-2 text-[10.5px] font-bold text-(--pb-text-2) hover:bg-(--pb-subtle) max-[640px]:h-11 max-[640px]:px-3"
        >
          <Panels.icon name={:copy} size={11} class="group-[.pb-copied]:hidden" />
          <Panels.icon
            name={:check}
            size={11}
            class="hidden text-(--pb-success) group-[.pb-copied]:inline"
          />
          <span class="group-[.pb-copied]:hidden">{gettext("Copy")}</span>
          <span class="hidden text-(--pb-success) group-[.pb-copied]:inline">{gettext("Copied")}</span>
        </button>
      </div>
      <pre
        data-role="pb-connect-text"
        class="m-0 rounded-[9px] bg-(--pb-code) px-2.5 py-2 font-['JetBrains_Mono',monospace] text-[10.5px] leading-[1.6] whitespace-pre-wrap text-(--pb-code-text) [overflow-wrap:anywhere]"
      >{@text}</pre>
    </div>
    """
  end

  attr(:kind, :atom,
    default: nil,
    doc: "the kind; its `chrome assistant_note` is the second line (`nil` on a page)"
  )

  attr(:current_user, :map, default: nil, doc: "who reads it: whether the link is offered")

  attr(:install_path, :string,
    default: nil,
    doc: "the extensions page, for a person who may install one; no link when `nil`"
  )

  @doc "The empty state: an icon, that no assistant is connected, and what one will do."
  def empty(assigns) do
    assigns = assign(assigns, :note, note(assigns.kind))

    ~H"""
    <div
      id="pb-kind-assistant"
      class="flex flex-[1_0_auto] flex-col items-center justify-center gap-2.5 px-7 py-10 text-center"
    >
      <span class="grid size-12 place-items-center rounded-[14px] border border-(--pb-border) bg-(--pb-subtle) text-(--pb-text-faint)">
        <Panels.icon name={:sparkle} size={20} />
      </span>
      <p class="m-0 mt-1 font-['Space_Grotesk'] text-[14px] font-bold text-(--pb-text)">
        {gettext("No assistant is connected")}
      </p>
      <p class="m-0 max-w-[240px] text-[12px] font-medium leading-[1.55] text-(--pb-text-3)">
        {@note}
      </p>
      <p class="m-0 max-w-[240px] text-[11px] font-medium leading-[1.55] text-(--pb-text-muted-3)">
        {gettext(
          "What it changes is an undo step like your own, shown in History, and checked before it is kept."
        )}
      </p>
      <a
        :if={@install_path}
        id="pb-kind-assistant-install"
        href={@install_path}
        class="mt-1 inline-flex h-8 items-center gap-1.5 rounded-[9px] border border-(--pb-border) bg-(--pb-float) px-3 text-[12px] font-semibold text-(--pb-focus) hover:bg-(--pb-focus-soft)"
      >
        {gettext("Find one among the extensions")}
      </a>
    </div>
    """
  end

  defp note(nil), do: note(:error)

  defp note(kind) when is_atom(kind) and kind != :error,
    do: note(Info.chrome_assistant_note(kind))

  defp note({:ok, text}), do: Gettext.gettext(MishkaCmsCore.Gettext, text)

  defp note(:error),
    do: gettext("Once one is connected, it will help you build and change this from a sentence.")
end
