# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.AgentConnect do
  @moduledoc """
  The "Connect an agent" dialog of every editor (a page, a layout, an error page, a component and
  each editor kind's record), and the decision cards agents raised on the open document, answered
  in the Assistant tab. What they draw comes from `MishkaCmsBuilder.AgentConnect`'s events; their
  state and presses are `MishkaCmsBuilderWeb.Live.PageAgents`'s.

  The dialog has four steps: turn agents on (the banner's own switch, `toggle_agents`), pick the
  agent, sign in through the browser or make a key here (shown once, with Copy), then copy the
  agent's setup and test it, which turns "Connected" live. Tips that hold here sit where they
  matter. With no package that connects agents it says so, with Close alone.

  It opens and moves between steps with short transitions (`Phoenix.LiveView.JS`, 200 ms, none
  under `prefers-reduced-motion`), keeps the focus inside (`focus_wrap/1`), and closes on Escape,
  its close button or "Done". At 640 px and below it is a full-screen sheet.

  ## Test ids

  `pb-connect` (the dialog, `data-step`), `pb-connect-close`, `pb-connect-steps` (each step
  `data-role="pb-connect-stepper"`), `pb-connect-switch`, `pb-connect-agent-<key>`,
  `pb-connect-way-browser`, `pb-connect-way-key`, `pb-connect-make-key`, `pb-connect-key-token`,
  `pb-connect-key-error`, `pb-connect-setup` (the blocks to copy), `pb-connect-test`,
  `pb-connect-status` (`data-state` `waiting`, `signed_in`, `called` or `working`),
  `pb-connect-tip-<key>`, `pb-connect-none`, `pb-connect-back`, `pb-connect-next`,
  `pb-connect-done`. The cards are `pb-agent-cards`, each `pb-agent-card-<id>` with
  `pb-agent-card-approve-<id>`, `pb-agent-card-reject-<id>` and its refusal form
  `pb-agent-card-refusal-<id>`; `pb-agent-card-said` says how the last answer went.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilderWeb.Live.{KindAssistant, Panels}
  alias Phoenix.LiveView.JS

  attr(:card, :map, required: true, doc: "the agents card (`PageAgents.assign_card/4`)")

  attr(:connect, :map,
    required: true,
    doc: "the dialog's state (`PageAgents`'s `:agent_connect`)"
  )

  @doc "The dialog, drawn while it is open."
  def dialog(%{connect: %{open?: true}} = assigns) do
    assigns =
      assign(assigns,
        guide: assigns.card[:guide],
        agent: agent(assigns.card[:guide], assigns.connect.agent)
      )

    ~H"""
    <div
      id="pb-connect"
      data-pb-modal
      data-step={@connect.step}
      phx-window-keydown={close()}
      phx-key="Escape"
      class="fixed inset-0 z-[95] flex items-center justify-center bg-(--pb-scrim)/[.32] px-4 py-6 backdrop-blur-[1.5px] max-[640px]:items-stretch max-[640px]:p-0"
    >
      <.focus_wrap
        id="pb-connect-box"
        phx-click-away={is_nil(@connect.key) && close()}
        role="dialog"
        aria-modal="true"
        aria-labelledby="pb-connect-title"
        phx-mounted={
          JS.transition(
            {moves(), "opacity-0 translate-y-1.5 scale-[.985]",
             "opacity-100 translate-y-0 scale-100"},
            time: 200
          )
        }
        class="flex max-h-[calc(100dvh-48px)] w-[min(600px,100%)] flex-col overflow-hidden rounded-[18px] bg-(--pb-float) shadow-[0_24px_60px_rgba(23,22,26,.22),0_2px_6px_rgba(23,22,26,.08)] max-[640px]:max-h-none max-[640px]:w-full max-[640px]:rounded-none"
      >
        <div class="flex items-start gap-3 px-5 pt-[18px] pb-3">
          <span class="grid size-9 flex-none place-items-center rounded-[11px] bg-(--pb-focus-soft) text-(--pb-focus)">
            <Panels.icon name={:bot} size={18} />
          </span>
          <div class="min-w-0 flex-1">
            <h2
              id="pb-connect-title"
              class="m-0 font-['Space_Grotesk'] text-[17px] leading-[1.3] font-bold text-(--pb-text)"
            >
              {gettext("Connect an agent")}
            </h2>
            <p class="m-0 mt-0.5 text-[12px] font-medium text-(--pb-text-3)">
              {(@guide && gettext("About two minutes. You stay in this editor.")) ||
                gettext("Nothing to connect to on this site yet.")}
            </p>
          </div>
          <button
            type="button"
            id="pb-connect-close"
            aria-label={gettext("Close")}
            phx-click={close()}
            class="grid size-[30px] flex-none cursor-pointer place-items-center rounded-[9px] border border-(--pb-border) text-(--pb-text-3) hover:bg-(--pb-subtle) max-[640px]:size-11"
          >
            <Panels.icon name={:close} size={14} />
          </button>
        </div>

        <.none :if={is_nil(@guide)} />

        <div :if={@guide} class="flex min-h-0 flex-1 flex-col">
          <.stepper step={@connect.step} agent={@agent} connect={@connect} on?={@card.on?} />
          <div class="min-h-0 flex-1 overflow-y-auto px-5 pt-1 pb-[18px]">
            <div
              id={"pb-connect-step-#{@connect.step}"}
              phx-mounted={
                JS.transition({moves(), "opacity-0 translate-y-1", "opacity-100 translate-y-0"},
                  time: 200
                )
              }
              class="flex flex-col gap-3"
            >
              <.turn_on :if={@connect.step == 1} card={@card} guide={@guide} />
              <.pick :if={@connect.step == 2} guide={@guide} agent={@agent} />
              <.sign_in :if={@connect.step == 3} guide={@guide} agent={@agent} connect={@connect} />
              <.setup
                :if={@connect.step == 4}
                guide={@guide}
                agent={@agent}
                connect={@connect}
                section={@card[:section]}
              />
            </div>
          </div>
          <.footer step={@connect.step} />
        </div>
      </.focus_wrap>
    </div>
    """
  end

  def dialog(assigns), do: ~H""

  defp close do
    JS.hide(
      to: "#pb-connect-box",
      time: 200,
      transition:
        {"transition duration-200 ease-in motion-reduce:transition-none", "opacity-100",
         "opacity-0 translate-y-1"}
    )
    |> JS.push("agent_connect", value: %{do: "close"})
  end

  defp moves, do: "transition duration-200 ease-out motion-reduce:transition-none"

  defp push(what, values \\ %{}), do: JS.push("agent_connect", value: Map.put(values, :do, what))

  defp none(assigns) do
    ~H"""
    <div id="pb-connect-none" class="flex flex-col items-center gap-2.5 px-8 pt-6 pb-7 text-center">
      <span class="grid size-[46px] place-items-center rounded-[14px] bg-(--pb-subtle) text-(--pb-text-3)">
        <Panels.icon name={:link} size={22} />
      </span>
      <p class="m-0 font-['Space_Grotesk'] text-[15px] font-bold text-(--pb-text)">
        {gettext("No MCP hub on this site")}
      </p>
      <p class="m-0 max-w-[420px] text-[12px] leading-[1.6] font-medium text-(--pb-text-2)">
        {gettext(
          "An agent connects to an editor through an MCP hub plugin. None is installed here, so there is no address to give your agent. Whoever runs this CMS can install one."
        )}
      </p>
      <button
        type="button"
        phx-click={close()}
        class="mt-2 inline-flex h-8 cursor-pointer items-center rounded-[10px] bg-(--pb-focus) px-3.5 text-[12px] font-bold text-white max-[640px]:h-11"
      >
        {gettext("Close")}
      </button>
    </div>
    """
  end

  attr(:step, :integer, required: true)
  attr(:agent, :map, default: nil)
  attr(:connect, :map, required: true)
  attr(:on?, :boolean, required: true)

  defp stepper(assigns) do
    assigns =
      assign(assigns, :steps, Enum.map(1..4, &{&1, state(&1, assigns), step_label(&1, assigns)}))

    ~H"""
    <ol id="pb-connect-steps" class="m-0 flex list-none gap-1.5 px-5 pb-3.5">
      <li :for={{number, state, label} <- @steps} class="min-w-0 flex-1">
        <button
          type="button"
          data-role="pb-connect-stepper"
          data-state={state}
          aria-current={(state == :now && "step") || nil}
          phx-click={push("step", %{to: number})}
          class="group flex w-full cursor-pointer flex-col gap-1.5 text-left max-[640px]:min-h-11"
        >
          <span class="block h-1 rounded-full bg-(--pb-border) group-data-[state=done]:bg-(--pb-success-solid) group-data-[state=now]:bg-(--pb-focus)" />
          <span class="truncate text-[10.5px] font-bold text-(--pb-text-faint) group-data-[state=done]:text-(--pb-success) group-data-[state=now]:text-(--pb-focus)">
            {(state == :done && "✓ ") || "#{number} "}{label}
          </span>
        </button>
      </li>
    </ol>
    """
  end

  defp state(number, %{step: step, connect: connect}) do
    cond do
      done?(number, step, connect) -> :done
      number == step -> :now
      true -> :next
    end
  end

  defp step_label(1, %{on?: true}), do: gettext("On")
  defp step_label(1, _assigns), do: gettext("Turn on")
  defp step_label(2, %{step: step, agent: %{label: label}}) when step > 2, do: label
  defp step_label(2, _assigns), do: gettext("Your agent")
  defp step_label(3, %{step: 4, connect: connect}), do: way_label(connect)
  defp step_label(3, _assigns), do: gettext("Sign in")

  defp step_label(4, %{connect: connect}),
    do: (connected?(connect) && gettext("Connected")) || gettext("Copy and test")

  defp done?(4, _step, connect), do: connected?(connect)
  defp done?(number, step, _connect), do: number < step

  defp connected?(%{test: %{status: %{}}}), do: true
  defp connected?(_connect), do: false

  defp way_label(%{way: :key, key: %{}}), do: gettext("A key")
  defp way_label(_connect), do: gettext("Browser")

  attr(:card, :map, required: true)
  attr(:guide, :map, required: true)

  defp turn_on(assigns) do
    ~H"""
    <div class="flex items-center gap-3 rounded-[14px] border border-(--pb-border) p-3.5">
      <div class="min-w-0 flex-1">
        <p class="m-0 text-[13.5px] font-bold text-(--pb-text)">
          {gettext("Let agents work on this")}
        </p>
        <p class="m-0 mt-0.5 text-[11.5px] leading-[1.5] font-medium text-(--pb-text-2)">
          {gettext(
            "They change a draft only. Each change is one undo step in History, and Publish stays yours."
          )}
        </p>
      </div>
      <button
        type="button"
        id="pb-connect-switch"
        role="switch"
        aria-checked={to_string(@card.on?)}
        aria-label={gettext("Let agents work on this")}
        phx-click="toggle_agents"
        class="grid flex-none cursor-pointer place-items-center max-[640px]:size-11"
      >
        <span class={[
          "relative block h-[26px] w-[46px] rounded-full transition-colors motion-reduce:transition-none",
          (@card.on? && "bg-(--pb-focus)") || "bg-(--pb-border)"
        ]}>
          <span class={[
            "absolute top-[3px] size-5 rounded-full bg-white shadow transition-[left] motion-reduce:transition-none",
            (@card.on? && "left-[23px]") || "left-[3px]"
          ]} />
        </span>
      </button>
    </div>
    <div class="grid grid-cols-3 gap-2 max-[640px]:grid-cols-1">
      <.fact
        title={gettext("Drafts only")}
        text={gettext("The live document changes only when you publish.")}
      />
      <.fact
        title={gettext("Undo any step")}
        text={gettext("Every agent change is a step in History.")}
      />
      <.fact
        title={gettext("Off any time")}
        text={gettext("Turn it off and every call is refused at once.")}
      />
    </div>
    <.tips tips={@guide.tips} keys={["asks_first", "person_only"]} />
    """
  end

  attr(:title, :string, required: true)
  attr(:text, :string, required: true)

  defp fact(assigns) do
    ~H"""
    <div class="rounded-[12px] bg-(--pb-subtle) p-2.5 text-[11px] leading-[1.45] font-medium text-(--pb-text-2)">
      <b class="mb-0.5 block text-[12px] text-(--pb-text)">{@title}</b>
      {@text}
    </div>
    """
  end

  attr(:guide, :map, required: true)
  attr(:agent, :map, default: nil)

  defp pick(assigns) do
    ~H"""
    <p class="m-0 text-[12.5px] font-bold text-(--pb-text)">{gettext("Which agent do you use?")}</p>
    <div
      role="radiogroup"
      aria-label={gettext("Your agent")}
      class="grid grid-cols-5 gap-2 max-[640px]:grid-cols-2"
    >
      <button
        :for={agent <- @guide.agents}
        type="button"
        role="radio"
        id={"pb-connect-agent-#{agent.key}"}
        aria-checked={to_string(@agent && @agent.key == agent.key)}
        phx-click={push("agent", %{key: agent.key})}
        class="flex cursor-pointer flex-col items-center gap-2 rounded-[13px] border border-(--pb-border) bg-(--pb-float) px-2 py-3 text-[11.5px] font-bold text-(--pb-text-2) hover:border-(--pb-focus-line-3) aria-checked:border-(--pb-focus) aria-checked:bg-(--pb-focus-soft) aria-checked:text-(--pb-focus) aria-checked:shadow-[0_0_0_3px_rgba(109,105,230,.12)] max-[640px]:min-h-12 max-[640px]:flex-row max-[640px]:justify-start"
      >
        <span class="grid size-[34px] flex-none place-items-center rounded-[11px] bg-(--pb-subtle) font-['Space_Grotesk'] text-[12px] font-bold">
          {initials(agent.label)}
        </span>
        <span class="min-w-0 truncate">{agent.label}</span>
      </button>
    </div>
    <div class="flex items-center gap-2.5 rounded-[12px] border border-dashed border-(--pb-border-dashed) px-3 py-2.5 text-[11.5px] font-medium text-(--pb-text-2)">
      <span class="min-w-0 flex-1">
        {gettext("It connects to the {$mcp} MCP.", mcp: @guide.mcp.label)} {@guide.mcp.about}
      </span>
      <code class="flex-none rounded-[6px] bg-(--pb-focus-soft) px-1.5 py-0.5 font-['JetBrains_Mono',monospace] text-[11px] text-(--pb-focus)">
        {path(@guide.mcp.address)}
      </code>
    </div>
    <.tips tips={@guide.tips} keys={["acts_as_you"]} />
    """
  end

  attr(:guide, :map, required: true)
  attr(:agent, :map, default: nil)
  attr(:connect, :map, required: true)

  defp sign_in(assigns) do
    assigns = assign(assigns, :may?, assigns.guide.key == :ok)

    ~H"""
    <div role="radiogroup" aria-label={gettext("How it signs in")} class="flex flex-col gap-2">
      <.way
        id="pb-connect-way-browser"
        on?={@connect.way == :browser}
        title={gettext("Sign in through the browser")}
        badge={gettext("Recommended")}
        text={
          gettext(
            "{$agent} opens this site in your browser and you approve it once. No key to copy or keep.",
            agent: (@agent && @agent.label) || gettext("Your agent")
          )
        }
        click={push("way", %{way: "browser"})}
      />
      <.way
        id="pb-connect-way-key"
        on?={@connect.way == :key}
        disabled={not @may?}
        title={gettext("Make a key here")}
        text={key_text(@guide.key, @guide.mcp.label)}
        click={push("way", %{way: "key"})}
      />
    </div>

    <div :if={@connect.way == :key and @may? and is_nil(@connect.key)} class="flex items-center gap-2">
      <button
        type="button"
        id="pb-connect-make-key"
        phx-click={push("key")}
        phx-disable-with={gettext("Making the key…")}
        class="inline-flex h-8 cursor-pointer items-center gap-1.5 rounded-[10px] bg-(--pb-focus) px-3.5 text-[12px] font-bold text-white max-[640px]:h-11"
      >
        <Panels.icon name={:key} size={13} />
        {gettext("Make the key")}
      </button>
      <span class="text-[11px] font-medium text-(--pb-text-3)">
        {gettext("It is shown once, right after this.")}
      </span>
    </div>

    <p
      :if={@connect.key_error}
      id="pb-connect-key-error"
      role="alert"
      class="m-0 rounded-[11px] bg-(--pb-danger-soft) px-3 py-2 text-[11.5px] leading-[1.5] font-semibold text-(--pb-danger)"
    >
      {@connect.key_error}
    </p>

    <div :if={@connect.key} class="flex flex-col gap-2.5">
      <div class="flex items-center gap-2.5 rounded-[12px] bg-(--pb-code) px-3 py-2.5">
        <span
          id="pb-connect-key-token"
          class="min-w-0 flex-1 font-['JetBrains_Mono',monospace] text-[12px] text-(--pb-code-text-bright) [overflow-wrap:anywhere]"
        >
          {@connect.key.token}
        </span>
        <.copy text={@connect.key.token} dark />
      </div>
      <p class="m-0 flex flex-wrap gap-x-3.5 gap-y-1 text-[11px] font-semibold text-(--pb-text-3)">
        <span>{gettext("Named")} <b class="text-(--pb-text)">{@connect.key.name}</b></span>
        <span>
          {gettext("May")}
          <b class="text-(--pb-text)">
            {(@connect.key.read_only && gettext("read only")) || gettext("change things")}
          </b>
        </span>
        <span :if={@connect.key.ends_at}>
          {gettext("Ends")}
          <b class="text-(--pb-text)">{Calendar.strftime(@connect.key.ends_at, "%-d %b %Y")}</b>
        </span>
      </p>
      <.tip
        key="never_in_repo"
        tone={:warn}
        text={gettext("Shown once. Keep it where your agent keeps secrets, never in a repository.")}
      />
      <.tip key="key_acts_as_you" tone={:info} text={gettext("Your key acts as you.")} />
    </div>

    <.tips tips={@guide.tips} keys={["read_only"]} />
    """
  end

  defp key_text(:ok, mcp),
    do:
      gettext(
        "A key for you on the {$mcp} MCP, shown once. For a script, CI, or an agent with no browser.",
        mcp: mcp
      )

  defp key_text({:refused, sentence}, _mcp) when is_binary(sentence), do: sentence
  defp key_text(_refused, _mcp), do: gettext("You may not make keys here.")

  attr(:id, :string, required: true)
  attr(:on?, :boolean, required: true)
  attr(:disabled, :boolean, default: false)
  attr(:title, :string, required: true)
  attr(:badge, :string, default: nil)
  attr(:text, :string, required: true)
  attr(:click, JS, required: true)

  defp way(assigns) do
    ~H"""
    <button
      type="button"
      role="radio"
      id={@id}
      aria-checked={to_string(@on?)}
      disabled={@disabled}
      phx-click={@click}
      class="group flex cursor-pointer items-start gap-2.5 rounded-[14px] border border-(--pb-border) px-3.5 py-3 text-left aria-checked:border-(--pb-focus) aria-checked:bg-(--pb-focus-soft-2) aria-checked:shadow-[0_0_0_3px_rgba(109,105,230,.10)] disabled:cursor-not-allowed disabled:opacity-60"
    >
      <span class="mt-0.5 size-4 flex-none rounded-full border-2 border-(--pb-border-strong) group-aria-checked:border-[5px] group-aria-checked:border-(--pb-focus)" />
      <span class="min-w-0">
        <span class="flex items-center gap-2 text-[13px] font-bold text-(--pb-text)">
          {@title}
          <span
            :if={@badge}
            class="rounded-full bg-(--pb-success-soft) px-2 py-0.5 text-[9.5px] font-extrabold tracking-[.04em] text-(--pb-success) uppercase"
          >
            {@badge}
          </span>
        </span>
        <span class="mt-0.5 block text-[11.5px] leading-[1.5] font-medium text-(--pb-text-2)">{@text}</span>
      </span>
    </button>
    """
  end

  attr(:guide, :map, required: true)
  attr(:agent, :map, default: nil)
  attr(:connect, :map, required: true)
  attr(:section, :string, default: nil)

  defp setup(assigns) do
    assigns = assign(assigns, :blocks, blocks(assigns.connect, assigns.agent))

    ~H"""
    <p
      :if={@connect.way == :key and is_nil(@connect.key)}
      class="m-0 rounded-[11px] bg-(--pb-warning-soft) px-3 py-2 text-[11.5px] font-semibold text-(--pb-warning)"
    >
      {gettext(
        "No key was made yet, so these lines sign in through the browser. Make a key in step 3 to use one."
      )}
    </p>
    <div id="pb-connect-setup" class="flex flex-col gap-2.5">
      <div :for={block <- @blocks} data-role="pb-connect-block">
        <KindAssistant.code
          :if={!block[:note]}
          title={block[:title]}
          sub={block[:sub]}
          text={block.text}
        />
        <p
          :if={block[:note]}
          class="m-0 rounded-[9px] bg-(--pb-subtle) px-2.5 py-2 text-[11px] leading-[1.55] font-medium text-(--pb-text-3)"
        >
          {block.text}
        </p>
      </div>
    </div>
    <.test connect={@connect} agent={@agent} />
    <.tips tips={@guide.tips} keys={["asks_first", "person_only"]} />
    <.tip
      :if={@section == "component"}
      key="component_unsaved"
      tone={:info}
      text={gettext("A component's changes stay unsaved until you press Publish.")}
    />
    """
  end

  defp blocks(%{way: :key, key: %{blocks: [_ | _] = blocks}}, _agent), do: blocks
  defp blocks(_connect, %{browser: blocks}), do: blocks
  defp blocks(_connect, _agent), do: []

  attr(:connect, :map, required: true)
  attr(:agent, :map, default: nil)

  defp test(assigns) do
    assigns =
      assign(assigns, :label, (assigns.agent && assigns.agent.label) || gettext("your agent"))

    ~H"""
    <div
      id="pb-connect-test"
      class={[
        "flex flex-col gap-2.5 rounded-[14px] border p-3",
        (connected?(@connect) && "border-(--pb-success-line) bg-(--pb-success-soft-2)") ||
          "border-(--pb-border)"
      ]}
    >
      <div :if={is_nil(@connect.test)} class="flex items-center gap-2.5">
        <span class="min-w-0 flex-1 text-[12px] font-semibold text-(--pb-text-2)">
          {gettext("Copied it into {$agent}? Test that it reaches this editor.", agent: @label)}
        </span>
        <button
          type="button"
          phx-click={push("test")}
          class="inline-flex h-8 flex-none cursor-pointer items-center rounded-[10px] bg-(--pb-focus) px-3.5 text-[12px] font-bold text-white max-[640px]:h-11"
        >
          {gettext("Test the connection")}
        </button>
      </div>

      <div
        :if={@connect.test}
        id="pb-connect-status"
        data-state={status_state(@connect.test)}
        aria-live="polite"
        class="flex items-center gap-2.5"
      >
        <span
          :if={!connected?(@connect)}
          class="size-2.5 flex-none animate-pulse rounded-full bg-(--pb-focus) motion-reduce:animate-none"
        />
        <span
          :if={connected?(@connect)}
          class="grid size-[26px] flex-none place-items-center rounded-full bg-(--pb-success-solid) text-white"
        >
          <Panels.icon name={:check} size={14} />
        </span>
        <span class="min-w-0 flex-1">
          <span class={[
            "block text-[12.5px] font-bold",
            (connected?(@connect) && "text-(--pb-success)") || "text-(--pb-text)"
          ]}>
            {status_title(@connect.test, @label)}
          </span>
          <span class="block text-[11px] font-medium text-(--pb-text-3)">{status_sub(@connect.test)}</span>
        </span>
        <button
          :if={!connected?(@connect)}
          type="button"
          phx-click={push("stop")}
          class="inline-flex h-7 flex-none cursor-pointer items-center rounded-[9px] px-2.5 text-[11.5px] font-bold text-(--pb-text-2) hover:bg-(--pb-subtle) max-[640px]:h-11"
        >
          {gettext("Stop")}
        </button>
      </div>

      <div
        :if={@connect.test && !connected?(@connect)}
        class="flex items-center gap-2 rounded-[9px] bg-(--pb-subtle) px-2.5 py-2 text-[11.5px] text-(--pb-text-2)"
      >
        <span class="min-w-0 flex-1">
          {gettext("Then ask it:")} <b class="text-(--pb-text)">{ask()}</b>
        </span>
        <.copy text={ask()} />
      </div>
    </div>
    """
  end

  defp ask, do: gettext("Read the document open in my editor and tell me its parts.")

  defp status_state(%{status: %{state: state}}), do: to_string(state)
  defp status_state(_waiting), do: "waiting"

  defp status_title(%{status: %{state: _state, name: name}}, _label) when is_binary(name),
    do: gettext("Connected: {$agent}", agent: name)

  defp status_title(%{status: %{state: _state}}, label),
    do: gettext("Connected: {$agent}", agent: label)

  defp status_title(_waiting, label),
    do: gettext("Waiting for {$agent}'s first call", agent: label)

  defp status_sub(%{status: %{state: :working}}),
    do: gettext("It is working on this document now.")

  defp status_sub(%{status: %{state: :signed_in}}),
    do: gettext("It signed in. Its changes show here as they land.")

  defp status_sub(%{status: %{state: :called}}), do: gettext("Its first call reached the hub.")

  defp status_sub(_waiting),
    do: gettext("This turns green by itself when it calls. Nothing is asked again.")

  attr(:step, :integer, required: true)

  defp footer(assigns) do
    ~H"""
    <div class="flex items-center gap-2 border-t border-(--pb-border) bg-(--pb-subtle) px-5 py-3 max-[640px]:pb-5">
      <span class="min-w-0 flex-1 text-[11px] font-semibold text-(--pb-text-3) max-[640px]:hidden">
        {gettext("Step {$step} of 4", step: @step)}
      </span>
      <button
        :if={@step > 1}
        type="button"
        id="pb-connect-back"
        phx-click={push("step", %{to: @step - 1})}
        class="inline-flex h-8 cursor-pointer items-center rounded-[10px] px-3.5 text-[12px] font-bold text-(--pb-text-2) hover:bg-(--pb-float) max-[640px]:h-11 max-[640px]:flex-1 max-[640px]:justify-center max-[640px]:border max-[640px]:border-(--pb-border)"
      >
        {gettext("Back")}
      </button>
      <button
        :if={@step < 4}
        type="button"
        id="pb-connect-next"
        phx-click={push("step", %{to: @step + 1})}
        class="inline-flex h-8 cursor-pointer items-center rounded-[10px] bg-(--pb-focus) px-3.5 text-[12px] font-bold text-white max-[640px]:h-11 max-[640px]:flex-1 max-[640px]:justify-center"
      >
        {next_label(@step)}
      </button>
      <button
        :if={@step == 4}
        type="button"
        id="pb-connect-done"
        phx-click={close()}
        class="inline-flex h-8 cursor-pointer items-center rounded-[10px] bg-(--pb-focus) px-3.5 text-[12px] font-bold text-white max-[640px]:h-11 max-[640px]:flex-1 max-[640px]:justify-center"
      >
        {gettext("Done")}
      </button>
    </div>
    """
  end

  defp next_label(1), do: gettext("Next: your agent")
  defp next_label(2), do: gettext("Next: sign in")
  defp next_label(_three), do: gettext("Next: copy the setup")

  attr(:tips, :list, required: true)
  attr(:keys, :list, required: true)

  defp tips(assigns) do
    ~H"""
    <.tip :for={tip <- @tips} :if={tip.key in @keys} key={tip.key} tone={tip.tone} text={tip.text} />
    """
  end

  attr(:key, :string, required: true)
  attr(:tone, :atom, required: true)
  attr(:text, :string, required: true)

  defp tip(assigns) do
    ~H"""
    <p
      id={"pb-connect-tip-#{@key}"}
      data-tone={@tone}
      class={[
        "m-0 flex items-start gap-2 rounded-[11px] px-3 py-2 text-[11.5px] leading-[1.5] font-semibold",
        tone_class(@tone)
      ]}
    >
      <Panels.icon name={tone_icon(@tone)} size={13} class="mt-px flex-none" />
      <span>{@text}</span>
    </p>
    """
  end

  defp tone_class(:warn),
    do: "border border-(--pb-warning-line) bg-(--pb-warning-soft) text-(--pb-warning)"

  defp tone_class(:bad), do: "bg-(--pb-danger-soft) text-(--pb-danger)"
  defp tone_class(_info), do: "bg-(--pb-focus-soft) text-(--pb-focus-ink)"

  defp tone_icon(:warn), do: :shield
  defp tone_icon(:bad), do: :lock
  defp tone_icon(_info), do: :tip

  attr(:text, :string, required: true)
  attr(:dark, :boolean, default: false)

  defp copy(assigns) do
    ~H"""
    <button
      type="button"
      data-role="pb-connect-copy"
      phx-click={
        JS.dispatch("mishka:copy", detail: %{text: @text}) |> JS.transition("pb-copied", time: 1500)
      }
      class={[
        "group inline-flex h-7 flex-none cursor-pointer items-center gap-1 rounded-[8px] border px-2.5 text-[11px] font-bold max-[640px]:h-11 max-[640px]:px-3",
        (@dark && "border-(--pb-code-raised) bg-(--pb-code-raised) text-(--pb-code-text-bright)") ||
          "border-(--pb-border) bg-(--pb-float) text-(--pb-text-2) hover:bg-(--pb-subtle)"
      ]}
    >
      <Panels.icon name={:copy} size={11} class="group-[.pb-copied]:hidden" />
      <Panels.icon name={:check} size={11} class="hidden group-[.pb-copied]:inline" />
      <span class="group-[.pb-copied]:hidden">{gettext("Copy")}</span>
      <span class="hidden group-[.pb-copied]:inline">{gettext("Copied")}</span>
    </button>
    """
  end

  attr(:connect, :map, required: true, doc: "the dialog's state, which holds the cards")

  @doc """
  The decision cards agents raised on this document that the person may answer.

  Each opens with a plain sentence ("Claude Code wants to read this page"), then who asks and
  when, an icon to its own page in a new tab when the answering package gives one, and the call's
  raw arguments in a "Details" disclosure, closed at first. A card with a `locked` sentence (the
  person may not answer it) shows that sentence with a small lock instead of Approve, Reject and
  the refusal form, and still counts in "Waiting for you". Approve answers at once; Reject opens
  the refusal in place (the kind of reason and the person's words, which a refusal needs). An
  answered card keeps its place and shows the answer for `MishkaCmsBuilderWeb.Live.PageAgents.settle_ms/0`,
  then folds away, and the whole block with the last one (`phx-remove`, 200 ms, none under
  reduced motion). Drawn while there is a card.
  """
  def cards(%{connect: %{cards: []}} = assigns), do: ~H""

  def cards(assigns) do
    assigns =
      assign(
        assigns,
        :waiting,
        Enum.count(assigns.connect.cards, &(not settled?(assigns.connect, &1)))
      )

    ~H"""
    <section
      id="pb-agent-cards"
      aria-labelledby="pb-agent-cards-title"
      phx-remove={fold()}
      class="mx-3 mt-3 mb-1 flex flex-col gap-2 overflow-hidden rounded-[16px] border border-(--pb-warning-line) bg-(--pb-warning-soft-2) p-2.5"
    >
      <p
        id="pb-agent-cards-title"
        class="m-0 flex items-center gap-1.5 px-1 text-[10.5px] font-extrabold tracking-[.04em] text-(--pb-warning) uppercase"
      >
        {gettext("Waiting for you")}
        <span
          :if={@waiting > 0}
          class="rounded-full bg-(--pb-warning-solid) px-1.5 text-[10px] tracking-normal text-white"
        >
          {@waiting}
        </span>
      </p>
      <article
        :for={card <- @connect.cards}
        id={"pb-agent-card-#{card.id}"}
        data-role="pb-agent-card"
        data-state={(settled?(@connect, card) && "answered") || "waiting"}
        phx-remove={fold()}
        class="flex flex-col gap-1.5 overflow-hidden rounded-[12px] border border-(--pb-warning-line) bg-(--pb-float) p-2.5"
      >
        <div class="flex items-start gap-1.5">
          <span class="grid size-5 flex-none place-items-center rounded-[6px] bg-(--pb-focus-soft) font-['Space_Grotesk'] text-[9px] font-bold text-(--pb-focus)">
            {initials(card.who || card.agent || gettext("Agent"))}
          </span>
          <p class="m-0 min-w-0 flex-1 text-[11px] leading-5 font-semibold text-(--pb-text-3)">
            <span data-role="pb-agent-card-who" class="[overflow-wrap:anywhere]">
              {card.who || card.agent || gettext("An agent")}
            </span>
            <span :if={Panels.ago(card.asked_at) != ""} aria-hidden="true"> · </span>
            <time
              :if={Panels.ago(card.asked_at) != ""}
              data-role="pb-agent-card-asked"
              datetime={DateTime.to_iso8601(card.asked_at)}
              class="whitespace-nowrap"
            >
              {Panels.ago(card.asked_at)}
            </time>
          </p>
          <a
            :if={card[:open]}
            id={"pb-agent-card-open-#{card.id}"}
            href={card.open.href}
            target="_blank"
            rel="noopener"
            aria-label={card.open.label}
            title={card.open.label}
            class="grid size-6 flex-none place-items-center rounded-[7px] text-(--pb-text-3) hover:bg-(--pb-subtle) hover:text-(--pb-text) max-[640px]:size-11"
          >
            <Panels.icon name={:external} size={12} />
          </a>
        </div>
        <p
          data-role="pb-agent-card-said"
          class="m-0 text-[12.5px] leading-[1.4] font-bold text-(--pb-text)"
        >
          {card[:said] || card.title}
        </p>
        <div :if={(card.body && card.body != "") || card.tool} class="flex flex-col">
          <button
            type="button"
            id={"pb-agent-card-details-more-#{card.id}"}
            aria-expanded="false"
            aria-controls={"pb-agent-card-details-#{card.id}"}
            phx-click={
              JS.toggle_attribute({"data-open", ""}, to: "#pb-agent-card-details-#{card.id}")
              |> JS.toggle_attribute({"inert", ""}, to: "#pb-agent-card-details-#{card.id}")
              |> JS.toggle_attribute({"aria-expanded", "true", "false"})
            }
            class="group inline-flex w-fit cursor-pointer items-center gap-1 rounded-[6px] text-[10.5px] font-bold text-(--pb-text-3) hover:text-(--pb-text) max-[640px]:min-h-11"
          >
            <Panels.icon
              name={:chevron}
              size={10}
              class="transition-transform duration-200 group-aria-expanded:rotate-90 motion-reduce:transition-none"
            />
            {gettext("Details")}
          </button>
          <div
            id={"pb-agent-card-details-#{card.id}"}
            inert
            class="grid grid-rows-[0fr] opacity-0 transition-all duration-200 ease-out data-open:grid-rows-[1fr] data-open:opacity-100 motion-reduce:transition-none"
          >
            <div class="min-h-0 overflow-hidden">
              <p
                data-role="pb-agent-card-body"
                class="m-0 mt-1 flex max-h-24 flex-col overflow-y-auto rounded-[8px] bg-(--pb-subtle) px-2 py-1.5 font-['JetBrains_Mono',monospace] text-[10.5px] leading-[1.55] text-(--pb-text-2) [overflow-wrap:anywhere]"
              >
                <span :if={card.tool}>{"tool: " <> card.tool}</span>
                <span :for={line <- String.split(card.body || "", "\n", trim: true)}>{line}</span>
              </p>
            </div>
          </div>
        </div>
        <p
          :if={settled?(@connect, card)}
          id={"pb-agent-card-said-#{card.id}"}
          role="status"
          data-tone={@connect.settled[card.id].tone}
          class={[
            "m-0 rounded-[9px] px-2.5 py-1.5 text-[11px] font-semibold transition-opacity duration-200 starting:opacity-0 motion-reduce:transition-none",
            (@connect.settled[card.id].tone == :ok && "bg-(--pb-success-soft) text-(--pb-success)") ||
              "bg-(--pb-danger-soft) text-(--pb-danger)"
          ]}
        >
          {@connect.settled[card.id].text}
        </p>
        <p
          :if={card[:locked] && not settled?(@connect, card)}
          id={"pb-agent-card-locked-#{card.id}"}
          data-role="pb-agent-card-locked"
          class="m-0 flex items-start gap-1.5 text-[11px] leading-[1.45] font-medium text-(--pb-text-3)"
        >
          <Panels.icon name={:lock} size={12} class="mt-0.5 flex-none" />
          <span class="[overflow-wrap:anywhere]">{card.locked}</span>
        </p>
        <.card_answer
          :if={is_nil(card[:locked]) and not settled?(@connect, card)}
          card={card}
          connect={@connect}
        />
      </article>
    </section>
    """
  end

  attr(:card, :map, required: true)
  attr(:connect, :map, required: true)

  defp card_answer(assigns) do
    ~H"""
    <div class="flex items-center gap-1.5">
      <button
        type="button"
        id={"pb-agent-card-approve-#{@card.id}"}
        phx-click={JS.push("agent_card_answer", value: %{card: @card.id, answer: "approve"})}
        phx-disable-with={gettext("Approving…")}
        class="inline-flex h-7 cursor-pointer items-center rounded-[9px] bg-(--pb-success-solid) px-2.5 text-[11.5px] font-bold text-white max-[640px]:h-11"
      >
        {gettext("Approve")}
      </button>
      <button
        type="button"
        id={"pb-agent-card-reject-#{@card.id}"}
        aria-expanded="false"
        aria-controls={"pb-agent-card-refusal-#{@card.id}"}
        phx-click={
          JS.toggle(
            to: "#pb-agent-card-refusal-#{@card.id}",
            display: "flex",
            in: {moves(), "opacity-0 -translate-y-1", "opacity-100 translate-y-0"},
            out: {moves(), "opacity-100", "opacity-0"},
            time: 200
          )
          |> JS.toggle_attribute({"aria-expanded", "true", "false"})
        }
        class="inline-flex h-7 cursor-pointer items-center rounded-[9px] border border-(--pb-border) bg-(--pb-float) px-2.5 text-[11.5px] font-bold text-(--pb-text-2) hover:bg-(--pb-subtle) max-[640px]:h-11"
      >
        {gettext("Reject")}
      </button>
    </div>
    <p class="m-0 text-[10.5px] font-medium text-(--pb-text-3)">
      {gettext("Approved, it runs once, the next time the agent asks.")}
    </p>
    <form
      id={"pb-agent-card-refusal-#{@card.id}"}
      phx-change="agent_card_note"
      phx-submit="agent_card_answer"
      class="hidden flex-col gap-1.5 border-t border-dashed border-(--pb-border-dashed) pt-2"
    >
      <input type="hidden" name="card" value={@card.id} />
      <input type="hidden" name="answer" value="reject" />
      <fieldset class="m-0 flex flex-wrap gap-1.5 border-0 p-0">
        <legend class="mb-1 text-[11px] font-bold text-(--pb-text)">{gettext("Why not?")}</legend>
        <label
          :for={{reason, index} <- Enum.with_index(@connect.reasons)}
          class="cursor-pointer rounded-[8px] border border-(--pb-border) bg-(--pb-float) px-2 py-1 text-[10.5px] font-bold text-(--pb-text-2) has-checked:border-(--pb-danger) has-checked:bg-(--pb-danger-soft) has-checked:text-(--pb-danger) max-[640px]:min-h-11 max-[640px]:content-center"
        >
          <input
            type="radio"
            name="reason_kind"
            value={reason.key}
            checked={picked?(@connect, @card.id, reason.key, index)}
            class="sr-only"
          />
          {reason.label}
        </label>
      </fieldset>
      <textarea
        name="note"
        rows="2"
        required
        maxlength="2000"
        aria-label={gettext("Why, in a few words")}
        placeholder={gettext("Why, in a few words. The agent reads it.")}
        class="rounded-[9px] border border-(--pb-border) bg-(--pb-float) px-2.5 py-1.5 text-[11.5px] text-(--pb-text)"
      ></textarea>
      <div class="flex items-center gap-1.5">
        <button
          type="submit"
          id={"pb-agent-card-refuse-#{@card.id}"}
          disabled={not MapSet.member?(@connect.noted, @card.id)}
          class="inline-flex h-7 cursor-pointer items-center rounded-[9px] bg-(--pb-danger-solid) px-2.5 text-[11.5px] font-bold text-white disabled:cursor-not-allowed disabled:opacity-50 max-[640px]:h-11"
        >
          {gettext("Reject")}
        </button>
        <button
          type="button"
          phx-click={
            JS.hide(to: "#pb-agent-card-refusal-#{@card.id}")
            |> JS.set_attribute({"aria-expanded", "false"},
              to: "#pb-agent-card-reject-#{@card.id}"
            )
          }
          class="inline-flex h-7 cursor-pointer items-center rounded-[9px] px-2.5 text-[11.5px] font-bold text-(--pb-text-2) hover:bg-(--pb-subtle) max-[640px]:h-11"
        >
          {gettext("Cancel")}
        </button>
      </div>
    </form>
    """
  end

  defp settled?(%{settled: settled}, %{id: id}), do: is_map_key(settled, id)

  # The reason the person picked stays picked through every redraw; the first one is picked at
  # first.
  defp picked?(connect, card_id, key, index) do
    case Map.get(connect[:picked] || %{}, card_id) do
      nil -> index == 0
      picked -> picked == key
    end
  end

  # An answered card, or the whole block with the last one, fades and folds as the page takes it
  # away; under reduced motion it goes at once.
  defp fold,
    do:
      JS.hide(
        transition:
          {"transition-all duration-200 ease-out motion-reduce:transition-none",
           "opacity-100 max-h-[40rem]", "opacity-0 max-h-0 p-0! my-0! border-0!"},
        time: 200
      )

  defp agent(%{agents: agents}, key),
    do: Enum.find(agents, &(&1.key == key)) || List.first(agents)

  defp agent(_guide, _key), do: nil

  defp initials(label) do
    label
    |> String.split(~r/[\s_-]+/, trim: true)
    |> Enum.map_join(&String.first/1)
    |> String.slice(0, 2)
    |> String.upcase()
  end

  defp path(address) do
    case URI.parse(address) do
      %URI{path: path} when is_binary(path) -> path
      _other -> address
    end
  end
end
