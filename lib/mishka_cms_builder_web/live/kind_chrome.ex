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
  drawer. The canvas column is a CSS container (`canvas`): while it is narrower than 720px a
  toolbar button with an icon shows the icon alone, named by its title and `aria-label`, so the
  toolbar never cuts a label.

  The rail draws a tab by its descriptor's `render`: a LiveComponent module, handed `session`,
  `kind`, `id`, `current_user` (who acts, for the tab's own reads and writes) and `overlay` (the
  live state the kind draws over its document, `MishkaCmsBuilderWeb.Live.KindHost`), or a
  `{module, function}` component handed the same assigns
  (`MishkaCmsCore.Builder.Descriptor.render/2`). A kind's window or drawer is handed the same, and `params`: what the
  change that opened it filled in ahead (`%{}` for a button). `checks` is the builder's own: the document's
  problems and what `builder:audit:checks` adds for the kind.

  In the rail's tab strip the tabs that follow the selection are one tab, standing where the first
  of them stands: the one for what is chosen, or, with nothing chosen, the kind's tab for that
  (`config.empty`), else the first of them. Every tab shows its own icon or none, and Checks
  counts the findings.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilderWeb.Live.KindCode
  alias MishkaCmsBuilderWeb.Live.KindHost
  alias MishkaCmsBuilderWeb.Live.KindPreview
  alias MishkaCmsBuilderWeb.Live.KindTree
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsBuilderWeb.Live.Shell
  alias Phoenix.LiveView.JS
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

  The top bar holds, after the title and the saved state, the red dot counting what stops a
  publish (a press opens Checks), the ••• menu, the views as one `Shell.segment/1`, the Preview
  button (`Info.preview?/1`), the kind's own buttons, and the publish button with its menu and the
  version pill (`Info.stage?/1`, `Shell.stage/1`). The toolbar starts with Undo and Redo.

  What the host keeps and this page only draws: `@preview` and `@looking` (while either is set the
  library and the toolbar are dulled and the canvas is read-only), `@code_drawer?` and `@tree`, and,
  when the host assigns them, `@left_tab` (`"library"` or `"layers"`), `@stage` (`%{label, pill}`,
  else read here from the kind's `stage` section), `@code_view` (the Code view's
  `MishkaCmsBuilderWeb.Live.KindCode.editor/1`; without it the text is shown as it is) and
  `@part_code` (the drawer under the canvas). The host draws the History sheet, the shortcut sheet
  and the preview and snapshot bars over this page.
  """
  def page(assigns) do
    assigns =
      assign(assigns,
        narrow_only: @narrow_only,
        library_drawer: @library_drawer,
        rail_drawer: @rail_drawer,
        errors: Enum.count(assigns.findings, &(&1[:level] == :error)),
        read_only?: read_only?(assigns),
        left_hidden?: Map.get(assigns, :left_hidden?, false),
        may_publish?: Map.get(assigns, :may_publish?, true),
        hold_editable?: Map.get(assigns, :holds?, assigns.hold.mine?),
        footer: footer(assigns.kind_host.kind),
        stage_words: stage_words(assigns)
      )

    ~H"""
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
            <Shell.problems_dot
              id="pb-kind-problems-dot"
              count={@errors}
              click={JS.push("set_rail_tab", value: %{tab: "checks"})}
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
        <Shell.more_menu id="pb-kind-more" items={more_items(assigns)} />
        <Shell.segment
          :if={length(@kind_host.views) > 1}
          id="pb-kind-views"
          button_id="pb-kind-view-"
          items={
            Enum.map(@kind_host.views, &%{key: &1.key, label: translate(&1.label), icon: &1.icon})
          }
          value={@session.view}
          event="set_view"
          param="view"
          marked={(assigns[:code_dirty?] && ["code"]) || []}
        />
        <button
          :if={Info.preview?(@kind_host.kind)}
          type="button"
          id="pb-kind-preview"
          phx-click="preview_toggle"
          aria-pressed={to_string(@preview != nil)}
          title={translate(Info.preview_label!(@kind_host.kind)) <> " (⌘P)"}
          class={[
            "inline-flex h-[30px] flex-none items-center gap-1.5 rounded-[9px] border px-[11px] text-[11.5px] font-bold",
            (@preview && "border-[#cfe6d8] bg-[#e6f6ee] text-[#177a53]") ||
              "border-[#ecebe6] bg-white text-[#3a382f] hover:bg-[#f7f6f3]"
          ]}
        >
          <Panels.icon name={:eye} size={13} />
          <span class="max-[1180px]:hidden">{translate(Info.preview_label!(@kind_host.kind))}</span>
        </button>
        <.action
          :for={action <- @kind_host.topbar}
          action={action}
          session={@session}
          overlay={@overlay}
          id={"pb-kind-top-#{action.key}"}
        />
        <Shell.stage
          :if={@stage_words}
          id="pb-kind-stage"
          label={@stage_words.label}
          pill={@stage_words.pill}
          pill_value={%{tab: drafts_tab(@kind_host.sheet_tabs) || "history"}}
          items={stage_items(@kind_host.kind, @kind_host.sheet_tabs, @may_publish?)}
          publish?={@may_publish?}
          problems={@errors}
          refusal={(not @hold.mine? && gettext("Only the editor publishes")) || nil}
        />
        <Shell.avatars current_user={@current_user} editors={@editors} />
      </Shell.top_bar>

      <div
        id="pb-kind-body"
        phx-hook="PbPanes"
        data-keep={@session.section}
        data-role="pb-body"
        data-readonly={@read_only? && "true"}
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
        <Shell.collapsed_rail
          :if={@kind_host.palette != [] and @left_hidden?}
          id="pb-kind-library-rail"
          side={:left}
          click="toggle_left"
          label={gettext("Library")}
          title={gettext("Show the library")}
        />
        <.left_panel
          :if={@kind_host.palette != []}
          kind={@kind_host.kind}
          canvas={@kind_host.canvas}
          scene={@scene}
          left_tab={assigns[:left_tab] || "library"}
          palette={@kind_host.palette}
          tab={@palette_tab || elem(hd(@kind_host.palette), 0)}
          query={@palette_query}
          picked={@picked}
          selection={@session.selection}
          tree={@tree}
          actions={@kind_host.context_actions}
          findings={@findings}
          overlay={@overlay}
          fixed={fixed_rows(assigns)}
          editable?={@hold.mine? and not @read_only?}
          class={[
            @library_drawer,
            @left_hidden? && "min-[900px]:hidden",
            @read_only? && "pointer-events-none opacity-50"
          ]}
        />
        <main id="pb-kind-center" class="@container/canvas relative flex min-w-0 flex-1 flex-col">
          <div
            :if={@session.view == :canvas}
            id="pb-kind-toolbar"
            class={[
              "flex flex-none items-center gap-2 overflow-x-auto border-b border-[#e6e4de] bg-white px-3.5 py-[9px] [scrollbar-width:none] [&::-webkit-scrollbar]:hidden",
              @read_only? && "pointer-events-none opacity-50"
            ]}
          >
            <Shell.history_buttons undo={undo_line(@session)} redo={redo_line(@session)} />
            <span
              :if={@kind_host.toolbar != []}
              class="mx-0.5 h-5 w-px flex-none bg-[#ecebe6]"
            />
            <.action
              :for={action <- @kind_host.toolbar}
              action={action}
              session={@session}
              overlay={@overlay}
              id={"pb-kind-tool-#{action.key}"}
              fold={:canvas}
            />
            <span
              :if={is_binary(@kind_host.loaded[:hint])}
              id="pb-kind-toolbar-hint"
              class="ml-auto min-w-0 truncate pl-3 text-[11.5px] font-medium text-[#6f6d68] max-[1060px]:hidden"
            >
              {@kind_host.loaded[:hint]}
            </span>
          </div>
          <div id="pb-kind-bars" class="contents">
            <KindPreview.looking_bar looking={assigns[:looking]} editable?={@hold_editable?} />
            <KindPreview.bar
              preview={assigns[:preview]}
              overlay={@overlay}
              label={translate(Info.preview_label!(@kind_host.kind))}
            />
          </div>
          <.drawn
            :if={@session.view in [:canvas, :outline]}
            part={{@kind_host.canvas, @session.view}}
            session={@session}
            scene={@scene}
            kind={@kind_host.kind}
            picked={@picked}
            editable?={@hold.mine? and not @read_only?}
            problems={@findings}
            overlay={@overlay}
          />
          <div
            :if={@footer && @session.view in [:canvas, :outline]}
            id="pb-kind-footer"
            class="flex-none"
          >
            <.drawn
              part={@footer}
              session={@session}
              kind={@kind_host.kind}
              overlay={@overlay}
              current_user={@current_user}
            />
          </div>
          <KindCode.drawer :if={@session.view == :canvas and assigns[:part_code]} {@part_code} />
          <div
            :if={@session.view == :code and is_nil(assigns[:code_view])}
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
          <KindCode.editor :if={@session.view == :code and assigns[:code_view]} {@code_view} />
          <.plugin_view
            :for={view <- @kind_host.views}
            :if={view.render != nil and view.key == to_string(@session.view)}
            view={view}
            session={@session}
            kind={@kind_host.kind}
            current_user={@current_user}
            overlay={@overlay}
          />
          <.notices flash={@flash} lifted?={@footer != nil and @session.view in [:canvas, :outline]} />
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
          tabs={rail_strip(@kind_host.rails, @session.selection, @findings)}
          tab={open_tab(@kind_host.rails, @rail.tab, @session.selection)}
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
              :if={tab.key == open_tab(@kind_host.rails, @rail.tab, @session.selection)}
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
        submit="command_run"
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

  # The canvas, the library and the toolbar are read-only while a preview runs or an older draft
  # or version is looked at.
  defp read_only?(assigns), do: assigns[:preview] != nil or assigns[:looking] != nil

  attr(:view, :map, required: true)
  attr(:session, :map, required: true)
  attr(:kind, :atom, required: true)
  attr(:current_user, :map, default: nil)
  attr(:overlay, :map, default: %{})

  # A `builder:views` plugin's view, drawn in place of the canvas by its descriptor's `render`.
  defp plugin_view(%{view: %{render: module}} = assigns)
       when is_atom(module) and not is_nil(module) do
    ~H"""
    <div id={"pb-kind-view-body-#{@view.key}"} class="min-h-0 flex-1 overflow-auto">
      <.live_component
        module={@view.render}
        id={"pb-kind-view-#{@view.key}-body"}
        session={@session}
        kind={@kind}
        current_user={@current_user}
        overlay={@overlay}
      />
    </div>
    """
  end

  defp plugin_view(assigns) do
    ~H"""
    <div id={"pb-kind-view-body-#{@view.key}"} class="min-h-0 flex-1 overflow-auto">
      {Descriptor.render(@view, assigns)}
    </div>
    """
  end

  @notices [
    success: %{icon: "hero-check-circle", colour: "[background:#16a34a]", after: 5000},
    info: %{icon: "hero-information-circle", colour: "[background:#2563eb]", after: 5000},
    warning: %{icon: "hero-exclamation-triangle", colour: "[background:#b45309]", after: 8000},
    error: %{icon: "hero-x-circle", colour: "[background:#dc2626]", after: 8000}
  ]

  attr(:flash, :map, required: true)
  attr(:lifted?, :boolean, default: false, doc: "whether a kind's footer is drawn under them")

  @doc """
  The page's notices, as the core's flash group draws them (`MishkaCmsCore.Layouts.flash_group/1`,
  the same ids and the same `FlashAutoDismiss` hook), at the bottom-left of the canvas column, so
  they never cover the rail's tabs, the toolbar or the top bar's buttons. One of each kind shows at
  a time, stacked. A confirmation or an info leaves after 5 seconds; a warning or an error, such as
  a refused connection, after 8, long enough to be read while the hand is still on the canvas, and
  a press closes any of them at once. Over a kind's footer they sit above it (`lifted?`).
  """
  def notices(assigns) do
    assigns = assign(assigns, :notices, @notices)

    ~H"""
    <div
      id="mishka-flash"
      class={[
        "pointer-events-none absolute start-4 z-[60] flex max-w-[calc(100%-2rem)] flex-col items-start gap-2",
        (@lifted? && "bottom-[72px]") || "bottom-4"
      ]}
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
        title={gettext("Press to close")}
        class={[
          "pointer-events-auto flex max-w-[28rem] cursor-pointer items-start gap-2 rounded-lg px-4 py-3 font-[system-ui,sans-serif] text-[13px] text-white [box-shadow:0_4px_12px_rgba(0,0,0,0.15)]",
          notice.colour
        ]}
      >
        <CoreComponents.icon name={notice.icon} class="mt-0.5 size-5 shrink-0" />
        <span>{message}</span>
        <CoreComponents.icon name="hero-x-mark" class="mt-0.5 size-4 shrink-0 opacity-70" />
      </div>
    </div>
    """
  end

  attr(:kind, :atom, required: true)

  attr(:canvas, :atom,
    required: true,
    doc: "the canvas type, whose `tree/1` gives the Layers rows"
  )

  attr(:scene, :any, default: nil)
  attr(:left_tab, :string, default: "library", doc: "`\"library\"` or `\"layers\"`")
  attr(:palette, :list, required: true)
  attr(:tab, :string, required: true)
  attr(:query, :string, default: "")
  attr(:picked, :string, default: nil)
  attr(:selection, :any, default: nil)
  attr(:tree, :map, default: %{filter: "", collapsed: []})
  attr(:actions, :list, default: [])
  attr(:findings, :list, default: [], doc: "the document's findings, drawn as the rows' dots")
  attr(:fixed, :list, default: [], doc: "the rows the kind keeps where they are")
  attr(:overlay, :map, default: %{}, doc: "the kind's live state, drawn on the Layers rows")
  attr(:editable?, :boolean, default: true)
  attr(:class, :any, default: nil)

  @doc """
  The left panel: the library, and beside it the Layers tab when the kind offers it
  (`MishkaCmsCore.Builder.Kind.Info.tree?/1`), switched by the same tab strip as the rail's
  (`Shell.tab_strip/1`), which pushes `set_left_tab` `{tab}`. The Layers tab is
  `MishkaCmsBuilderWeb.Live.KindTree`, fed by the canvas's `tree/1`. The chevron at its top
  pushes `toggle_left`: folded, the page draws the 34px Library strip in its place, which opens it
  again, so a narrow window gives the canvas the room.
  """
  def left_panel(assigns) do
    assigns =
      assign(assigns,
        tree?: Info.tree?(assigns.kind),
        width: Info.chrome_library_width!(assigns.kind)
      )

    ~H"""
    <aside
      id="pb-kind-library"
      aria-label={gettext("Library")}
      style={"width:#{@width}px"}
      class={["flex flex-none flex-col border-r border-[#e6e4de] bg-white", @class]}
    >
      <div class="flex flex-none items-center gap-1 px-3.5 pt-3">
        <Shell.tab_strip
          :if={@tree?}
          id="pb-kind-left-tabs"
          button_id="pb-kind-left-"
          tabs={[
            %{key: "library", label: gettext("Library"), icon: :grid},
            %{key: "layers", label: gettext("Layers"), icon: :layers}
          ]}
          tab={@left_tab}
          tab_event="set_left_tab"
        />
        <button
          type="button"
          id="pb-kind-library-collapse"
          phx-click="toggle_left"
          title={gettext("Collapse panel")}
          aria-label={gettext("Collapse panel")}
          class="ml-auto grid h-[30px] w-5 flex-none place-items-center text-[#a8a5a0] hover:text-[#4f4bcc] max-[900px]:hidden"
        >
          <Panels.icon name={:chevron} size={13} class="rotate-180" />
        </button>
      </div>
      <.library
        :if={not @tree? or @left_tab != "layers"}
        palette={@palette}
        tab={@tab}
        query={@query}
        picked={@picked}
      />
      <div :if={@tree? and @left_tab == "layers"} id="pb-kind-layers" class="min-h-0 flex-1">
        <KindTree.tree
          rows={tree_rows(@canvas, @scene)}
          selection={@selection}
          filter={@tree[:filter] || ""}
          collapsed={@tree[:collapsed] || []}
          actions={@actions}
          editable?={@editable?}
          findings={@findings}
          fixed={@fixed}
          kind={@kind}
          overlay={@overlay}
        />
      </div>
    </aside>
    """
  end

  # The Layers rows that stay where they are, asked of the canvas only while Layers is open.
  defp fixed_rows(%{left_tab: "layers", kind_host: %{canvas: canvas}, session: session} = assigns) do
    case function_exported?(canvas, :fixed, 2) do
      true ->
        canvas.fixed(
          session,
          KindHost.ctx(assigns.current_user, %{"id" => session.resource_id}, session.token)
        )

      false ->
        []
    end
  end

  defp fixed_rows(_assigns), do: []

  defp tree_rows(canvas, scene) do
    case scene != nil and function_exported?(canvas, :tree, 1) do
      true -> canvas.tree(scene)
      false -> []
    end
  end

  attr(:palette, :list, required: true)
  attr(:tab, :string, required: true)
  attr(:query, :string, default: "")
  attr(:picked, :string, default: nil)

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
    <div id="pb-kind-library-body" class="flex min-h-0 flex-1 flex-col">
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
    </div>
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

  attr(:action, :map, required: true)
  attr(:session, :map, required: true)
  attr(:overlay, :map, default: %{})
  attr(:id, :string, required: true)

  attr(:fold, :atom,
    values: [nil, :canvas],
    default: nil,
    doc: "`:canvas` shows the icon alone while the canvas column is narrower than 720px"
  )

  defp action(assigns) do
    assigns =
      assign(assigns, :label, action_label(assigns.action, assigns.session, assigns.overlay))

    ~H"""
    <button
      type="button"
      id={@id}
      phx-click="kind_action"
      phx-value-key={@action.key}
      title={@label}
      aria-label={@label}
      class={[
        "inline-flex h-[30px] flex-none items-center gap-1.5 rounded-[9px] border px-[11px] text-[11.5px] font-bold",
        (@action.config[:primary] && "border-[#4f4bcc] bg-[#4f4bcc] text-white hover:bg-[#3f3bb8]") ||
          "border-[#ecebe6] bg-white text-[#3a382f] hover:bg-[#f7f6f3]"
      ]}
    >
      <Panels.icon :if={@action.icon} name={Panels.icon_name(@action.icon)} size={13} />
      <span class={folded(@fold, @action.icon)}>{@label}</span>
    </button>
    """
  end

  defp folded(:canvas, icon) when not is_nil(icon), do: "@max-[720px]/canvas:sr-only"
  defp folded(_fold, _icon), do: nil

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

  # The kind's `chrome footer`: drawn along the foot of the canvas, handed the session, the kind,
  # the overlay and who looks.
  defp footer(kind) do
    case Info.chrome_footer(kind) do
      {:ok, {module, function}} -> {module, function}
      :error -> nil
    end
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

  defp rail_strip(rails, selection, findings) do
    chosen = chosen_tab(rails, selection)

    rails
    |> Enum.reduce({[], false}, fn tab, {acc, placed?} ->
      case {follows?(tab), placed?} do
        {true, false} -> {[strip_tab(chosen, findings) | acc], true}
        {true, true} -> {acc, true}
        {false, _placed} -> {[strip_tab(tab, findings) | acc], placed?}
      end
    end)
    |> elem(0)
    |> Enum.reverse()
  end

  defp strip_tab(tab, findings) do
    %{
      key: tab.key,
      label: translate(tab.label),
      icon: Panels.known_icon(tab.icon),
      count: (tab.key == "checks" && length(findings)) || nil
    }
  end

  defp follows?(%{config: config}), do: config[:selection] != nil or config[:empty] == true

  defp chosen_tab(rails, {type, _id}) do
    Enum.find(rails, &(&1.config[:selection] == type)) || chosen_tab(rails, nil)
  end

  defp chosen_tab(rails, nil) do
    Enum.find(rails, &(&1.config[:empty] == true)) ||
      Enum.find(rails, &(&1.config[:selection] != nil))
  end

  # The open tab: the host's, except that a tab following the selection opens as the one for
  # what is chosen now.
  defp open_tab(rails, open, selection) do
    case Enum.find(rails, &(&1.key == open)) do
      nil -> open || ""
      tab -> (follows?(tab) && chosen_tab(rails, selection).key) || tab.key
    end
  end

  # THE ••• MENU of a kind: the steps of this session, the sheet, the palette, the view.
  defp more_items(assigns) do
    %{session: session, kind_host: %{kind: kind, sheet_tabs: tabs}} = assigns
    past = length(session.past)
    total = past + length(session.future)
    drafts = drafts_tab(tabs)

    [
      %{
        id: "pb-kind-more-undo",
        event: "undo",
        icon: :undo,
        label: gettext("Undo"),
        hint: "#{past}/#{total}",
        badge: "⌘Z",
        disabled: past == 0
      },
      %{
        id: "pb-kind-more-redo",
        event: "redo",
        icon: :redo,
        label: gettext("Redo"),
        badge: "⇧⌘Z",
        disabled: session.future == []
      },
      :divider,
      %{
        id: "pb-kind-more-history",
        event: "open_sheet",
        value: %{tab: "history"},
        icon: :history,
        label: gettext("History"),
        description: gettext("Every change of this session; go back to any of them")
      }
    ] ++
      ((drafts &&
          [
            %{
              id: "pb-kind-more-drafts",
              event: "open_sheet",
              value: %{tab: drafts},
              icon: :layers,
              label: gettext("Drafts and versions")
            },
            %{
              id: "pb-kind-more-save-draft",
              event: "draft_save_as",
              icon: :draft,
              label: gettext("Save a named draft"),
              badge: "⌘S"
            }
          ]) || []) ++
      [
        :divider,
        %{
          id: "pb-kind-more-command",
          event: "toggle_command",
          icon: :search,
          accent: true,
          label: gettext("Command palette"),
          badge: "⌘K"
        },
        %{
          id: "pb-kind-more-fit",
          event: "shortcut",
          value: %{key: "fit"},
          icon: :frames,
          label: gettext("Fit to screen"),
          badge: "⇧1"
        },
        %{
          id: "pb-kind-more-shortcuts",
          event: "shortcut",
          value: %{key: "help"},
          icon: :key,
          label: gettext("Shortcuts"),
          badge: "?"
        }
      ] ++
      ((:code in Info.editor_views!(kind) &&
          [
            %{
              id: "pb-kind-more-download",
              event: "code_download",
              icon: :download,
              label: gettext("Download the code")
            }
          ]) || [])
  end

  # The sheet's tab for named drafts and versions: the one whose descriptor says `drafts: true`,
  # else the first a plugin adds after History; `nil` when there is none.
  defp drafts_tab(tabs) do
    case Enum.find(tabs, &(&1.config[:drafts] == true)) ||
           Enum.find(tabs, &(&1.key != "history")) do
      %{key: key} -> key
      nil -> nil
    end
  end

  defp stage_items(kind, tabs, may_publish?) do
    drafts = drafts_tab(tabs)

    ((may_publish? &&
        [
          %{
            key: "publish",
            label: gettext("Publish"),
            event: "stage_publish",
            icon: :rocket,
            description: gettext("Make the draft live, with a note on what changed.")
          }
        ]) || []) ++
      ((drafts &&
          [
            %{
              key: "save-draft",
              label: gettext("Save a named draft"),
              event: "draft_save_as",
              icon: :draft,
              description: gettext("Keep this draft under a name to come back to.")
            },
            %{
              key: "drafts",
              label: gettext("Drafts and versions"),
              event: "open_sheet",
              value: %{tab: drafts},
              icon: :layers,
              description: gettext("Open a named draft, or look at an older version.")
            }
          ]) || []) ++
      ((snapshots?(kind) &&
          [
            %{
              key: "live-again",
              label: gettext("Start again from the live version"),
              event: "snapshot_use",
              value: %{ref: "live"},
              icon: :refresh,
              description: gettext("The draft becomes what is live now. Undo brings yours back.")
            }
          ]) || [])
  end

  defp snapshots?(kind) do
    document = Info.editor_document!(kind)
    Code.ensure_loaded?(document) and function_exported?(document, :snapshot, 2)
  end

  defp stage_words(%{stage: stage}), do: stage

  defp stage_words(%{kind_host: %{kind: kind}, session: session} = assigns) do
    case Info.stage?(kind) do
      true ->
        ctx = KindHost.ctx(assigns[:current_user], %{"id" => session.resource_id}, session.token)

        %{
          label: worded(Info.stage_label(kind), ctx) || gettext("Publish"),
          pill: worded(Info.stage_pill(kind), ctx)
        }

      false ->
        nil
    end
  end

  defp worded({:ok, text}, _ctx) when is_binary(text), do: translate(text)
  defp worded({:ok, {module, function}}, ctx), do: apply(module, function, [ctx])
  defp worded(:error, _ctx), do: nil

  # Undo and Redo name the change they step over.
  defp undo_line(%{past: [%{label: label} | _rest]}), do: label
  defp undo_line(_session), do: nil

  defp redo_line(%{future: [%{label: label} | _rest]}), do: label
  defp redo_line(_session), do: nil

  defp translate(text) when is_binary(text), do: Gettext.gettext(MishkaCmsCore.Gettext, text)
  defp translate(other), do: other
end
