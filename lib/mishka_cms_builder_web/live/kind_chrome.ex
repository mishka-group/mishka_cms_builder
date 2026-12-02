# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindChrome do
  @moduledoc """
  What the builder page draws for an editor kind (`MishkaCmsBuilderWeb.Live.KindHost`), built from
  the same `MishkaCmsBuilderWeb.Live.Shell` parts as the page editor: the top bar with the back
  link, crumbs, title, saved state, views, the kind's top bar buttons and everyone with the record
  open; the toolbar over the canvas, with the kind's hint at its end when its document's `load/1`
  answers one (`hint: "Drag a group by its title."`, a sentence on how to use the canvas); the
  canvas type's drawing of the document; the right rail; the ⌘K palette; and a kind's window or
  drawer.

  The rail draws a tab by its descriptor's `render`: a LiveComponent module, handed `session`,
  `kind`, `id`, `current_user` (who acts, for the tab's own reads and writes) and `overlay` (the
  live state the kind draws over its document, `MishkaCmsBuilderWeb.Live.KindHost`), or a
  `{module, function}` component handed the same assigns
  (`MishkaCmsCore.Builder.Descriptor.render/2`). A kind's window or drawer is handed the same, and `params`: what the
  change that opened it filled in ahead (`%{}` for a button). `checks` is the builder's own: the document's
  problems and what `builder:audit:checks` adds for the kind.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilderWeb.Live.Panels
  alias Phoenix.LiveView.JS
  alias MishkaCmsBuilderWeb.Live.Shell
  alias MishkaCmsCore.Builder.Descriptor
  alias MishkaCmsCore.Builder.Kind.Info
  alias MishkaCmsCore.CoreComponents
  alias MishkaCmsCore.Localized

  @narrow_only "hidden max-[900px]:flex"

  @library_drawer "max-[900px]:absolute max-[900px]:inset-y-0 max-[900px]:left-[34px] max-[900px]:z-30 max-[900px]:hidden max-[900px]:shadow-[0_16px_44px_rgba(20,18,26,.2)] max-[900px]:[[data-open-library]_&]:flex"

  @rail_drawer "max-[900px]:absolute max-[900px]:inset-y-0 max-[900px]:right-[34px] max-[900px]:z-30 max-[900px]:hidden max-[900px]:shadow-[0_16px_44px_rgba(20,18,26,.2)] max-[900px]:[[data-open-rail]_&]:flex"

  @doc """
  The whole page.

  Below 560px, a phone's width, the editor is not offered: a notice in the kind's words
  (`chrome` `narrow_notice`) covers it, with the way back. Below 900px, a tablet's width, the
  canvas keeps the screen: the library and the right rail
  leave the row and become drawers over it, each opened and closed by pressing its 34px strip on
  the screen's edge (`Phoenix.LiveView.JS` sets `data-open-library` or `data-open-rail` on the
  body), and the toolbar stays one row that scrolls sideways. One drawer is open at a time: opening
  one closes the other, and Escape closes both. Picking a library entry closes the library, so the
  group it goes into can be pressed.
  """
  def page(assigns) do
    assigns =
      assign(assigns,
        narrow_only: @narrow_only,
        library_drawer: @library_drawer,
        rail_drawer: @rail_drawer
      )

    ~H"""
    <.notices flash={@flash} />
    <div
      id="pb-root"
      phx-hook="PbShortcuts"
      data-kind={@session.section}
      data-selection={selection_key(@session.selection)}
      class="flex h-screen flex-col overflow-hidden bg-[#f6f5f2] font-[Manrope,ui-sans-serif,system-ui,sans-serif] text-[#1b1a18] antialiased [&_button]:cursor-pointer [&_button:disabled]:cursor-not-allowed [[data-theme=dark]_&]:[filter:invert(0.92)_hue-rotate(180deg)]"
    >
      <Shell.top_bar>
        <Shell.back_link link={%{href: Map.get(@kind_host.loaded, :back, "/admin/dashboard")}} />
        <div class="min-w-0 flex-1">
          <nav
            :if={Map.get(@kind_host.loaded, :crumbs, []) != []}
            id="pb-kind-crumbs"
            class="flex items-center gap-1 truncate text-[11px] font-semibold text-[#7a776f]"
          >
            <span :for={{label, path} <- Map.get(@kind_host.loaded, :crumbs, [])} class="contents">
              <a href={path} class="hover:text-[#4f4bcc]">{label}</a><span>/</span>
            </span>
          </nav>
          <div class="flex items-center gap-2">
            <h1 id="pb-kind-title" class="truncate text-[14px] font-bold">
              {@kind_host.loaded.title}
            </h1>
            <Shell.saved_state
              dirty?={@session.dirty? or @save_error != nil}
              title={saved_line(@session, @keeping?, @save_error)}
            />
            <span
              id="pb-kind-saved"
              phx-hook="PbLocalTime"
              data-at={saved_at(@session) && DateTime.to_iso8601(saved_at(@session))}
              data-utc={saved_at(@session) && Localized.time(saved_at(@session), :Hm)}
              class={[
                "truncate text-[11.5px] font-semibold",
                (@save_error && "text-[#c2410c]") || "text-[#7a776f]"
              ]}
            >
              {saved_line(@session, @keeping?, @save_error)}
            </span>
            <span
              :if={@hold.single? and not @hold.mine?}
              id="pb-kind-watching"
              class="flex flex-none items-center gap-1.5 rounded-full bg-[#fdf8ea] px-2.5 py-0.5 text-[11px] font-bold text-[#7a5200]"
            >
              {watching_line(@hold, @editors, @current_user)}
              <button
                :if={@hold.holder == nil or own_hold?(@hold, @current_user)}
                type="button"
                id="pb-kind-take-over"
                phx-click="claim_hold"
                class="underline"
              >
                {(own_hold?(@hold, @current_user) && gettext("Edit here")) || gettext("Edit it")}
              </button>
            </span>
          </div>
        </div>
        <.views kind={@kind_host.kind} view={@session.view} />
        <.action
          :for={action <- @kind_host.topbar}
          action={action}
          session={@session}
          overlay={@overlay}
          id={"pb-kind-top-#{action.key}"}
        />
        <Shell.avatars current_user={@current_user} editors={@editors} />
      </Shell.top_bar>

      <div
        id="pb-kind-body"
        data-role="pb-body"
        class="relative flex min-h-0 flex-1"
        phx-window-keydown={
          JS.remove_attribute("data-open-library", to: "#pb-kind-body")
          |> JS.remove_attribute("data-open-rail", to: "#pb-kind-body")
        }
        phx-key="Escape"
      >
        <Shell.collapsed_rail
          :if={@kind_host.palette != []}
          id="pb-kind-library-strip"
          side={:left}
          click={
            JS.toggle_attribute({"data-open-library", "true"}, to: "#pb-kind-body")
            |> JS.remove_attribute("data-open-rail", to: "#pb-kind-body")
          }
          label={gettext("Library")}
          title={gettext("Show the library")}
          class={@narrow_only}
        />
        <.library
          :if={@kind_host.palette != []}
          width={Info.chrome_library_width!(@kind_host.kind)}
          palette={@kind_host.palette}
          tab={@palette_tab || elem(hd(@kind_host.palette), 0)}
          query={@palette_query}
          picked={@picked}
          class={@library_drawer}
        />
        <main id="pb-kind-center" class="flex min-w-0 flex-1 flex-col">
          <div
            :if={
              (@kind_host.toolbar != [] or is_binary(@kind_host.loaded[:hint])) and
                @session.view == :canvas
            }
            id="pb-kind-toolbar"
            class="flex flex-none items-center gap-2 overflow-x-auto border-b border-[#e6e4de] bg-white px-3.5 py-[9px] [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
          >
            <.action
              :for={action <- @kind_host.toolbar}
              action={action}
              session={@session}
              overlay={@overlay}
              id={"pb-kind-tool-#{action.key}"}
            />
            <span
              :if={is_binary(@kind_host.loaded[:hint])}
              id="pb-kind-toolbar-hint"
              class="ml-auto min-w-0 truncate pl-3 text-[11.5px] font-medium text-[#6f6d68] max-[1060px]:hidden"
            >
              {@kind_host.loaded[:hint]}
            </span>
          </div>
          <.drawn
            :if={@session.view in [:canvas, :outline]}
            part={{@kind_host.canvas, @session.view}}
            session={@session}
            scene={@scene}
            kind={@kind_host.kind}
            picked={@picked}
            editable?={@hold.mine?}
            problems={@findings}
            overlay={@overlay}
          />
          <div
            :if={@session.view == :code}
            id="pb-kind-code"
            class="min-h-0 flex-1 overflow-auto bg-[#f7f6f2] p-6"
          >
            <div class="mx-auto max-w-3xl rounded-[12px] border border-[#e6e4de] bg-white">
              <div class="flex items-center gap-2 border-b border-[#f0efea] px-4 py-2.5 text-[12px] font-semibold text-[#6d6a63]">
                <span class="flex-1">{gettext("The document as data, as a save writes it.")}</span>
                <button
                  type="button"
                  id="pb-kind-code-copy"
                  phx-hook="PbCopy"
                  data-copy={@code}
                  class="rounded-[8px] border border-[#ecebe6] px-2.5 py-1 text-[11.5px] font-bold text-[#3a382f]"
                >
                  {gettext("Copy")}
                </button>
              </div>
              <pre
                id="pb-kind-code-text"
                class="overflow-auto p-4 font-['JetBrains_Mono',monospace] text-[12px] leading-[1.55] text-[#23221e]"
              >{@code}</pre>
            </div>
          </div>
        </main>

        <Shell.rail
          :if={@kind_host.rails != []}
          id="pb-kind-rail"
          panel="kind-rail"
          hidden={@rail.hidden?}
          width={@rail.width}
          var="--pb-kind-rail-w"
          min={260}
          max={560}
          tabs={
            Enum.map(@kind_host.rails, &%{key: &1.key, label: translate(&1.label), icon: icon(&1)})
          }
          tab={@rail.tab || ""}
          tab_event="set_rail_tab"
          toggle_event={
            JS.push("toggle_rail") |> JS.remove_attribute("data-open-rail", to: "#pb-kind-body")
          }
          rail_label={gettext("Panel")}
          rail_title={gettext("Show the panel")}
          class={@rail_drawer}
        >
          <div class="min-h-0 flex-1 overflow-y-auto">
            <.rail_body
              :for={tab <- @kind_host.rails}
              :if={tab.key == @rail.tab}
              tab={tab}
              session={@session}
              kind={@kind_host.kind}
              findings={@findings}
              current_user={@current_user}
              overlay={@overlay}
            />
          </div>
        </Shell.rail>
        <Shell.collapsed_rail
          :if={@kind_host.rails != []}
          id="pb-kind-rail-strip"
          side={:right}
          click={
            JS.push("set_rail_tab", value: %{tab: @rail.tab || ""})
            |> JS.toggle_attribute({"data-open-rail", "true"}, to: "#pb-kind-body")
            |> JS.remove_attribute("data-open-library", to: "#pb-kind-body")
          }
          label={gettext("Panel")}
          title={gettext("Show the panel")}
          class={@narrow_only}
        />
      </div>

      <Shell.command_palette
        :if={@command_open}
        commands={@kind_host.commands}
        goto={@kind_host.goto}
        command_query={@command_query}
      />
      <.narrow_notice
        kind={@kind_host.kind}
        title={@kind_host.loaded.title}
        back={Map.get(@kind_host.loaded, :back, "/admin/dashboard")}
      />
      <.window
        :if={@window}
        window={@window}
        session={@session}
        kind={@kind_host.kind}
        current_user={@current_user}
        overlay={@overlay}
      />
    </div>
    """
  end

  @notices [
    success: %{icon: "hero-check-circle", colour: "[background:#16a34a]", after: 5000},
    info: %{icon: "hero-information-circle", colour: "[background:#2563eb]", after: 5000},
    warning: %{icon: "hero-exclamation-triangle", colour: "[background:#b45309]", after: nil},
    error: %{icon: "hero-x-circle", colour: "[background:#dc2626]", after: nil}
  ]

  attr(:flash, :map, required: true)

  @doc """
  The page's notices, in the corner, as the core's flash group draws them
  (`MishkaCmsCore.Layouts.flash_group/1`, the same ids and the same `FlashAutoDismiss` hook), with
  the editor's own times, the ones of the core's toasts (`MishkaGervaz.Toast`): a confirmation or
  an info leaves after 5 seconds, and a warning or an error, such as a refused connection, stays
  until it is pressed, so it can be read while the hand is still on the canvas. They sit under
  the top bar (56 px), so they never cover its Versions button or who has the record open.
  """
  def notices(assigns) do
    assigns = assign(assigns, :notices, @notices)

    ~H"""
    <div
      id="mishka-flash"
      class="pointer-events-none fixed end-4 top-[68px] z-[9999] flex flex-col items-end gap-2"
    >
      <div
        :for={{kind, notice} <- @notices}
        :if={message = Phoenix.Flash.get(@flash, kind)}
        id={"flash-#{kind}"}
        phx-hook="FlashAutoDismiss"
        data-kind={kind}
        data-dismiss-after={notice.after}
        phx-click={JS.push("lv:clear-flash", value: %{key: kind}) |> JS.hide(to: "#flash-#{kind}")}
        role={if kind in [:warning, :error], do: "alert", else: "status"}
        aria-live={if kind in [:warning, :error], do: "assertive", else: "polite"}
        title={notice.after == nil && gettext("Press to close")}
        class={[
          "pointer-events-auto flex max-w-[32rem] cursor-pointer items-start gap-2 rounded-lg px-4 py-3 font-[system-ui,sans-serif] text-white [box-shadow:0_4px_12px_rgba(0,0,0,0.15)]",
          notice.colour
        ]}
      >
        <CoreComponents.icon name={notice.icon} class="mt-0.5 size-5 shrink-0" />
        <span>{message}</span>
        <CoreComponents.icon
          :if={notice.after == nil}
          name="hero-x-mark"
          class="mt-0.5 size-4 shrink-0 opacity-70"
        />
      </div>
    </div>
    """
  end

  attr(:palette, :list, required: true)
  attr(:width, :integer, default: 248, doc: "the kind's `chrome` `library_width`, in pixels")
  attr(:tab, :string, required: true)
  attr(:query, :string, default: "")
  attr(:picked, :string, default: nil)
  attr(:class, :string, default: nil)

  # THE LIBRARY: the kind's palette tabs, a search, and the entries in their groups. Pressing an
  # entry picks it (a press on a container then puts it there); dragging it onto a container puts
  # it there at once, through `PbGraph`'s drop.
  defp library(assigns) do
    assigns =
      assign(assigns,
        entries:
          assigns.palette
          |> List.keyfind(assigns.tab, 0, hd(assigns.palette))
          |> elem(2)
          |> matching(assigns.query)
      )

    ~H"""
    <aside
      id="pb-kind-library"
      aria-label={gettext("Library")}
      style={"width:#{@width}px"}
      class={["flex flex-none flex-col border-r border-[#e6e4de] bg-white", @class]}
    >
      <div :if={length(@palette) > 1} class="flex flex-none gap-0.5 px-3.5 pt-3">
        <div class="flex min-w-0 flex-1 gap-0.5 rounded-[10px] bg-[#f2f1ec] p-[3px]">
          <button
            :for={{name, label, _entries} <- @palette}
            type="button"
            id={"pb-kind-library-tab-#{name}"}
            phx-click="palette_tab"
            phx-value-tab={name}
            class={[
              "h-[30px] min-w-0 flex-1 truncate rounded-[8px] px-1 text-[10.5px] font-bold",
              (name == @tab && "bg-white text-[#4f4bcc] shadow-[0_1px_3px_rgba(30,28,24,.12)]") ||
                "text-[#6d6a63]"
            ]}
          >
            {label}
          </button>
        </div>
      </div>
      <form
        id="pb-kind-library-search"
        phx-change="palette_query"
        phx-submit="palette_query"
        class="flex-none px-3.5 pt-3"
      >
        <input
          type="text"
          name="value"
          value={@query}
          phx-debounce="80"
          aria-label={gettext("Search the library")}
          placeholder={gettext("Search…")}
          autocomplete="off"
          class="h-8 w-full rounded-[9px] border border-[#ecebe6] bg-[#faf9f6] px-2.5 text-[12px] outline-none focus:border-[#8b87ea]"
        />
      </form>
      <p
        :if={@picked}
        id="pb-kind-library-picked"
        class="mx-3.5 mt-2 rounded-[9px] bg-[#f2f1fc] px-2.5 py-1.5 text-[11px] font-semibold text-[#4f4bcc]"
      >
        {gettext("Press a group to put it there.")}
      </p>
      <div class="min-h-0 flex-1 space-y-1 overflow-y-auto px-3.5 py-3">
        <p :if={@entries == []} class="py-6 text-center text-[12px] font-medium text-[#6d6a63]">
          {gettext("Nothing in the library matches.")}
        </p>
        <section
          :for={{section, entries} <- sections(@entries)}
          data-testid="kind-library-section"
          class="pb-2"
        >
          <h3
            :if={section}
            class="mb-1.5 mt-1 text-[10.5px] font-bold uppercase tracking-[0.06em] text-[#7a776f]"
          >
            {translate(section)}
          </h3>
          <div class={(tiles?(entries) && "grid grid-cols-2 gap-[7px]") || "space-y-1"}>
            <button
              :for={entry <- entries}
              type="button"
              id={"pb-kind-entry-#{String.replace(entry.key, ":", "-")}"}
              data-testid="kind-entry"
              data-graph-entry={entry.key}
              draggable={to_string(entry.config[:pick] != false)}
              phx-click={
                JS.push((entry.config[:pick] == false && "add_entry") || "pick_entry")
                |> JS.remove_attribute("data-open-library", to: "#pb-kind-body")
              }
              phx-value-key={entry.key}
              aria-pressed={to_string(entry.key == @picked)}
              title={entry.config[:line]}
              class={[
                "flex w-full min-w-0 touch-pan-y select-none items-center gap-2 border text-left font-semibold",
                (entry.config[:tile] &&
                   "min-h-[44px] rounded-[11px] px-2 py-1.5 text-[11.5px] leading-[1.25]") ||
                  "rounded-[10px] px-2.5 py-2 text-[12px]",
                (entry.key == @picked && "border-[#8b87ea] bg-[#f2f1fc] text-[#4f4bcc]") ||
                  "border-[#ecebe6] bg-white text-[#23221e] hover:border-[#c9c6bd]"
              ]}
            >
              <span
                :if={entry.config[:svg]}
                class="grid size-[26px] flex-none place-items-center rounded-[8px]"
                style={"background:#{entry.config[:tile] || "#f2f1ec"};color:#{entry.config[:ink] || "#5c5a54"}"}
              >
                <svg
                  width="13"
                  height="13"
                  viewBox="0 0 24 24"
                  aria-hidden="true"
                  fill="none"
                  stroke="currentColor"
                  stroke-width="1.8"
                  stroke-linecap="round"
                  stroke-linejoin="round"
                >
                  <path d={entry.config[:svg]} />
                </svg>
              </span>
              <Panels.icon
                :if={entry.icon && !entry.config[:svg]}
                name={Panels.icon_name(entry.icon)}
                size={13}
                class="flex-none text-[#6d6a63]"
              />
              <span class={[
                "min-w-0",
                (entry.config[:tile] && "break-words [hyphens:auto]") || "truncate"
              ]}>
                {translate(entry.label)}
              </span>
            </button>
          </div>
        </section>
      </div>
    </aside>
    """
  end

  # A kind's entries that name a `section` in their config are drawn under its heading, in the
  # order the entries come; an entry with a `tile` colour is drawn as a tile, two in a row.
  defp sections(entries),
    do: entries |> Enum.chunk_by(& &1.config[:section]) |> Enum.map(&{section_label(&1), &1})

  defp section_label([entry | _rest]), do: entry.config[:section_label]

  defp tiles?(entries), do: Enum.all?(entries, & &1.config[:tile])

  defp matching(entries, ""), do: entries

  defp matching(entries, query) do
    needle = String.downcase(query)
    Enum.filter(entries, &String.contains?(String.downcase(translate(&1.label) || ""), needle))
  end

  attr(:kind, :atom, required: true)
  attr(:view, :atom, required: true)

  defp views(assigns) do
    ~H"""
    <div
      :if={length(Info.editor_views!(@kind)) > 1}
      id="pb-kind-views"
      role="tablist"
      class="flex flex-none rounded-[10px] bg-[#f2f1ec] p-0.5"
    >
      <button
        :for={view <- Info.editor_views!(@kind)}
        type="button"
        role="tab"
        id={"pb-kind-view-#{view}"}
        data-testid={"kind-view-#{view}"}
        aria-selected={to_string(view == @view)}
        phx-click="set_view"
        phx-value-view={view}
        class={[
          "rounded-[8px] px-3 py-1 text-[12px] font-semibold",
          (view == @view && "bg-white text-[#23221e] shadow-sm") || "text-[#6d6a63]"
        ]}
      >
        {view_label(view)}
      </button>
    </div>
    """
  end

  attr(:action, :map, required: true)
  attr(:session, :map, required: true)
  attr(:overlay, :map, default: %{})
  attr(:id, :string, required: true)

  # One button of the toolbar or the top bar, pressed as `kind_action` with its key.
  defp action(assigns) do
    ~H"""
    <button
      type="button"
      id={@id}
      phx-click="kind_action"
      phx-value-key={@action.key}
      class={[
        "inline-flex h-[30px] flex-none items-center gap-1.5 rounded-[9px] border px-[11px] text-[11.5px] font-bold",
        (@action.config[:primary] && "border-[#4f4bcc] bg-[#4f4bcc] text-white hover:bg-[#3f3bb8]") ||
          "border-[#ecebe6] bg-white text-[#3a382f] hover:bg-[#f7f6f3]"
      ]}
    >
      <Panels.icon :if={@action.icon} name={Panels.icon_name(@action.icon)} size={13} />
      {action_label(@action, @session, @overlay)}
    </button>
    """
  end

  attr(:tab, :map, required: true)
  attr(:session, :map, required: true)
  attr(:kind, :atom, required: true)
  attr(:findings, :list, default: [])
  attr(:current_user, :map, default: nil)
  attr(:overlay, :map, default: %{})

  defp rail_body(%{tab: %{key: "checks", editors: [_ | _]}} = assigns) do
    ~H"""
    <div id="pb-kind-checks" class="space-y-2 p-3.5">
      <p :if={@findings == []} class="text-[12px] font-medium text-[#6d6a63]">
        {gettext("Nothing to fix.")}
      </p>
      <button
        :for={finding <- @findings}
        type="button"
        data-testid="kind-finding"
        phx-click={finding_target(finding) && "select"}
        phx-value-type={finding_target(finding) && elem(finding_target(finding), 0)}
        phx-value-id={finding_target(finding) && elem(finding_target(finding), 1)}
        class={[
          "flex w-full items-start gap-2 rounded-[10px] border px-3 py-2 text-left text-[12px] font-semibold",
          (finding[:level] == :error && "border-[#f1c4b4] bg-[#fdf3ef] text-[#9a3412]") ||
            "border-[#efe1bd] bg-[#fdf8ea] text-[#7a5200]"
        ]}
      >
        {finding[:message]}
      </button>
    </div>
    """
  end

  defp rail_body(%{tab: %{render: module}} = assigns)
       when is_atom(module) and not is_nil(module) do
    ~H"""
    <.live_component
      module={@tab.render}
      id={"pb-kind-rail-#{@tab.key}"}
      session={@session}
      kind={@kind}
      current_user={@current_user}
      overlay={@overlay}
    />
    """
  end

  defp rail_body(%{tab: tab} = assigns), do: Descriptor.render(tab, assigns)

  attr(:kind, :atom, required: true)
  attr(:title, :string, required: true)
  attr(:back, :string, required: true)

  # ON A PHONE THE EDITOR IS NOT OFFERED: below 560px a notice covers the page, in the kind's own
  # words (`chrome` `narrow_notice`) or the builder's, with the way back.
  defp narrow_notice(assigns) do
    assigns = assign(assigns, :notice, narrow_text(Info.chrome_narrow_notice(assigns.kind)))

    ~H"""
    <div
      id="pb-kind-narrow"
      role="alert"
      class="fixed inset-0 z-[95] hidden flex-col items-stretch justify-center gap-3 bg-[#f6f5f2] p-6 max-[560px]:flex"
    >
      <h2 class="m-0 text-[17px] font-bold text-[#17161a]">{@title}</h2>
      <p class="m-0 rounded-[12px] bg-[#f2f1ec] px-3 py-2.5 text-[13px] font-semibold leading-[1.5] text-[#5c5a54]">
        {@notice}
      </p>
      <a
        href={@back}
        class="inline-flex h-11 items-center justify-center rounded-[12px] border border-[#ecebe6] bg-white text-[13.5px] font-bold text-[#3a382f]"
      >
        {gettext("Back")}
      </a>
    </div>
    """
  end

  defp narrow_text({:ok, text}), do: translate(text)

  defp narrow_text(:error),
    do: gettext("This editor needs a larger screen. Open it on a tablet or a computer.")

  attr(:window, :map, required: true)
  attr(:session, :map, required: true)
  attr(:kind, :atom, required: true)
  attr(:current_user, :map, default: nil)
  attr(:overlay, :map, default: %{})

  # A kind's `{:window, module}` or `{:drawer, module}` button: its LiveComponent, over the page. A
  # window is the kind's `chrome` `window` box (its width and corners), in the middle of the page
  # and never taller than the screen; on a phone it takes the whole screen.
  defp window(assigns) do
    assigns = assign(assigns, :box, Info.chrome_window!(assigns.kind))

    ~H"""
    <div
      id="pb-kind-window"
      class={[
        "fixed inset-0 z-[90] flex bg-[#17161a]/[.42]",
        (@window.as == :drawer && "justify-end") ||
          "items-center justify-center px-6 py-8 max-[560px]:p-0"
      ]}
    >
      <div
        id="pb-kind-window-box"
        phx-click-away="close_window"
        style={
          @window.as != :drawer && "max-width:#{@box[:width]}px; border-radius:#{@box[:radius]}px"
        }
        class={[
          "overflow-y-auto bg-white",
          (@window.as == :drawer &&
             "h-full w-full max-w-[480px] shadow-[0_30px_80px_rgba(20,18,26,.42)]") ||
            "max-h-[calc(100vh-64px)] w-full shadow-[0_30px_80px_rgba(23,22,26,.32)] max-[560px]:h-full max-[560px]:max-h-none max-[560px]:!rounded-none"
        ]}
      >
        <.live_component
          module={@window.module}
          id="pb-kind-window-body"
          session={@session}
          kind={@kind}
          current_user={@current_user}
          overlay={@overlay}
          params={@window[:params] || %{}}
        />
      </div>
    </div>
    """
  end

  # The canvas type's component for the view, handed the session, the kind and its scene.
  defp drawn(%{part: {module, function}} = assigns),
    do: apply(module, function, [Map.delete(assigns, :part)])

  defp finding_target(%{node: id}) when is_binary(id), do: {"node", id}
  defp finding_target(%{edge: id}) when is_binary(id), do: {"edge", id}
  defp finding_target(_finding), do: nil

  # THE SAVED STATE IN WORDS, beside the dot: what the last save said, or that one is running, or
  # that a change is not saved yet. The server writes the time in UTC
  # (`MishkaCmsCore.Localized.time/2`, in the admin's language) and names the moment in `data-at`;
  # the `PbLocalTime` hook puts it in the admin's own time zone, as the page editor's draft chip.
  defp saved_at(%{saved_at: %DateTime{} = at}), do: at
  defp saved_at(_session), do: nil

  defp saved_line(_session, _keeping?, error) when is_binary(error),
    do: gettext("Not saved: %{reason}", reason: error)

  defp saved_line(_session, true, _error), do: gettext("Saving…")
  defp saved_line(%{dirty?: true}, _keeping?, _error), do: gettext("Unsaved changes")

  defp saved_line(%{saved_at: %DateTime{} = at, kind: kind}, _keeping?, _error),
    do: kept(Info.editor_persists!(kind), Localized.time(at, :Hm))

  defp saved_line(%{kind: kind}, _keeping?, _error), do: kept(Info.editor_persists!(kind), nil)

  # A kind whose `save/2` writes nowhere (`persists false`) keeps its changes only in the editing
  # session, so it never says they are saved.
  defp kept(true, nil), do: gettext("Saved")
  defp kept(true, time), do: gettext("Saved · %{time}", time: time)
  defp kept(false, nil), do: gettext("Kept in this session")
  defp kept(false, time), do: gettext("Kept in this session · %{time}", time: time)

  defp watching_line(%{holder: nil}, _editors, _user), do: gettext("Nobody is editing it now.")

  defp watching_line(%{holder: %{actor_id: id}}, _editors, %{id: id}),
    do: gettext("You are editing it in another tab.")

  defp watching_line(%{holder: %{actor_id: id}}, editors, _user) do
    case Enum.find(editors, &(&1.id == id)) do
      %{name: name} -> gettext("%{name} is editing. You are watching.", name: name)
      nil -> gettext("Someone else is editing. You are watching.")
    end
  end

  # The record is held by another page of this same admin: a tab they left open.
  defp own_hold?(%{holder: %{actor_id: id}}, %{id: id}), do: true
  defp own_hold?(_hold, _user), do: false

  defp selection_key({type, id}), do: "#{type}:#{id}"
  defp selection_key(nil), do: nil

  # A `{module, function}` label is called with the editor's state: the session and the overlay.
  defp action_label(%{config: %{label: {module, function}}}, session, overlay),
    do: apply(module, function, [%{session: session, overlay: overlay}])

  defp action_label(%{label: label}, _session, _overlay) when is_binary(label),
    do: translate(label)

  defp action_label(%{key: key}, _session, _overlay),
    do: key |> String.replace("_", " ") |> String.capitalize()

  defp icon(%{icon: icon}) when is_binary(icon), do: Panels.icon_name(icon)
  defp icon(%{key: "checks"}), do: :shield
  defp icon(_tab), do: :chevron

  defp view_label(:canvas), do: gettext("Canvas")
  defp view_label(:outline), do: gettext("Outline")
  defp view_label(:code), do: gettext("Code")

  defp translate(text) when is_binary(text), do: Gettext.gettext(MishkaCmsCore.Gettext, text)
  defp translate(other), do: other
end
