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
  the agents card (`agents/1`): the switch that lets agents work on the document
  (`MishkaCmsBuilder.AgentAccess`), who turned it on, the agents connected now, and what packages
  add on `"builder:agent:connect"` (`MishkaCmsBuilderWeb.Live.PageAgents`). On a kind's page it
  stands above whatever body the tab has, the builder's or a plugin's.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsCore.Builder.Kind.Info

  attr(:card, :map,
    required: true,
    doc: "`%{on?, by, at, agents, entries}` (`MishkaCmsBuilderWeb.Live.PageAgents.assign_card/4`)"
  )

  attr(:current_user, :map, default: nil, doc: "who reads it")

  @doc """
  The agents card: a switch that sends `toggle_agents`, who turned agents on and when, the agents
  connected now (each a `MishkaCmsBuilder.Presence` entry named "Claude Code, as Sam") and the
  entries other packages add, such as the address an agent connects to.
  """
  def agents(assigns) do
    ~H"""
    <section
      id="pb-agents"
      aria-labelledby="pb-agents-title"
      class="m-3 flex flex-none flex-col gap-2.5 rounded-[12px] border border-(--pb-border) bg-(--pb-float) p-3"
    >
      <div class="flex items-center gap-2.5">
        <span class="grid size-7 flex-none place-items-center rounded-[9px] bg-(--pb-subtle) text-(--pb-text-3)">
          <Panels.icon name={:bolt} size={14} />
        </span>
        <div class="min-w-0 flex-1">
          <p
            id="pb-agents-title"
            class="m-0 font-['Space_Grotesk'] text-[13px] font-bold text-(--pb-text)"
          >
            {gettext("Agents")}
          </p>
          <p class="m-0 text-[11px] font-medium leading-[1.45] text-(--pb-text-3)">
            {state(@card)}
          </p>
        </div>
        <button
          type="button"
          id="pb-agents-switch"
          role="switch"
          aria-checked={to_string(@card.on?)}
          aria-labelledby="pb-agents-title"
          phx-click="toggle_agents"
          class={[
            "relative h-[22px] w-[38px] flex-none rounded-full transition-colors",
            (@card.on? && "bg-(--pb-focus)") || "bg-(--pb-border)"
          ]}
        >
          <span class={[
            "absolute top-[3px] size-4 rounded-full bg-white shadow transition-[left]",
            (@card.on? && "left-[19px]") || "left-[3px]"
          ]} />
        </button>
      </div>

      <p class="m-0 text-[11px] font-medium leading-[1.55] text-(--pb-text-muted-3)">
        {gettext(
          "An agent such as Claude Code changes a draft through this editor: everyone here sees each change land, and each one is an undo step in History."
        )}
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

      <dl :if={@card.entries != []} id="pb-agents-connect" class="m-0 flex flex-col gap-1.5">
        <div :for={{entry, index} <- Enum.with_index(@card.entries)} id={"pb-agents-connect-#{index}"}>
          <dt class="text-[10.5px] font-bold text-(--pb-text-3)">{entry.label}</dt>
          <dd class="m-0 truncate text-[11.5px] font-semibold text-(--pb-text)">
            <a :if={entry[:href]} href={entry.href} class="text-(--pb-focus) hover:underline">
              {entry.value}
            </a>
            <span :if={!entry[:href]} class="select-all">{entry.value}</span>
          </dd>
        </div>
      </dl>
    </section>
    """
  end

  defp state(%{on?: false}), do: gettext("Off: no agent can read or change this.")

  defp state(%{on?: true, by: by, at: at}) when is_binary(by),
    do: gettext("On, turned on by {$name}, {$ago}.", name: by, ago: Panels.ago(at))

  defp state(%{on?: true}), do: gettext("On.")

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
      class="flex min-h-0 flex-1 flex-col items-center justify-center gap-2.5 px-7 py-10 text-center"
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
