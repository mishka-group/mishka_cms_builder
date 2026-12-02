# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.Shell do
  @moduledoc """
  The editor's chrome that does not depend on what is being edited: the top bar's frame and its
  back link, saved state, zoom control and avatars; the resizable side panel and rail frames with
  their tabs, collapse rails and `PbGrip` handles; and the ⌘K command palette.

  Every part takes what it shows as attributes and sends plain events, so any editor can draw it
  around its own document. `MishkaCmsBuilderWeb.Live.Panels` fills these frames with the page
  editor's palette, inspector, layers and top bar controls, and
  `MishkaCmsBuilderWeb.Live.BuilderLive` draws the command palette.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.Presence
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsCore.Builder.Descriptor
  alias MishkaCmsCore.Sidebar

  slot(:inner_block, required: true)

  @doc """
  The 56px top bar. Its children are laid out in one row; the one that should give way when the
  screen is narrow carries `min-w-0 flex-1`, and every other one `flex-none`.
  """
  def top_bar(assigns) do
    ~H"""
    <header class="flex h-14 flex-none items-center gap-3.5 border-b border-[#e6e4de] bg-white px-4 max-[1060px]:gap-2 max-[1060px]:px-2.5">
      {render_slot(@inner_block)}
    </header>
    """
  end

  attr(:link, :map, required: true, doc: "the attributes of the `<.link>`, such as `navigate`")

  @doc "The back arrow at the start of the top bar."
  def back_link(assigns) do
    ~H"""
    <.link
      id="pb-back"
      {@link}
      class="grid size-[30px] flex-none place-items-center rounded-[9px] bg-[#f2f1ec] text-[#5c5a54] hover:text-[#4f4bcc]"
      title={gettext("Back")}
    >
      <Panels.icon name={:chevron} size={15} class="rotate-180" />
    </.link>
    """
  end

  attr(:dirty?, :boolean, default: false)
  attr(:title, :string, required: true, doc: "the saved state in words, read on hover")

  @doc "The saved-state dot: amber while there are unsaved changes, green once they are saved."
  def saved_state(assigns) do
    ~H"""
    <span
      title={@title}
      class={[
        "size-[5px] flex-none rounded-full",
        (@dirty? && "bg-[#cf8a24]") || "bg-[#1f9d6b]"
      ]}
    />
    """
  end

  attr(:id, :string, default: "pb-zoom")
  attr(:kind, :string, default: "single", doc: "the zoom `PbZoom` paints, as its `data-zoom`")
  attr(:zoom, :integer, required: true, doc: "the zoom the server holds, in percent")
  attr(:min, :integer, required: true)
  attr(:max, :integer, required: true)
  attr(:event, :string, required: true, doc: "the event `PbZoom` pushes once the clicks stop")

  @doc """
  The zoom row: out, the percent (which resets to 100%), in.

  Stepped in the browser by the `PbZoom` hook, which clamps every click to `min`..`max` and tells
  the server through `event` once the clicks stop; the server clamps what it is told with the same
  pair.
  """
  def zoom_control(assigns) do
    ~H"""
    <div
      id={@id}
      phx-hook="PbZoom"
      data-zoom={@kind}
      {%{"data-#{@kind}-zoom" => @zoom}}
      data-min={@min}
      data-max={@max}
      data-event={@event}
      class="flex items-center gap-1.5 px-2 py-2"
    >
      <span class="flex-1 text-[10.5px] font-bold uppercase tracking-[0.08em] text-[#6d6a63]">
        {gettext("Zoom")}
      </span>
      <button
        type="button"
        id={"#{@id}-out"}
        data-zoom-step="-10"
        title={gettext("Zoom out")}
        disabled={@zoom <= @min}
        class="grid size-[26px] place-items-center rounded-[7px] border border-[#ecebe6] bg-white text-[#5c5a54] hover:bg-[#f7f6f3] disabled:cursor-not-allowed disabled:text-[#c3c0b8]"
      >
        <Panels.icon name={:minus} size={13} />
      </button>
      <button
        type="button"
        id={"#{@id}-reset"}
        data-zoom-reset="100"
        class="h-[26px] min-w-12 rounded-[7px] border border-[#ecebe6] bg-[#faf9f6] font-['Space_Grotesk'] text-[11px] font-bold text-[#3a382f] hover:bg-[#f2f1ec]"
      >
        <span data-zoom-label={@kind}>{@zoom}%</span>
      </button>
      <button
        type="button"
        id={"#{@id}-in"}
        data-zoom-step="10"
        title={gettext("Zoom in")}
        disabled={@zoom >= @max}
        class="grid size-[26px] place-items-center rounded-[7px] border border-[#ecebe6] bg-white text-[#5c5a54] hover:bg-[#f7f6f3] disabled:cursor-not-allowed disabled:text-[#c3c0b8]"
      >
        <Panels.icon name={:plus} size={13} />
      </button>
    </div>
    """
  end

  attr(:current_user, :any, default: nil)
  attr(:editors, :list, default: [], doc: "everybody else in the session, from `Presence`")

  @doc """
  Who is in this session: you first, then up to two others and a "+N", each disc in its person's
  own colour and named on hover. Below 1180px the stack gives way to one chip that counts everybody.
  """
  def avatars(assigns) do
    ~H"""
    <div
      data-role="pb-avatars"
      id="pb-avatars"
      role="group"
      aria-label={avatars_title(@editors)}
      title={avatars_title(@editors)}
      class="ml-1 flex flex-none items-center max-[1180px]:hidden"
    >
      <span
        :for={chip <- avatars(@current_user, @editors)}
        role="img"
        aria-label={chip.name}
        title={chip.name}
        class={[
          "grid size-[26px] place-items-center rounded-full border-2 border-white font-['Space_Grotesk'] text-[10px] font-bold [&:not(:first-child)]:-ml-2",
          chip.tone
        ]}
      >
        {chip.initials}
      </span>
    </div>
    <%!-- NARROWER THAN THE STACK HAS ROOM FOR, the bar still says somebody else is here. Below
          1180px the stack goes, with the invitation beside it, and a colleague editing the same page
          — the one case where an edit can overwrite theirs — would vanish from the screen. One chip
          counts everybody, you included, and names them on hover; editing alone, there is nothing to
          say and it is not drawn. At a phone's width (560px and under) the bar is already wider
          than the screen and its right end is cut off, so the chip would only push more of it out of
          sight; it stays out. --%>
    <span
      :if={@editors != []}
      id="pb-editors-count"
      data-role="pb-editors-count"
      role="img"
      aria-label={avatars_title(@editors) <> ": " <> editor_names(@current_user, @editors)}
      title={editor_names(@current_user, @editors)}
      class="hidden h-[26px] flex-none items-center gap-1 rounded-full bg-[#f2f1fc] px-2 font-['Space_Grotesk'] text-[11px] font-bold text-[#4f4bcc] max-[1180px]:flex max-[560px]:hidden"
    >
      <Panels.icon name={:people} size={13} class="flex-none" />{length(@editors) + 1}
    </span>
    """
  end

  attr(:id, :string, required: true)
  attr(:panel, :string, required: true, doc: "the panel `PbGrip` resizes, as its `data-panel`")
  attr(:min, :integer, required: true)
  attr(:max, :integer, required: true)
  attr(:var, :string, required: true, doc: "the CSS custom property the drag writes to")
  attr(:class, :string, default: nil)

  @doc """
  The 6px drag handle between a panel and the canvas.

  The `PbGrip` hook writes the width to `var` on `<html>` while dragging, stops at `min`/`max`,
  and tells the server the final size; the panel renders the stored size as the fallback of the
  same variable, so a render mid-drag never snaps it back.
  """
  def grip(assigns) do
    ~H"""
    <div
      data-role="pb-grip"
      id={@id}
      phx-hook="PbGrip"
      data-panel={@panel}
      data-min={@min}
      data-max={@max}
      data-var={@var}
      class={["w-1.5 flex-none cursor-col-resize", @class, "hover:bg-[#e4e2f7] max-[900px]:hidden"]}
    />
    """
  end

  attr(:id, :string,
    required: true,
    doc: "the panel's id; its rail, tabs and grip are named after it"
  )

  attr(:panel, :string, required: true, doc: "the `PbGrip` panel name")
  attr(:hidden, :boolean, default: false, doc: "collapsed into the narrow rail")
  attr(:width, :integer, required: true, doc: "the stored width in pixels")
  attr(:var, :string, required: true)
  attr(:min, :integer, required: true)
  attr(:max, :integer, required: true)
  attr(:tabs, :list, required: true, doc: "`{key, label, icon}` for each tab")
  attr(:tab, :any, required: true, doc: "the key of the open tab")
  attr(:tab_event, :string, required: true, doc: "pushed with `tab` when a tab is pressed")
  attr(:toggle_event, :string, required: true, doc: "collapses and opens the panel")
  attr(:rail_label, :string, required: true, doc: "the word on the collapsed rail")
  attr(:rail_title, :string, required: true)

  attr(:class, :any,
    default: nil,
    doc: "extra classes on the panel, such as its phone visibility"
  )

  slot(:inner_block, required: true, doc: "the open tab's content")

  @doc """
  The left side panel: a tab strip with a collapse chevron on the outside edge, the open tab's
  content, and a grip on the canvas side. Collapsed, it is a 34px rail that opens it again.

  The rail and the panel swap inside one wrapper that is always in the DOM, so the number of nodes
  before the canvas never changes. When it did, every sibling after them shifted position, LiveView
  rebuilt the centre column, and the canvas iframe was re-created and reloaded on every collapse.
  `display:contents` keeps the flex layout exactly as it was.
  """
  def side_panel(assigns) do
    ~H"""
    <div class="contents">
      <.collapsed_rail
        :if={@hidden}
        id={"#{@id}-rail"}
        side={:left}
        click={@toggle_event}
        label={@rail_label}
        title={@rail_title}
      />

      <aside
        :if={!@hidden}
        data-role={@id}
        id={@id}
        style={"width:var(#{@var}, #{@width}px)"}
        class={[
          "flex flex-none flex-col border-r border-[#e6e4de] bg-white",
          @class
        ]}
      >
        <div class="flex flex-none items-center gap-1 px-3.5 pt-3">
          <div
            data-role={"#{@id}tabs"}
            class="flex min-w-0 flex-1 gap-0.5 rounded-[10px] bg-[#f2f1ec] p-[3px]"
          >
            <%!-- The label carries `truncate`, not the button. `truncate` on a flex CONTAINER does
                  nothing: the bare text is an anonymous flex item that refuses to shrink past its
                  own width, so the row overflowed and `justify-center` split the overflow evenly —
                  clipping the FIRST tab's glyph against the panel edge. Shrinking the label instead
                  keeps every glyph whole at any width the drag handle can reach. --%>
            <button
              :for={{key, label, icon} <- @tabs}
              type="button"
              id={"#{@id}tab-#{key}"}
              phx-click={@tab_event}
              phx-value-tab={key}
              title={label}
              class={[
                "flex h-[30px] min-w-0 flex-1 items-center justify-center gap-1 overflow-hidden rounded-[8px] px-1 text-[10.5px] font-bold",
                (@tab == key && "bg-white text-[#4f4bcc] shadow-[0_1px_3px_rgba(30,28,24,.12)]") ||
                  "text-[#6d6a63]"
              ]}
            >
              <Panels.icon name={icon} size={12} class="flex-none" />
              <span class="min-w-0 truncate">{label}</span>
            </button>
          </div>
          <button
            type="button"
            phx-click={@toggle_event}
            title={gettext("Collapse panel")}
            class="grid h-[30px] w-5 flex-none place-items-center text-[#a8a5a0] hover:text-[#4f4bcc]"
          >
            <Panels.icon name={:chevron} size={13} class="rotate-180" />
          </button>
        </div>

        {render_slot(@inner_block)}
      </aside>

      <.grip
        :if={!@hidden}
        id={"pb-grip-#{@panel}"}
        panel={@panel}
        min={@min}
        max={@max}
        var={@var}
        class="bg-transparent"
      />
    </div>
    """
  end

  attr(:id, :string, required: true, doc: "the rail's id; its collapsed strip is named after it")
  attr(:panel, :string, required: true, doc: "the `PbGrip` panel name")
  attr(:hidden, :boolean, default: false, doc: "collapsed into the narrow strip")
  attr(:width, :integer, required: true, doc: "the stored width in pixels")
  attr(:var, :string, required: true)
  attr(:min, :integer, required: true)
  attr(:max, :integer, required: true)
  attr(:tabs, :list, required: true, doc: "`%{key, label, icon}` for each tab, `key` a string")
  attr(:tab, :string, required: true, doc: "the key of the open tab")
  attr(:tab_event, :string, required: true, doc: "pushed with `tab` when a tab is pressed")

  attr(:toggle_event, :any,
    required: true,
    doc: "collapses and opens the rail: an event name or a `Phoenix.LiveView.JS`"
  )

  attr(:rail_label, :string, required: true, doc: "the word on the collapsed strip")
  attr(:rail_title, :string, required: true)
  attr(:class, :any, default: nil, doc: "extra classes on the rail, such as its phone visibility")
  slot(:inner_block, required: true, doc: "the open tab's content")

  @doc """
  The right rail: a grip on the canvas side, then the tab strip with the collapse chevron on the
  outside edge — mirrored from `side_panel/1`, so both fold away from the canvas rather than toward
  it — and the open tab's content. Collapsed, it is a 34px strip that opens it again.
  """
  def rail(assigns) do
    ~H"""
    <.grip
      :if={!@hidden}
      id={"pb-grip-#{@panel}"}
      panel={@panel}
      min={@min}
      max={@max}
      var={@var}
    />

    <aside
      :if={!@hidden}
      data-role={@id}
      id={@id}
      style={"width:var(#{@var}, #{@width}px)"}
      class={[
        "flex flex-none flex-col border-l border-[#e6e4de] bg-white",
        @class
      ]}
    >
      <div class="flex flex-none items-center gap-1 px-3.5 pt-3">
        <button
          type="button"
          phx-click={@toggle_event}
          title={gettext("Collapse panel")}
          class="grid h-[30px] w-5 flex-none place-items-center text-[#a8a5a0] hover:text-[#4f4bcc]"
        >
          <Panels.icon name={:chevron} size={13} />
        </button>
        <div class="flex min-w-0 flex-1 gap-0.5 rounded-[10px] bg-[#f2f1ec] p-[3px]">
          <button
            :for={tab <- @tabs}
            type="button"
            id={"pb-rail-#{tab.key}"}
            phx-click={@tab_event}
            phx-value-tab={tab.key}
            title={tab.label}
            class={[
              "flex h-[30px] min-w-0 flex-1 items-center justify-center gap-1.5 truncate rounded-[8px] px-1 text-[10.5px] font-bold",
              (@tab == tab.key &&
                 "bg-white text-[#4f4bcc] shadow-[0_1px_3px_rgba(30,28,24,.12)]") || "text-[#6d6a63]"
            ]}
          >
            <Panels.icon name={tab.icon} size={13} class="flex-none" />{tab.label}
          </button>
        </div>
      </div>

      {render_slot(@inner_block)}
    </aside>

    <.collapsed_rail
      :if={@hidden}
      id={"#{@id}-rail"}
      side={:right}
      click={@toggle_event}
      label={@rail_label}
      title={@rail_title}
    />
    """
  end

  attr(:id, :string, required: true)

  attr(:side, :atom,
    values: [:left, :right],
    required: true,
    doc: "the edge of the screen it is on"
  )

  attr(:click, :any, required: true, doc: "the event or `Phoenix.LiveView.JS` a press runs")
  attr(:label, :string, required: true, doc: "the word set down the strip")
  attr(:title, :string, required: true)

  attr(:class, :string,
    default: "flex max-[900px]:hidden",
    doc: "its display at each width: by default only above 900px"
  )

  @doc """
  The 34px strip a collapsed panel or rail leaves on its edge: a chevron pointing toward the
  canvas and the panel's name set vertically, one press from opening it again.
  """
  def collapsed_rail(assigns) do
    ~H"""
    <button
      type="button"
      phx-click={@click}
      id={@id}
      title={@title}
      class={[
        "w-[34px] flex-none flex-col items-center gap-3 bg-white py-3 hover:bg-[#faf9f6]",
        (@side == :left && "border-r border-[#e6e4de]") || "border-l border-[#e6e4de]",
        @class
      ]}
    >
      <Panels.icon
        name={:chevron}
        size={15}
        class={(@side == :right && "rotate-180 text-[#4f4bcc]") || "text-[#4f4bcc]"}
      />
      <span class="text-[10px] font-bold uppercase tracking-[0.13em] text-[#6d6a63] [writing-mode:vertical-rl]">
        {@label}
      </span>
    </button>
    """
  end

  attr(:id, :string, required: true)

  attr(:items, :list,
    required: true,
    doc: "`%{key, label, icon}` for each button, `key` a string, such as a kind's views"
  )

  attr(:value, :string, required: true, doc: "the key of the pressed button")
  attr(:event, :string, required: true, doc: "pushed when a button is pressed")
  attr(:param, :string, default: "value", doc: "the name the pressed key is pushed under")
  attr(:marked, :list, default: [], doc: "keys drawn with an amber dot, such as unapplied code")

  @doc """
  A row of icon buttons of which one is pressed (`aria-pressed`): a kind's view switch and the
  page editor's device switcher. Each button has its label as its title, and shows it beside the
  icon on a wide screen.
  """
  def segment(assigns) do
    ~H""
  end

  attr(:id, :string, default: "pb-stage")
  attr(:label, :string, required: true, doc: "the button's words, such as \"Publish v3\"")
  attr(:event, :string, default: "stage_publish", doc: "pushed when the button is pressed")
  attr(:pill, :string, default: nil, doc: "the version pill's words; no pill when `nil`")
  attr(:pill_event, :string, default: "open_sheet", doc: "pushed when the pill is pressed")

  attr(:items, :list,
    default: [],
    doc: "the menu's items: `%{key, label, event, value}`, `value` the map pushed with `event`"
  )

  attr(:problems, :integer, default: 0, doc: "the errors that stop a publish")

  attr(:refusal, :string,
    default: nil,
    doc: "why this page may not publish, such as \"Only the editor publishes\"; dulls the button"
  )

  @doc """
  The top bar's main button that publishes, its menu and the version pill beside it: the page
  editor's and an editor kind's (`MishkaCmsCore.Builder.Kind.Info.stage?/1`).
  """
  def stage(assigns) do
    ~H""
  end

  attr(:commands, :list, required: true, doc: "the `builder:commands` registry, permitted")
  attr(:goto, :list, required: true, doc: "the admin pages to jump to, from the sidebar menu")
  attr(:command_query, :string, default: "")

  @doc "⌘K — actions first, then the admin routes to jump to."
  def command_palette(assigns) do
    ~H"""
    <div
      id="pb-command"
      class="fixed inset-0 z-[95] flex items-start justify-center bg-[#17161a]/[.44] px-5 pt-[11vh]"
      phx-mounted={Panels.modal_in("#pb-command > div")}
      phx-remove={Panels.modal_out("#pb-command > div")}
    >
      <%!-- `phx-click-away` belongs on the PANEL, not on the backdrop. On a full-screen backdrop no
            click is ever "away" from it, so the overlay never closed — which is why clicking outside
            the Studio did nothing. --%>
      <div
        phx-click-away="toggle_command"
        class="flex max-h-[70vh] w-full max-w-[560px] flex-col overflow-hidden rounded-[16px] bg-white shadow-[0_30px_80px_rgba(20,18,26,.42)]"
      >
        <div class="flex items-center gap-2.5 border-b border-[#f0efea] px-4 py-3">
          <Panels.icon name={:search} size={17} class="text-[#a8a5a0]" />
          <%!-- A form for the same reason as the palette's search: see `palette/1`. --%>
          <form
            id="pb-command-form"
            phx-change="command_query"
            phx-submit="command_query"
            class="relative flex-1"
          >
            <input
              id="pb-command-input"
              type="text"
              name="value"
              value={@command_query}
              phx-debounce="80"
              placeholder={gettext("Jump to a page, or run a command…")}
              autocomplete="off"
              class="peer w-full pr-[26px] text-[13.5px] font-medium text-[#17161a] outline-none"
            />
            <Panels.clear_field
              field="pb-command-input"
              event="command_query"
              params={%{"value" => ""}}
            />
          </form>
          <span class="rounded-[5px] bg-[#f2f1ec] px-1.5 py-0.5 font-['Space_Grotesk'] text-[9.5px] font-bold text-[#6d6a63]">
            ESC
          </span>
        </div>
        <div class="min-h-0 flex-1 overflow-y-auto p-2 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
          <div :if={matching_commands(@commands, @command_query) != []} class="mb-1.5">
            <h3 class="px-2.5 pb-1.5 pt-2 text-[9.5px] font-bold uppercase tracking-[0.11em] text-[#6d6a63]">
              {gettext("Actions")}
            </h3>
            <button
              :for={command <- matching_commands(@commands, @command_query)}
              type="button"
              id={"pb-cmd-#{command.key}"}
              phx-click={command.key}
              class="flex w-full items-center gap-[11px] rounded-[10px] px-2.5 py-[9px] text-left hover:bg-[#f6f5f2]"
            >
              <span class="grid size-[26px] flex-none place-items-center rounded-[8px] bg-[#f4f3ee] text-[#6d6a63]">
                <Panels.icon name={Panels.icon_name(command.icon)} size={14} />
              </span>
              <span class="min-w-0 flex-1">
                <span class="block truncate text-[12.5px] font-semibold text-[#1b1a18]">
                  {translate(command.label)}
                </span>
                <span
                  :if={command.description}
                  class="mt-px block truncate text-[10.5px] font-medium text-[#6d6a63]"
                >
                  {translate(command.description)}
                </span>
              </span>
              <span
                :if={command.shortcut}
                class="flex-none rounded-[5px] bg-[#f2f1ec] px-1.5 py-0.5 font-['Space_Grotesk'] text-[9.5px] font-bold text-[#6d6a63]"
              >
                {command.shortcut}
              </span>
            </button>
          </div>

          <%!-- "Go to" is the real admin menu, permission-filtered by `MishkaCmsCore.Sidebar.menu/1`,
                so the palette can never offer someone a page they would be refused. --%>
          <div :if={matching_targets(@goto, @command_query) != []}>
            <h3 class="px-2.5 pb-1.5 pt-2 text-[9.5px] font-bold uppercase tracking-[0.11em] text-[#6d6a63]">
              {gettext("Go to")}
            </h3>
            <.link
              :for={target <- matching_targets(@goto, @command_query)}
              href={target.path}
              id={"pb-goto-#{target.key}"}
              class="flex w-full items-center gap-[11px] rounded-[10px] px-2.5 py-[9px] text-left hover:bg-[#f6f5f2]"
            >
              <span class="grid size-[26px] flex-none place-items-center rounded-[8px] bg-[#f2f1fc] text-[#4f4bcc]">
                <Panels.icon name={goto_icon(target)} size={14} />
              </span>
              <span class="min-w-0 flex-1">
                <span class="block truncate text-[12.5px] font-semibold text-[#1b1a18]">
                  {translate(target.label)}
                </span>
                <span class="mt-px block truncate font-['Space_Grotesk'] text-[10.5px] font-medium text-[#6d6a63]">
                  {target.path}
                </span>
              </span>
            </.link>
          </div>

          <p
            :if={
              matching_commands(@commands, @command_query) == [] &&
                matching_targets(@goto, @command_query) == []
            }
            class="px-2.5 py-10 text-center text-[12.5px] font-medium text-[#6d6a63]"
          >
            {gettext("No matches.")}
          </p>
        </div>
      </div>
    </div>
    """
  end

  @doc """
  The admin pages ⌘K offers to jump to: the viewer's own sidebar menu (`MishkaCmsCore.Sidebar.menu/1`),
  so it never offers a page they would be refused.
  """
  @spec goto_targets(map() | nil) :: [map()]
  def goto_targets(actor) do
    %{main: main, footer: footer} = Sidebar.menu(actor)

    (main ++ footer)
    |> Enum.flat_map(fn
      %{items: items} -> items
      item -> [item]
    end)
    |> Enum.map(&%{key: &1.key, label: &1.label, path: &1.path, icon: &1.icon})
  end

  # The sidebar names its icons as heroicons; this panel draws its own inline set. Only the menu's
  # own names are translated, and anything else falls through to the chevron — a wrong glyph reads as
  # a different destination, which is worse than a neutral one.
  @goto_icons %{
    "hero-home" => :page,
    "hero-map-pin" => :nav,
    "hero-rectangle-group" => :grid,
    "hero-squares-2x2" => :grid,
    "hero-document-text" => :draft,
    "hero-exclamation-triangle" => :shield,
    "hero-photo" => :image,
    "hero-paint-brush" => :sparkle,
    "hero-code-bracket" => :code,
    "hero-users" => :key,
    "hero-user" => :key,
    "hero-shield-check" => :shield,
    "hero-bell" => :comment,
    "hero-cog-6-tooth" => :sliders,
    "hero-book-open" => :list,
    "hero-folder" => :gallery,
    "hero-clock" => :history,
    "hero-bolt" => :bolt
  }

  defp goto_icon(%{icon: icon}) when is_binary(icon), do: Map.get(@goto_icons, icon, :chevron)
  defp goto_icon(_target), do: :chevron

  defp matching_commands(commands, ""), do: commands

  defp matching_commands(commands, query) do
    needle = String.downcase(query)

    Enum.filter(commands, fn command ->
      contains?(translate(Descriptor.label(command)), needle) ||
        contains?(translate(command.description), needle)
    end)
  end

  defp matching_targets(targets, ""), do: targets

  defp matching_targets(targets, query) do
    needle = String.downcase(query)
    Enum.filter(targets, &(contains?(translate(&1.label), needle) || contains?(&1.path, needle)))
  end

  defp contains?(nil, _needle), do: false
  defp contains?(text, needle), do: String.contains?(String.downcase(text), needle)

  # A stable colour per author, from the prototype's own three. Deterministic rather than random so
  # the same person keeps the same dot between renders and between sessions.
  @avatar_colours ~w(#5b57d6 #1f9d6b #c07a2a #b5495f #2f7fb5)

  @doc """
  A stable colour for a name, for the Review thread's avatar discs.

  Public because `MishkaCmsBuilderWeb.Templates.ReviewComments` and the Review sheet draw the same discs — one answer, so
  the same person is the same colour in the sheet and anywhere else that shows them.
  """
  @spec avatar_tint(String.t() | nil) :: String.t()
  def avatar_tint(author), do: avatar_colour(author)

  @doc """
  The same disc colour as a whole Tailwind class, for a surface that paints it without a `style`.

  A class assembled around `avatar_tint/1` would be source text no Tailwind build can match, so the
  five colours are written out one clause each and the hash still chooses between them.
  """
  @spec avatar_tint_class(String.t() | nil) :: String.t()
  def avatar_tint_class(author), do: author |> avatar_colour() |> avatar_colour_class()

  defp avatar_colour(author) when is_binary(author),
    do: Enum.at(@avatar_colours, :erlang.phash2(author, length(@avatar_colours)))

  defp avatar_colour(_author), do: hd(@avatar_colours)

  defp avatar_colour_class("#1f9d6b"), do: "[background:#1f9d6b]"
  defp avatar_colour_class("#c07a2a"), do: "[background:#c07a2a]"
  defp avatar_colour_class("#b5495f"), do: "[background:#b5495f]"
  defp avatar_colour_class("#2f7fb5"), do: "[background:#2f7fb5]"
  defp avatar_colour_class(_violet), do: "[background:#5b57d6]"

  # You, then up to two others, then a "+N" for the rest — the prototype's stack, with real people in
  # it, each a map of the letters, the class that paints the disc and the name the chip is read as.
  #
  # A PERSON'S COLOUR IS THEIR NOTES' COLOUR: `avatar_colour/1` of the name a note's byline shows,
  # which is what `MishkaCmsBuilderWeb.Templates.ReviewComments` hashes. Five colours for any number
  # of people means two can land on one, so a colour already in the stack passes to the next free
  # one — the stack is where two discs side by side have to differ, and it never holds more than
  # three people.
  defp avatars(user, editors) do
    me = Presence.name(user, user)

    people =
      [{Presence.initials(user), me, gettext("%{name} (you)", name: me)}] ++
        Enum.map(Enum.take(editors, 2), &{&1.initials, &1.name, &1.name})

    {chips, _taken} =
      Enum.map_reduce(people, MapSet.new(), fn {initials, name, label}, taken ->
        colour = free_colour(avatar_colour(name), taken)

        {%{initials: initials, name: label, tone: avatar_colour_class(colour) <> " text-white"},
         MapSet.put(taken, colour)}
      end)

    chips ++ overflow(Enum.drop(editors, 2))
  end

  defp free_colour(colour, taken) do
    case MapSet.member?(taken, colour) do
      false ->
        colour

      true ->
        start = Enum.find_index(@avatar_colours, &(&1 == colour))

        Enum.find(rotate(@avatar_colours, start), colour, &(not MapSet.member?(taken, &1)))
    end
  end

  defp rotate(list, at), do: Enum.drop(list, at) ++ Enum.take(list, at)

  defp overflow([]), do: []

  defp overflow(rest),
    do: [
      %{
        initials: "+#{length(rest)}",
        name: Enum.map_join(rest, ", ", & &1.name),
        tone: "bg-[#f2f1ec] text-[#6d6a63]"
      }
    ]

  # Everybody in the session by name, you first — what the narrow bar's count chip is read as.
  defp editor_names(user, editors) do
    me = Presence.name(user, user)

    Enum.join([gettext("%{name} (you)", name: me) | Enum.map(editors, & &1.name)], ", ")
  end

  defp avatars_title([]), do: gettext("Only you are editing this")

  defp avatars_title(editors),
    do:
      ngettext(
        "You and %{count} other editing this",
        "You and %{count} others editing this",
        length(editors)
      )

  defp translate(text) when is_binary(text), do: Gettext.gettext(MishkaCmsCore.Gettext, text)
  defp translate(other), do: other
end
