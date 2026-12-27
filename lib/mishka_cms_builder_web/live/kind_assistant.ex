# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindAssistant do
  @moduledoc """
  The Assistant tab of an editor kind's right rail while no assistant is connected: an honest
  empty state, with no sample chat, no input and no Send.

  The builder seeds the tab (key `assistant`) for every kind, and the page editor draws the same
  body (`kind` then `nil`). The assistant the site uses (`MishkaCmsBuilder.Assistant`), an
  extension's on `builder:rails`, replaces this body with its own, which changes the document only
  for the person who asked (`MishkaCmsBuilder.Assistant.ask/3`) and asks a model only past
  `builder:ai:before_ask`. Where assistants are installed and the site uses none of them, the body
  says so, with a link to the form that picks one for whoever may.

  On a page, a layout, an error page, a component and every kind's record, the tab also leads with
  the agents banner (`agents/1`): one slim row with the state and the switch that lets agents work
  on the document (`MishkaCmsBuilder.AgentAccess`), which opens, in the browser, onto who turned it
  on, the agents connected now and what packages add on `"builder:agent:connect"`
  (`MishkaCmsBuilderWeb.Live.PageAgents`). It stays above whatever body the tab has, the
  builder's or a plugin's, and keeps the rest of the tab for it.

  ## Test ids

  `pb-agents` (`data-state` `off`, `on` or `working`), `pb-agents-more` (the row, `aria-expanded`),
  `pb-agents-status`, `pb-agents-switch`, `pb-agents-details` (`inert` while closed, `data-open`
  while open, its height animated),
  `pb-agents-by`, `pb-agents-connected`, `pb-agents-connect-more` (the "Connect an agent"
  accordion's row, `aria-expanded`), `pb-agents-connect-body` (`inert` while closed),
  `pb-agents-connect`, `pb-agents-connect-start` (opens the dialog) and `pb-agents-close`. The
  decision cards above the row are `MishkaCmsBuilderWeb.Live.AgentConnect.cards/1`'s. The activity
  line is `pb-agents-activity`, each row `data-role="pb-activity"` with `data-kind` (`agent` or
  `person`) and, for an agent, `data-state` (`working` or `idle`); `pb-activity-more` is its "+N".
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.Assistant
  alias MishkaCmsBuilderWeb.Live.{AgentConnect, Panels}
  alias MishkaCmsCore.Builder.Kind.Info
  alias Phoenix.LiveView.JS

  attr(:card, :map,
    required: true,
    doc: "`%{on?, by, at, agents, entries}` (`MishkaCmsBuilderWeb.Live.PageAgents.assign_card/4`)"
  )

  attr(:current_user, :map, default: nil, doc: "who reads it")

  attr(:activity, :map,
    default: %{rows: [], shown: 2, recent: []},
    doc: "the activity line's rows (`MishkaCmsBuilderWeb.Live.PageAgents.activity/2`)"
  )

  attr(:about, :map,
    default: nil,
    doc: "the details an agent's row opened (`MishkaCmsBuilderWeb.Live.PageAgents.about/2`)"
  )

  attr(:history, :map,
    default: %{sheet: "history"},
    doc: "the `open_sheet` value that opens this editor's History, which an agent's row presses"
  )

  attr(:now, :any, default: nil, doc: "the time the activity line's \"ago\" counts from")

  attr(:connect, :map,
    default: nil,
    doc:
      "the \"Connect an agent\" dialog's state, with this document's decision cards (`MishkaCmsBuilderWeb.Live.PageAgents`'s `:agent_connect`)"
  )

  @doc """
  The agents banner: one slim row at the top of the Assistant tab, under the rail's tabs, with the
  agent icon, the state (`status/1`: off, on, or on with the agents here now) and the switch,
  which sends `toggle_agents`. Pressing the row opens the details under it and pressing it again
  closes them, in the browser (`Phoenix.LiveView.JS`), so nothing is sent: what agents do here,
  who turned them on and when, the agents connected now (each a `MishkaCmsBuilder.Presence` entry
  named "Claude Code, as Sam") and the entries other packages add, such as each agent's setup and
  the address it connects to. The details scroll on their own, so the chat under the banner keeps
  its room.

  Under the row, the activity line (`activity/1`) says who is doing what here now.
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
      <AgentConnect.cards :if={@connect} connect={@connect} />
      <div class="flex items-center gap-2 py-2 pr-3 pl-2">
        <button
          type="button"
          id="pb-agents-more"
          aria-expanded="false"
          aria-controls="pb-agents-details"
          phx-click={
            JS.toggle_attribute({"data-open", ""}, to: "#pb-agents-details")
            |> JS.toggle_attribute({"inert", ""}, to: "#pb-agents-details")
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
            class="flex-none text-(--pb-text-3) transition-transform duration-200 group-aria-expanded:rotate-180 motion-reduce:transition-none"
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

      <.activity activity={@activity} about={@about} history={@history} now={@now} />

      <div
        id="pb-agents-details"
        inert
        class={[
          "grid grid-rows-[0fr] opacity-0 transition-[grid-template-rows,opacity] duration-200 ease-out motion-reduce:transition-none",
          "data-open:grid-rows-[1fr] data-open:opacity-100"
        ]}
      >
        <div class="min-h-0 overflow-hidden">
          <div class="flex max-h-[min(70vh,560px)] flex-col gap-3 overflow-y-auto border-t border-(--pb-border) px-3 pt-2.5 pb-3">
            <p class="m-0 text-[11px] font-medium leading-[1.55] text-(--pb-text-muted-3)">
              {gettext(
                "An agent such as Claude Code changes a draft through this editor: everyone here sees each change land, and each one is an undo step in History."
              )}
            </p>

            <p
              id="pb-agents-means"
              class="m-0 text-[11.5px] font-semibold leading-[1.45] text-(--pb-text-2)"
            >
              {means(@card)}
            </p>

            <p
              id="pb-agents-by"
              class="m-0 text-[11.5px] font-semibold leading-[1.45] text-(--pb-text-2)"
              {Panels.own_clock(@card.on? && @card[:at])}
            >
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

            <.connect entries={@card.entries} />

            <button
              type="button"
              id="pb-agents-close"
              phx-click={
                JS.remove_attribute("data-open", to: "#pb-agents-details")
                |> JS.set_attribute({"inert", ""}, to: "#pb-agents-details")
                |> JS.set_attribute({"aria-expanded", "false"}, to: "#pb-agents-more")
                |> JS.focus(to: "#pb-agents-more")
              }
              class="inline-flex h-7 cursor-pointer items-center justify-center gap-1.5 self-end rounded-[8px] border border-(--pb-border) bg-(--pb-float) px-2.5 text-[11px] font-semibold text-(--pb-text-2) hover:bg-(--pb-subtle) max-[640px]:h-11 max-[640px]:self-stretch"
            >
              <Panels.icon name={:chevron_up} size={12} />
              {gettext("Close")}
            </button>
          </div>
        </div>
      </div>
    </section>
    """
  end

  attr(:activity, :map, required: true)
  attr(:about, :map, default: nil)
  attr(:history, :map, required: true)
  attr(:now, :any, required: true)

  @doc """
  The activity line: who is doing what here now, and what agents did here lately.

  The live rows are the agents working now or active within the last minute and the people with
  a part selected (`MishkaCmsBuilderWeb.Live.PageAgents.activity/2`): two show, the rest fold
  under "+N more", which turns into "Show less" and back. An agent's row says its app first
  ("Claude Code"), its key's name after it, muted, and the MCP it came through, then on a second
  line what it does, with "working…" and moving dots while it works, and when. A row that goes
  idle or whose agent leaves folds away. Pressing an agent's row opens its details under it
  (`agent_details/1`), which pressing outside or Escape closes.

  Under them, "Recent" (or "Earlier" when no row is live) opens the last agent changes on this
  document, each opening History, on its own entry when it has one (`entry`, pushed with
  `open_sheet` beside the `history` value). Nothing is drawn when nobody is active and nothing is recent.
  Every move is 200 ms, none under reduced motion.
  """
  def activity(%{activity: %{rows: [], recent: []}} = assigns), do: ~H""

  def activity(assigns) do
    {shown, rest} = Enum.split(assigns.activity.rows, assigns.activity.shown)
    assigns = assign(assigns, shown: shown, rest: rest)

    ~H"""
    <div
      id="pb-agents-activity"
      aria-live="polite"
      class="flex min-w-0 flex-col gap-px overflow-hidden px-2 pb-2 max-[640px]:gap-1"
    >
      <.activity_row :for={row <- @shown} row={row} about={@about} history={@history} now={@now} />
      <div :if={@rest != []} class="flex min-w-0 flex-col">
        <div
          id="pb-activity-rest"
          inert
          class="grid grid-rows-[0fr] opacity-0 transition-[grid-template-rows,opacity] duration-200 ease-out data-open:grid-rows-[1fr] data-open:opacity-100 motion-reduce:transition-none"
        >
          <div class="flex min-h-0 min-w-0 flex-col gap-px overflow-hidden">
            <.activity_row
              :for={row <- @rest}
              row={row}
              about={@about}
              history={@history}
              now={@now}
            />
          </div>
        </div>
        <.fold_toggle
          id="pb-activity-more"
          controls="pb-activity-rest"
          closed={gettext("+{$count} more", count: length(@rest))}
        />
      </div>
      <div :if={@activity.recent != []} class="flex min-w-0 flex-col">
        <.fold_toggle
          id="pb-activity-recent-more"
          controls="pb-activity-recent"
          closed={(@activity.rows == [] && gettext("Earlier")) || gettext("Recent")}
        />
        <div
          id="pb-activity-recent"
          inert
          class="grid grid-rows-[0fr] opacity-0 transition-[grid-template-rows,opacity] duration-200 ease-out data-open:grid-rows-[1fr] data-open:opacity-100 motion-reduce:transition-none"
        >
          <ul class="m-0 flex min-h-0 min-w-0 list-none flex-col gap-px overflow-hidden p-0">
            <li :for={change <- @activity.recent} class="min-w-0">
              <button
                type="button"
                id={"pb-activity-recent-#{:erlang.phash2(change.id)}"}
                data-role="pb-activity-recent"
                phx-click={JS.push("open_sheet", value: on_entry(@history, change[:entry]))}
                class="flex min-h-7 w-full min-w-0 cursor-pointer items-center gap-1.5 rounded-[8px] px-1.5 py-1 text-left text-[11px] leading-[1.35] hover:bg-(--pb-subtle) max-[640px]:min-h-11"
              >
                <span
                  class="min-w-0 shrink truncate font-bold text-(--pb-text-2)"
                  title={change.app || change.agent}
                >
                  {change.app || change.agent}
                </span>
                <span
                  :if={change.via}
                  class="flex-none rounded-[5px] bg-(--pb-subtle) px-1 font-['JetBrains_Mono',monospace] text-[9.5px] leading-[16px] text-(--pb-text-3)"
                >
                  {change.via}
                </span>
                <span
                  class="min-w-0 flex-1 truncate font-medium text-(--pb-text-3)"
                  title={change.label}
                >
                  {change.label}
                </span>
                <span
                  id={"pb-activity-recent-at-#{:erlang.phash2(change.id)}"}
                  class="flex-none text-[10.5px] font-semibold text-(--pb-text-faint) tabular-nums"
                  {Panels.own_clock(change.at)}
                >
                  {Panels.ago(change.at)}
                </span>
              </button>
            </li>
          </ul>
        </div>
      </div>
    </div>
    """
  end

  # A Recent change with a History row opens History on it: alone for a document, marked for a kind.
  defp on_entry(history, nil), do: history
  defp on_entry(history, entry), do: Map.put(history, :entry, entry)

  attr(:id, :string, required: true)
  attr(:controls, :string, required: true)
  attr(:closed, :string, required: true)

  # A real toggle: pressed again it closes, and the browser keeps its state through the page's
  # updates (the attributes `JS` sets are kept).
  defp fold_toggle(assigns) do
    ~H"""
    <button
      type="button"
      id={@id}
      aria-expanded="false"
      aria-controls={@controls}
      phx-click={
        JS.toggle_attribute({"data-open", ""}, to: "#" <> @controls)
        |> JS.toggle_attribute({"inert", ""}, to: "#" <> @controls)
        |> JS.toggle_attribute({"aria-expanded", "true", "false"})
      }
      class="group ml-[34px] inline-flex w-fit cursor-pointer items-center gap-1 rounded-[7px] px-1.5 py-0.5 text-[10.5px] font-bold text-(--pb-text-3) hover:bg-(--pb-subtle) hover:text-(--pb-text-2) max-[640px]:min-h-11"
    >
      <span class="group-aria-expanded:hidden">{@closed}</span>
      <span class="hidden group-aria-expanded:inline">{gettext("Show less")}</span>
      <Panels.icon
        name={:chevron_down}
        size={11}
        class="transition-transform duration-200 group-aria-expanded:rotate-180 motion-reduce:transition-none"
      />
    </button>
    """
  end

  attr(:row, :map, required: true)
  attr(:about, :map, default: nil)
  attr(:history, :map, required: true)
  attr(:now, :any, required: true)

  defp activity_row(%{row: %{kind: :person}} = assigns) do
    ~H"""
    <span
      id={"pb-activity-#{:erlang.phash2(@row.id)}"}
      data-role="pb-activity"
      data-kind="person"
      title={@row.title}
      phx-remove={fold()}
      class="flex min-h-8 min-w-0 items-center gap-2 overflow-hidden px-1.5 py-1 text-[11.5px] leading-[1.35] max-[640px]:min-h-11"
    >
      <span class="grid size-[22px] flex-none place-items-center rounded-full bg-(--pb-subtle) font-['Space_Grotesk'] text-[9px] font-bold text-(--pb-text-2)">
        {@row.initials}
      </span>
      <span class="min-w-0 flex-1 truncate font-medium text-(--pb-text-3)">
        <span class="font-bold text-(--pb-text)">{@row.title}</span>
        {gettext("on {$part}", part: @row.on)}
      </span>
    </span>
    """
  end

  defp activity_row(assigns) do
    assigns = assign(assigns, :open?, match?(%{id: id} when id == assigns.row.id, assigns.about))

    ~H"""
    <div
      id={"pb-activity-#{:erlang.phash2(@row.id)}"}
      data-role="pb-activity"
      data-kind="agent"
      data-state={(@row.working? && "working") || "idle"}
      phx-remove={fold()}
      phx-click-away={@open? && close_about()}
      phx-window-keydown={@open? && close_about()}
      phx-key={@open? && "Escape"}
      class="flex min-w-0 flex-col overflow-hidden"
    >
      <button
        type="button"
        id={"pb-activity-open-#{:erlang.phash2(@row.id)}"}
        title={agent_title(@row)}
        aria-expanded={to_string(@open?)}
        aria-controls={"pb-activity-about-#{:erlang.phash2(@row.id)}"}
        phx-click={
          (@open? && close_about()) ||
            JS.push("agent_about", value: %{do: "open", ref: :erlang.phash2(@row.id)})
        }
        class="group flex min-h-8 w-full min-w-0 cursor-pointer items-center gap-2 rounded-[9px] px-1.5 py-1 text-left hover:bg-(--pb-subtle) aria-expanded:bg-(--pb-subtle) max-[640px]:min-h-11"
      >
        <span class="relative grid size-[22px] flex-none place-items-center rounded-[7px] bg-(--pb-focus-soft) font-['Space_Grotesk'] text-[9px] font-bold text-(--pb-focus)">
          {@row.initials}
          <span
            :if={@row.working?}
            data-role="pb-activity-pulse"
            class="absolute -top-0.5 -right-0.5 grid size-2 place-items-center"
          >
            <span class="absolute inset-0 rounded-full bg-(--pb-success-solid) opacity-60 motion-safe:animate-ping motion-reduce:hidden" />
            <span class="relative size-2 rounded-full bg-(--pb-success-solid) ring-2 ring-(--pb-float)" />
          </span>
        </span>
        <span class="flex min-w-0 flex-1 flex-col text-[11.5px] leading-[1.35]">
          <span class="flex min-w-0 items-center gap-1.5">
            <span
              data-role="pb-activity-agent"
              class="min-w-0 shrink truncate font-bold text-(--pb-text)"
            >
              {@row.app || @row.agent}
            </span>
            <span
              :if={@row.app}
              data-role="pb-activity-key"
              class="min-w-0 shrink-[2] truncate text-[10.5px] font-medium text-(--pb-text-faint)"
            >
              {@row.agent}
            </span>
            <span
              :if={@row.via}
              data-role="pb-activity-via"
              class="flex-none rounded-[5px] bg-(--pb-subtle) px-1 font-['JetBrains_Mono',monospace] text-[9.5px] leading-[16px] font-medium text-(--pb-text-3) group-hover:bg-(--pb-float)"
            >
              {@row.via}
            </span>
          </span>
          <span class="flex min-w-0 items-center gap-1.5">
            <span
              :if={@row.working?}
              data-role="pb-activity-working"
              class="inline-flex flex-none items-center gap-1 font-semibold text-(--pb-success)"
            >
              <span class="inline-flex items-end gap-[2px]" aria-hidden="true">
                <span class="size-[3px] rounded-full bg-current motion-safe:animate-bounce" />
                <span class="size-[3px] rounded-full bg-current motion-safe:animate-bounce motion-safe:[animation-delay:150ms]" />
                <span class="size-[3px] rounded-full bg-current motion-safe:animate-bounce motion-safe:[animation-delay:300ms]" />
              </span>
              {gettext("working…")}
            </span>
            <span
              data-role="pb-activity-label"
              class={[
                "min-w-0 flex-1 truncate font-medium",
                (@row.working? && "text-(--pb-text-2)") || "text-(--pb-text-3)"
              ]}
            >
              {action(@row)}
            </span>
            <span
              :if={@row.at}
              data-role="pb-activity-when"
              class={[
                "flex-none text-[10.5px] font-semibold tabular-nums",
                (@row.working? && "text-(--pb-success)") || "text-(--pb-text-faint)"
              ]}
            >
              {when_text(@row, @now)}
            </span>
          </span>
        </span>
      </button>
      <.agent_details :if={@open?} about={@about} history={@history} />
    </div>
    """
  end

  attr(:about, :map, required: true)
  attr(:history, :map, required: true)

  @doc """
  The details an agent's activity row opens, under it: the agent and its key, the MCP and its
  address, the person it acts as, when it connected, how many calls it made today, and its last
  changes here, with "Open History" and an icon to its page on the hub in a new tab. What the
  package that connects agents does not say is left out.
  """
  def agent_details(assigns) do
    ~H"""
    <div
      id={"pb-activity-about-#{:erlang.phash2(@about.id)}"}
      role="dialog"
      aria-label={@about.app || @about.agent}
      class="mx-1 mt-1 mb-1.5 flex min-w-0 flex-col gap-2 rounded-[11px] border border-(--pb-border) bg-(--pb-float) p-2.5 text-[11px] leading-[1.45] shadow-[0_6px_18px_rgba(20,18,30,0.10)] transition-opacity duration-200 starting:opacity-0 motion-reduce:transition-none"
    >
      <div class="flex min-w-0 items-start gap-2">
        <div class="min-w-0 flex-1">
          <p
            class="m-0 truncate text-[12px] font-bold text-(--pb-text)"
            title={@about.app || @about.agent}
          >
            {@about.app || @about.agent}
          </p>
          <p :if={@about.app} class="m-0 truncate font-medium text-(--pb-text-3)" title={@about.agent}>
            {gettext("Key {$name}", name: @about.agent)}
          </p>
        </div>
        <a
          :if={@about.hub}
          id={"pb-activity-hub-#{:erlang.phash2(@about.id)}"}
          href={@about.hub.href}
          target="_blank"
          rel="noopener"
          aria-label={@about.hub.label}
          title={@about.hub.label}
          class="grid size-6 flex-none place-items-center rounded-[7px] text-(--pb-text-3) hover:bg-(--pb-subtle) hover:text-(--pb-text) max-[640px]:size-11"
        >
          <Panels.icon name={:external} size={12} />
        </a>
      </div>
      <dl class="m-0 grid min-w-0 grid-cols-[auto_minmax(0,1fr)] gap-x-2 gap-y-1">
        <dt :if={@about.via || @about.mcp} class="font-semibold text-(--pb-text-3)">
          {gettext("MCP")}
        </dt>
        <dd :if={@about.via || @about.mcp} class="m-0 min-w-0" data-role="pb-activity-about-mcp">
          <span class="font-semibold text-(--pb-text)">{(@about.mcp && @about.mcp.label) || @about.via}</span>
          <span
            :if={@about.mcp && @about.mcp.address}
            class="block truncate font-['JetBrains_Mono',monospace] text-[10px] text-(--pb-text-3)"
            title={@about.mcp.address}
          >
            {@about.mcp.address}
          </span>
        </dd>
        <dt class="font-semibold text-(--pb-text-3)">{gettext("Acts as")}</dt>
        <dd class="m-0 min-w-0 truncate text-(--pb-text)" title={@about.title}>{@about.title}</dd>
        <dt :if={@about.connected_at} class="font-semibold text-(--pb-text-3)">
          {gettext("Connected")}
        </dt>
        <dd :if={@about.connected_at} class="m-0 text-(--pb-text)">
          {Panels.ago(@about.connected_at)}
        </dd>
        <dt :if={@about.calls_today} class="font-semibold text-(--pb-text-3)">{gettext("Today")}</dt>
        <dd :if={@about.calls_today} class="m-0 text-(--pb-text)" data-role="pb-activity-about-calls">
          {gettext(
            ".input {$count :number}\n.match $count\none {{{$count} call}}\n* {{{$count} calls}}",
            count: @about.calls_today
          )}
        </dd>
      </dl>
      <div :if={@about.changes != []} class="flex min-w-0 flex-col gap-0.5">
        <p class="m-0 text-[10px] font-bold tracking-[.04em] text-(--pb-text-3) uppercase">
          {gettext("Its last changes here")}
        </p>
        <p :for={change <- Enum.take(@about.changes, 3)} class="m-0 flex min-w-0 gap-1.5">
          <span class="min-w-0 flex-1 truncate text-(--pb-text)">{change.label}</span>
          <span class="flex-none text-(--pb-text-faint)">{Panels.ago(change.at)}</span>
        </p>
      </div>
      <button
        type="button"
        id={"pb-activity-history-#{:erlang.phash2(@about.id)}"}
        phx-click={close_about() |> JS.push("open_sheet", value: @history)}
        class="inline-flex h-7 w-fit cursor-pointer items-center gap-1.5 rounded-[8px] border border-(--pb-border) bg-(--pb-float) px-2.5 text-[11px] font-semibold text-(--pb-text-2) hover:bg-(--pb-subtle) max-[640px]:h-11"
      >
        <Panels.icon name={:history} size={12} />
        {gettext("Open History")}
      </button>
    </div>
    """
  end

  defp close_about, do: JS.push("agent_about", value: %{do: "close"})

  # A row that goes away fades and folds, in 200 ms; under reduced motion it goes at once.
  defp fold,
    do:
      JS.hide(
        transition:
          {"transition-all duration-200 ease-out motion-reduce:transition-none",
           "opacity-100 max-h-40", "opacity-0 max-h-0"},
        time: 200
      )

  defp action(%{working?: true, reading?: true}), do: gettext("Reading the document")
  defp action(%{label: "" <> label}), do: label
  defp action(_row), do: gettext("Reading the document")

  defp agent_title(%{via: via, label: label} = row) when is_binary(via) and is_binary(label),
    do: gettext("{$who}, through {$mcp}: {$change}", who: row.title, mcp: via, change: label)

  defp agent_title(%{via: via} = row) when is_binary(via),
    do: gettext("{$who}, through {$mcp}", who: row.title, mcp: via)

  defp agent_title(%{label: label} = row) when is_binary(label),
    do: gettext("{$who}: {$change}", who: row.title, change: label)

  defp agent_title(row), do: row.title

  # SETTLED IS NEVER "now": that word is the working one, so a change under a second old reads
  # as one second ago.
  defp when_text(%{working?: true}, _now), do: gettext("now")

  defp when_text(%{at: at}, _now) do
    second_ago = DateTime.add(DateTime.utc_now(), -1)

    case DateTime.compare(at, second_ago) do
      :gt -> Panels.ago(second_ago)
      _older -> Panels.ago(at)
    end
  end

  defp state(%{on?: false}, _count), do: "off"
  defp state(%{on?: true}, 0), do: "on"
  defp state(%{on?: true}, _count), do: "working"

  @doc """
  The banner's state in a word or two: off, on, or on with how many agents are here now, from the card
  `MishkaCmsBuilderWeb.Live.PageAgents.assign_card/4` builds. The details say it in a whole sentence.
  """
  @spec status(map(), non_neg_integer()) :: String.t()
  def status(%{on?: false}, _count), do: gettext("Off")
  def status(%{on?: true}, 0), do: gettext("On")

  def status(%{on?: true}, count),
    do:
      gettext(
        ".input {$count :number}\n.match $count\none {{On, {$count} agent here now}}\n* {{On, {$count} agents here now}}",
        count: count
      )

  defp means(%{on?: false}), do: gettext("Off: no agent can read or change this.")
  defp means(%{on?: true}), do: gettext("On: agents may work on this.")

  defp by(%{on?: false}),
    do: gettext("Turn it on to let an agent you connect read and change this draft.")

  defp by(%{on?: true, by: by, at: at}) when is_binary(by),
    do: gettext("Turned on by {$name}, {$ago}.", name: by, ago: Panels.ago(at))

  defp by(%{on?: true}), do: gettext("Turned on.")

  attr(:entries, :list, required: true, doc: "the `\"builder:agent:connect\"` entries, in order")

  # "Connect an agent" inside the details: its own accordion, closed at first and opened in the
  # browser with a short transition. It leads with the button that opens the guided dialog
  # (`MishkaCmsBuilderWeb.Live.AgentConnect`), then the entries in the order they came. A picker
  # entry draws its choices as chips, the first one picked, with the picked one's blocks under them;
  # a plain entry draws its value whole, with Copy. Picking is the browser's own
  # (`Phoenix.LiveView.JS`); Copy dispatches the core admin script's `mishka:copy`.
  defp connect(assigns) do
    ~H"""
    <div class="rounded-[10px] border border-(--pb-border) bg-(--pb-subtle)">
      <button
        type="button"
        id="pb-agents-connect-more"
        aria-expanded="false"
        aria-controls="pb-agents-connect-body"
        phx-click={
          JS.toggle_attribute({"data-open", ""}, to: "#pb-agents-connect-body")
          |> JS.toggle_attribute({"inert", ""}, to: "#pb-agents-connect-body")
          |> JS.toggle_attribute({"aria-expanded", "true", "false"})
        }
        class="group flex w-full cursor-pointer items-center gap-2.5 rounded-[10px] p-2.5 text-left max-[640px]:min-h-11"
      >
        <span class="grid size-6 flex-none place-items-center rounded-[7px] bg-(--pb-float) text-(--pb-focus) shadow-[0_1px_2px_rgba(0,0,0,.05)]">
          <Panels.icon name={:link} size={13} />
        </span>
        <span class="min-w-0 flex-1">
          <span class="block font-['Space_Grotesk'] text-[12px] font-bold text-(--pb-text)">
            {gettext("Connect an agent")}
          </span>
          <span class="block text-[10.5px] font-medium leading-[1.4] text-(--pb-text-3)">
            {gettext("A guided setup, about two minutes.")}
          </span>
        </span>
        <Panels.icon
          name={:chevron_down}
          size={13}
          class="flex-none text-(--pb-text-3) transition-transform duration-200 group-aria-expanded:rotate-180 motion-reduce:transition-none"
        />
      </button>
      <div
        id="pb-agents-connect-body"
        inert
        class="grid grid-rows-[0fr] opacity-0 transition-[grid-template-rows,opacity] duration-200 ease-out data-open:grid-rows-[1fr] data-open:opacity-100 motion-reduce:transition-none"
      >
        <div class="min-h-0 overflow-hidden">
          <div
            id="pb-agents-connect"
            class="flex max-h-[min(36vh,300px)] flex-col gap-3 overflow-y-auto px-2.5 pb-2.5"
          >
            <div class="flex items-center gap-2.5 rounded-[10px] border border-(--pb-focus-line) bg-(--pb-focus-soft) p-2.5">
              <span class="min-w-0 flex-1">
                <span class="block text-[12px] font-extrabold text-(--pb-focus-ink)">
                  {gettext("Set it up step by step")}
                </span>
                <span class="block text-[10.5px] font-medium leading-[1.4] text-(--pb-text-2)">
                  {gettext("Pick your agent, sign in, copy one line, test it.")}
                </span>
              </span>
              <button
                type="button"
                id="pb-agents-connect-start"
                phx-click={JS.push("agent_connect", value: %{do: "open"})}
                class="inline-flex h-7 flex-none cursor-pointer items-center rounded-[9px] bg-(--pb-focus) px-2.5 text-[11.5px] font-bold text-white max-[640px]:h-11"
              >
                {gettext("Start")}
              </button>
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
              <.choices
                :if={entry[:choices]}
                id={"pb-agents-connect-#{index}"}
                choices={entry.choices}
              />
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
        </div>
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

  @doc "One block of an agent's setup: its title, the lines as code, and Copy."
  def code(assigns) do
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

  attr(:pick, :atom,
    default: :none,
    doc: "`:unpicked` where there is an assistant to pick (`MishkaCmsBuilder.Assistant.pick/3`)"
  )

  @doc "The empty state: an icon, that no assistant is connected, and what one will do."
  def empty(assigns) do
    assigns = assign(assigns, note: note(assigns.kind), pick?: pick?(assigns))

    ~H"""
    <div
      id="pb-kind-assistant"
      data-pick={@pick}
      class="flex flex-[1_0_auto] flex-col items-center justify-center gap-2.5 px-7 py-10 text-center"
    >
      <span class="grid size-12 place-items-center rounded-[14px] border border-(--pb-border) bg-(--pb-subtle) text-(--pb-text-faint)">
        <Panels.icon name={:sparkle} size={20} />
      </span>
      <p class="m-0 mt-1 font-['Space_Grotesk'] text-[14px] font-bold text-(--pb-text)">
        {title(@pick)}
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
        :if={@pick?}
        id="pb-kind-assistant-pick"
        href={Assistant.settings_path()}
        class="mt-1 inline-flex h-8 items-center gap-1.5 rounded-[9px] border border-(--pb-border) bg-(--pb-float) px-3 text-[12px] font-semibold text-(--pb-focus) hover:bg-(--pb-focus-soft)"
      >
        {gettext("Pick this site's assistant")}
      </a>
    </div>
    """
  end

  defp title(:unpicked), do: gettext("This site has not picked an assistant")
  defp title(_none), do: gettext("No assistant is connected")

  defp pick?(%{pick: :unpicked, current_user: person}), do: Assistant.picks?(person)
  defp pick?(_assigns), do: false

  defp note(nil), do: note(:error)

  defp note(kind) when is_atom(kind) and kind != :error,
    do: note(Info.chrome_assistant_note(kind))

  defp note({:ok, text}), do: Gettext.gettext(MishkaCmsCore.Gettext, text)

  defp note(:error),
    do: gettext("Once one is connected, it will help you build and change this from a sentence.")
end
