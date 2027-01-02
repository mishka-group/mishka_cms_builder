# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindChrome do
  @moduledoc """
  What the builder page draws for an editor kind (`MishkaCmsBuilderWeb.Live.KindHost`), built from
  the same `MishkaCmsBuilderWeb.Live.Shell` parts as the page editor: the top bar
  (`MishkaCmsBuilderWeb.Live.KindTopbar`); the toolbar over the canvas, with the kind's hint at its end when its document's `load/1`
  answers one (`hint: "Drag a group by its title."`, a sentence on how to use the canvas); the
  canvas type's drawing of the document; the two panels; the ⌘K palette; and a kind's window or
  drawer. The canvas column is a CSS container (`canvas`): while it is narrower than 720px a
  toolbar button with an icon shows the icon alone, named by its title and `aria-label`, so the
  toolbar never cuts a label; a toolbar still too narrow hands its buttons other than the primary
  one to a ••• menu at its end (`MishkaCmsBuilderWeb.Live.Shell.overflow_bar/1`).

  The panels are laid out as the page editor's. The left panel (`Shell.side_panel/1`, the kind's
  `chrome left_width` wide, 260 to 560 pixels by its grip) holds the Library and the Inspector:
  the kind's tabs that follow the selection, shown as one tab for what is chosen
  (`inspector/1`), and a plugin's tab that asks for the left. The right rail (`Shell.rail/1`)
  holds Layers, Assistant and Audit, then the kind's other tabs and a plugin's
  (`MishkaCmsBuilderWeb.Live.KindParts.rails/2`).

  A panel draws a tab by its descriptor's `render`: a LiveComponent module, handed `session`,
  `kind`, `id`, `current_user` (who acts, for the tab's own reads and writes), `overlay` (the
  live state the kind draws over its document, `MishkaCmsBuilderWeb.Live.KindHost`),
  `editable?` (`false` while this page only watches, looks at a version or runs a preview: a form
  then shows its fields read-only; the session's funnel refuses its changes either way) and
  `locked` (why, in a sentence for the person, or `nil`), or a
  `{module, function}` component handed the same assigns
  (`MishkaCmsCore.Builder.Descriptor.render/2`). A kind's window or drawer is handed the same but `locked`, and
  `params`: what the change that opened it filled in ahead (`%{}` for a button). Layers,
  Assistant and Audit are the builder's own: `MishkaCmsBuilderWeb.Live.KindTree` over the canvas's
  `tree/1`, `MishkaCmsBuilderWeb.Live.KindAssistant.empty/1`, and
  `MishkaCmsBuilderWeb.Live.KindAudit.tab/1`, whose tab counts the errors and warnings among the findings.

  Both panels sit in one wrapper each that is always in the page, so folding one never adds a node
  before the canvas: an added node there makes LiveView rebuild the canvas column, which loses its
  scroll. The Layers rows that stay where they are (`Canvas.fixed/2`) are asked of the canvas
  only while Layers is open.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.LibraryEntry
  alias MishkaCmsBuilderWeb.Live.AgentConnect
  alias MishkaCmsBuilderWeb.Live.KindAssistant
  alias MishkaCmsBuilderWeb.Live.KindAudit
  alias MishkaCmsBuilderWeb.Live.KindCode
  alias MishkaCmsBuilderWeb.Live.KindHost
  alias MishkaCmsBuilderWeb.Live.KindParts
  alias MishkaCmsBuilderWeb.Live.KindPreview
  alias MishkaCmsBuilderWeb.Live.KindTopbar
  alias MishkaCmsBuilderWeb.Live.KindTree
  alias MishkaCmsBuilderWeb.Live.PageAgents
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsBuilderWeb.Live.Shell
  alias Phoenix.LiveView.JS
  alias MishkaCmsCore.Builder.Descriptor
  alias MishkaCmsCore.Builder.Kind.Info
  alias MishkaCmsCoreWeb.Live.Admin.{Ask, Leave}

  @narrow_only "hidden max-[900px]:flex"

  @library_drawer "max-[900px]:absolute max-[900px]:inset-y-0 max-[900px]:left-[34px] max-[900px]:z-30 max-[900px]:hidden max-[900px]:shadow-[0_16px_44px_rgba(20,18,26,.2)] max-[900px]:[[data-open-library]_&]:flex"

  @rail_drawer "max-[900px]:absolute max-[900px]:inset-y-0 max-[900px]:right-[34px] max-[900px]:z-30 max-[900px]:hidden max-[900px]:shadow-[0_16px_44px_rgba(20,18,26,.2)] max-[900px]:[[data-open-rail]_&]:flex"

  @doc """
  The whole page.

  Below 560px, a phone's width, the editor is not offered: a notice in the kind's words
  (`chrome` `narrow_notice`) covers it, with the way back. Below 900px, a tablet's width, the
  canvas keeps the screen: the two panels leave the row and become drawers over it
  (`Shell.drawer_width/0` wide, over a shade a press on which closes them), each opened
  and closed by pressing its 34px strip on the screen's edge (`Phoenix.LiveView.JS` sets
  `data-open-library` or `data-open-rail` on the body, and the press opens the panel if it was
  folded), and the toolbar stays one row: what does not fit moves into its own ••• menu
  (`Shell.overflow_bar/1`). One drawer is open at a time:
  opening one closes the other, and Escape closes both. Picking a library entry closes the
  drawer, so the group it goes into can be pressed.

  The top bar is `MishkaCmsBuilderWeb.Live.KindTopbar.bar/1`. The toolbar starts with Undo and
  Redo, then the kind's `toolbar` buttons (`KindTopbar.action/1`).

  What the host keeps and this page only draws: `@preview` and `@looking` (while either is set the
  library and the toolbar are dulled and the canvas is read-only), `@code_drawer?` and `@tree`, and,
  when the host assigns them, `@left_tab` (`"library"`, `"inspector"` or a plugin's left tab; the
  first the panel has when unset), `@left_width`, `@inspector_dot?` (a dot on the Inspector's tab
  while it is not open: a part was just added and chosen), `@stage` (`%{label, pill}`, else read
  here from the kind's `stage` section), `@code_view` (the Code view's
  `MishkaCmsBuilderWeb.Live.KindCode.editor/1`; without it the text is shown as it is),
  `@part_code` (the drawer under the canvas) and `@marks` (the kind's marks, handed to the canvas
  and the Layers rows). The host draws the History sheet, the shortcut sheet and the preview and
  snapshot bars over this page.
  """
  def page(assigns) do
    assigns =
      assign(assigns,
        narrow_only: @narrow_only,
        library_drawer: [Shell.drawer_width(), @library_drawer],
        rail_drawer: [Shell.drawer_width(), @rail_drawer],
        read_only?: read_only?(assigns),
        left_hidden?: Map.get(assigns, :left_hidden?, false),
        may_publish?: Map.get(assigns, :may_publish?, true),
        marks: Map.get(assigns, :marks, %{}),
        hold_editable?: Map.get(assigns, :holds?, assigns.hold.mine?),
        editable?: assigns.hold.mine? and not read_only?(assigns),
        watching: watching(assigns),
        way_out: way_out(assigns),
        refusal: refusal(assigns),
        locked: KindHost.locked_said(assigns),
        footer: footer(assigns.kind_host.kind),
        left_tabs: left_tabs(assigns.kind_host),
        right_tab: right_tab(assigns.kind_host.rails.right, assigns.rail.tab)
      )

    assigns =
      assign(assigns, :left_tab, left_tab(assigns.left_tabs, assigns[:left_tab]))

    ~H"""
    <div
      id="pb-root"
      phx-hook="PbShortcuts"
      data-kind={@session.section}
      data-selection={selection_key(@session.selection)}
      class="flex h-screen flex-col overflow-hidden bg-(--pb-work) font-[Manrope,ui-sans-serif,system-ui,sans-serif] text-(--pb-text) antialiased [&_button]:cursor-pointer [&_button:disabled]:cursor-not-allowed"
    >
      <span id="pb-kind-clip" phx-hook="PbClip" data-kind={@session.section} hidden></span>
      <span
        id="pb-kind-leave"
        phx-hook="PbLeaveGuard"
        data-armed={to_string(Leave.changed?(assigns) and is_nil(@question))}
        data-asking={to_string(not is_nil(@question))}
        data-forms="true"
        data-unapplied={unapplied(assigns)}
        hidden
      ></span>
      <KindTopbar.bar
        kind_host={@kind_host}
        session={@session}
        hold={@hold}
        editors={@editors}
        agent_working={assigns[:agent_working] || %{}}
        current_user={@current_user}
        findings={@findings}
        keeping?={@keeping?}
        save_error={@save_error}
        preview={assigns[:preview]}
        overlay={@overlay}
        stage={Map.get(assigns, :stage, :read)}
        may_publish?={@may_publish?}
        refusal={@refusal}
        code_dirty?={assigns[:code_dirty?] || false}
      />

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
        <Shell.drawer_backdrop
          id="pb-kind-backdrop"
          click={
            JS.remove_attribute("data-open-library", to: "#pb-kind-body")
            |> JS.remove_attribute("data-open-rail", to: "#pb-kind-body")
          }
          class="max-[900px]:[[data-open-library]_&]:block max-[900px]:[[data-open-rail]_&]:block"
        />
        <Shell.collapsed_rail
          :if={@left_tabs != []}
          id="pb-kind-left-strip"
          side={:left}
          click={
            JS.push("set_left_tab", value: %{tab: @left_tab})
            |> JS.toggle_attribute({"data-open-library", "true"}, to: "#pb-kind-body")
            |> JS.remove_attribute("data-open-rail", to: "#pb-kind-body")
          }
          label={left_label(@left_tabs)}
          title={gettext("Show the panel")}
          class={@narrow_only}
        />
        <Shell.side_panel
          :if={@left_tabs != []}
          id="pb-left"
          panel="left"
          hidden={@left_hidden?}
          width={assigns[:left_width] || Info.chrome_left_width!(@kind_host.kind)}
          var="--pb-kind-left-w"
          min={260}
          max={560}
          tabs={Enum.map(@left_tabs, &{&1.key, &1.label, &1.icon})}
          tab={@left_tab}
          tab_event="set_left_tab"
          toggle_event="toggle_left"
          rail_label={left_label(@left_tabs)}
          rail_title={gettext("Show the panel")}
          marked={(assigns[:inspector_dot?] && @left_tab != "inspector" && ["inspector"]) || []}
          class={@library_drawer}
        >
          <.library
            :if={@left_tab == "library"}
            palette={@kind_host.palette}
            tab={@palette_tab}
            query={@palette_query}
            picked={@picked}
            class={[
              Shell.island(@kind_host.kind),
              @read_only? && "pointer-events-none opacity-50",
              @watching && "opacity-60 [&_[data-graph-entry]]:cursor-not-allowed"
            ]}
            current_user={@current_user}
          />
          <div
            :for={tab <- List.wrap(KindParts.drawn(@kind_host.palette, @palette_tab))}
            :if={@left_tab == "library"}
            id="pb-kind-library-drawn"
            class="min-h-0 flex-1 overflow-y-auto"
          >
            <.rail_body
              tab={tab}
              session={@session}
              kind={@kind_host.kind}
              current_user={@current_user}
              overlay={@overlay}
              editable?={@editable?}
              locked={@locked}
              query={@palette_query}
              search_target="#pb-kind-library-body"
            />
          </div>
          <.inspector
            :if={@left_tab == "inspector"}
            rails={@kind_host.rails.left}
            session={@session}
            kind={@kind_host.kind}
            canvas={@kind_host.canvas}
            scene={@scene}
            title={@kind_host.loaded.title}
            findings={@findings}
            current_user={@current_user}
            overlay={@overlay}
            editable?={@editable?}
            locked={@locked}
          />
          <div
            :for={tab <- @kind_host.rails.left}
            :if={tab.key == @left_tab}
            id={"pb-kind-left-#{tab.key}"}
            class="min-h-0 flex-1 overflow-y-auto"
          >
            <.rail_body
              tab={tab}
              session={@session}
              kind={@kind_host.kind}
              findings={@findings}
              current_user={@current_user}
              overlay={@overlay}
              editable?={@editable?}
              locked={@locked}
            />
          </div>
        </Shell.side_panel>
        <main id="pb-kind-center" class="@container/canvas relative flex min-w-0 flex-1 flex-col">
          <div
            :if={@session.view == :canvas}
            id="pb-kind-toolbar"
            phx-hook="PbFit"
            data-overflow
            class={[
              "flex flex-none items-center gap-2 border-b border-(--pb-border-strong) bg-(--pb-chrome) px-3.5 py-[9px]",
              @read_only? && "pointer-events-none opacity-50"
            ]}
          >
            <Shell.history_buttons undo={undo_line(@session)} redo={redo_line(@session)} />
            <span
              :if={@kind_host.toolbar != []}
              class="mx-0.5 h-5 w-px flex-none bg-(--pb-border)"
            />
            <KindTopbar.action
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
              class="ml-auto min-w-0 truncate pl-3 text-[11.5px] font-medium text-(--pb-text-hint) max-[1060px]:hidden"
            >
              {@kind_host.loaded[:hint]}
            </span>
            <Shell.more_menu
              id="pb-kind-toolbar-more"
              only_overflow
              overflow={
                for action <- @kind_host.toolbar,
                    action.config[:primary] != true,
                    do:
                      KindTopbar.overflow_action(
                        action,
                        "pb-kind-tool-#{action.key}",
                        @session,
                        @overlay
                      )
              }
            />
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
            library?={@kind_host.palette != []}
            editable?={@hold.mine? and not @read_only?}
            watching={@watching}
            way_out={@way_out}
            problems={@findings}
            overlay={@overlay}
            marks={@marks}
          />
          <div
            :if={@footer && @session.view in [:canvas, :outline]}
            id="pb-kind-footer"
            data-pb-island={Shell.island?(@kind_host.kind)}
            class={["flex-none", Shell.island(@kind_host.kind)]}
          >
            <.drawn
              part={@footer}
              session={@session}
              kind={@kind_host.kind}
              overlay={@overlay}
              current_user={@current_user}
              editable?={@editable?}
            />
          </div>
          <KindCode.drawer :if={@session.view == :canvas and assigns[:part_code]} {@part_code} />
          <div
            :if={@session.view == :code and is_nil(assigns[:code_view])}
            id="pb-kind-code"
            class="min-h-0 flex-1 overflow-auto bg-(--pb-work-canvas) p-6"
          >
            <div class="mx-auto max-w-3xl rounded-[12px] border border-(--pb-border-strong) bg-(--pb-float)">
              <div class="flex items-center gap-2 border-b border-(--pb-divider) px-4 py-2.5 text-[12px] font-semibold text-(--pb-text-muted)">
                <span class="flex-1">{gettext("The document as data, as a save writes it.")}</span>
                <button
                  type="button"
                  id="pb-kind-code-copy"
                  phx-hook="PbCopy"
                  data-copy={@code}
                  class="rounded-[8px] border border-(--pb-border) px-2.5 py-1 text-[11.5px] font-bold text-(--pb-text-2)"
                >
                  {gettext("Copy")}
                </button>
              </div>
              <pre
                id="pb-kind-code-text"
                class="overflow-auto p-4 font-['JetBrains_Mono',monospace] text-[12px] leading-[1.55] text-(--pb-text-code)"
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
            editable?={@editable?}
          />
          <.notices
            flash={@flash}
            undo={assigns[:toast_undo]}
            action={toast_action(assigns[:toast_action])}
            lifted?={@footer != nil and @session.view in [:canvas, :outline]}
          />
        </main>

        <Shell.rail
          :if={@kind_host.rails.right != []}
          id="pb-kind-rail"
          panel="kind-rail"
          hidden={@rail.hidden?}
          width={@rail.width}
          var="--pb-kind-rail-w"
          min={260}
          max={560}
          tabs={Enum.map(@kind_host.rails.right, &strip_tab(&1, @findings))}
          tab={@right_tab}
          tab_event="set_rail_tab"
          toggle_event={
            JS.push("toggle_rail") |> JS.remove_attribute("data-open-rail", to: "#pb-kind-body")
          }
          rail_label={gettext("Panel")}
          rail_title={gettext("Show the panel")}
          class={@rail_drawer}
        >
          <KindAssistant.agents
            :if={@right_tab == "assistant" and is_map(assigns[:agent_card])}
            card={@agent_card}
            current_user={@current_user}
            activity={
              PageAgents.activity(@editors, %{
                working: assigns[:agent_working],
                idle: assigns[:agent_idle],
                recent: assigns[:agent_recent]
              })
            }
            about={assigns[:agent_about]}
            history={%{tab: "history"}}
            now={assigns[:agent_now]}
            connect={assigns[:agent_connect]}
          />
          <div class="min-h-0 flex-1 overflow-y-auto">
            <.rail_body
              :for={tab <- @kind_host.rails.right}
              :if={tab.key == @right_tab}
              tab={tab}
              session={@session}
              kind={@kind_host.kind}
              findings={@findings}
              current_user={@current_user}
              overlay={@overlay}
              editable?={@editable?}
              locked={@locked}
              layers={layers(assigns)}
              palette={@kind_host.palette}
              may_publish?={@may_publish?}
              refusal={@refusal}
              stage={(is_map(assigns[:stage]) && @stage) || %{}}
            />
          </div>
        </Shell.rail>
        <Shell.collapsed_rail
          :if={@kind_host.rails.right != []}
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
        commands={
          KindHost.commands(
            @kind_host.commands,
            @may_publish?,
            KindHost.hidden_actions(
              @kind_host.topbar,
              KindHost.action_ctx(%{
                session: @session,
                current_user: @current_user,
                overlay: @overlay
              })
            )
          )
        }
        goto={@kind_host.goto}
        command_query={@command_query}
        submit="command_run"
      />
      <.narrow_notice
        kind={@kind_host.kind}
        title={@kind_host.loaded.title}
        back={Map.get(@kind_host.loaded, :back, "/admin/dashboard")}
      />
      <span
        :if={assigns[:focus_field]}
        id={"pb-kind-focus-#{@focus_field.at}"}
        data-focus-to={@focus_field.to}
        phx-mounted={JS.focus(to: @focus_field.to)}
        hidden
      />
      <.window
        :if={@window}
        window={@window}
        session={@session}
        kind={@kind_host.kind}
        current_user={@current_user}
        overlay={@overlay}
        editable?={@editable?}
      />
      <AgentConnect.dialog
        :if={is_map(assigns[:agent_card]) and is_map(assigns[:agent_connect])}
        card={@agent_card}
        connect={@agent_connect}
      />
      <%!-- The question over the window or the sheet, drawn last: their Escape is heard first. --%>
      <div id="pb-kind-question" class="relative z-[97]">
        <Ask.window question={@question} />
      </div>
    </div>
    """
  end

  # What the browser asks before the page is left with text of the Code view that is not applied.
  defp unapplied(%{session: %{view: :code}, code_view: %{} = code}) do
    if code.writable? or code.typed_in,
      do: gettext("Your code is not applied yet. Leave and lose it?")
  end

  defp unapplied(_assigns), do: nil

  defp read_only?(assigns), do: assigns[:preview] != nil or assigns[:looking] != nil

  # What a page that may not change the draft now says to a person who tries (`nil` while it may):
  # the Library is muted by it and the canvas answers a press, a drag and an arrow key with it. The
  # canvas puts the way out of it beside the sentence, when it is this page's own to take.
  defp watching(%{hold: %{mine?: true}}), do: nil
  defp watching(assigns), do: KindHost.locked_said(assigns)

  defp way_out(%{looking: %{}}),
    do: %{label: gettext("Back to the draft"), event: "snapshot_leave"}

  defp way_out(%{preview: %{}}), do: %{label: gettext("Back to editing"), event: "preview_leave"}
  defp way_out(_assigns), do: nil

  # Why this page may not publish now, said by the top bar's Publish and the Audit alike: nil while
  # it holds the draft; the host's frozen sentence while a preview runs or a version is looked at;
  # else it only watches another person's (or another tab's) edit.
  defp refusal(%{hold: %{mine?: true}}), do: nil
  defp refusal(%{frozen: why}) when is_binary(why), do: why
  defp refusal(_assigns), do: gettext("Only the editor publishes")

  attr(:view, :map, required: true)
  attr(:session, :map, required: true)
  attr(:kind, :atom, required: true)
  attr(:current_user, :map, default: nil)
  attr(:overlay, :map, default: %{})
  attr(:editable?, :boolean, default: true, doc: "whether this page may change the document now")

  defp plugin_view(%{view: %{render: module}} = assigns)
       when is_atom(module) and not is_nil(module) do
    ~H"""
    <div
      id={"pb-kind-view-body-#{@view.key}"}
      data-pb-island
      class={["min-h-0 flex-1 overflow-auto", Shell.island()]}
    >
      <.live_component
        module={@view.render}
        id={"pb-kind-view-#{@view.key}-body"}
        session={@session}
        kind={@kind}
        current_user={@current_user}
        overlay={@overlay}
        editable?={@editable?}
      />
    </div>
    """
  end

  defp plugin_view(assigns) do
    ~H"""
    <div
      id={"pb-kind-view-body-#{@view.key}"}
      data-pb-island
      class={["min-h-0 flex-1 overflow-auto", Shell.island()]}
    >
      {Descriptor.render(@view, assigns)}
    </div>
    """
  end

  attr(:flash, :map, required: true)
  attr(:undo, :any, default: nil, doc: "`{kind, message}` of the toast that offers Undo")

  attr(:action, :any,
    default: nil,
    doc: "`{kind, message, label}` of the toast that offers a button of its own"
  )

  attr(:lifted?, :boolean, default: false, doc: "whether a kind's footer is drawn under them")

  @doc """
  The page's notices (`Shell.toasts/1`), at the bottom centre of the canvas column, so they never
  cover the rail's tabs, the toolbar or the top bar's buttons. They keep 176px clear on each side,
  where the canvas keeps its corner controls (the graph's minimap and zoom row); on a canvas
  narrower than 720px, where those shrink to one row, they sit above it instead. Over a kind's
  footer they sit above it (`lifted?`).
  """
  def notices(assigns) do
    ~H"""
    <Shell.toasts
      flash={@flash}
      undo={@undo}
      action={@action}
      class={[
        "absolute inset-x-0 z-[60] px-[176px] @max-[720px]/canvas:px-4",
        (@lifted? && "bottom-[72px] @max-[720px]/canvas:bottom-[116px]") ||
          "bottom-4 @max-[720px]/canvas:bottom-[60px]"
      ]}
    />
    """
  end

  defp toast_action(%{toast: {kind, message}, label: label}), do: {kind, message, label}
  defp toast_action(_none), do: nil

  attr(:rails, :list, required: true, doc: "the left panel's tabs, `KindParts.rails/2`'s `left`")
  attr(:session, :map, required: true)
  attr(:kind, :atom, required: true)
  attr(:title, :string, default: nil, doc: "the document's name, named while nothing is chosen")
  attr(:canvas, :atom, default: nil, doc: "the canvas type, whose `tree/1` names an unnamed edge")
  attr(:scene, :any, default: nil)
  attr(:findings, :list, default: [])
  attr(:current_user, :map, default: nil)
  attr(:overlay, :map, default: %{})
  attr(:editable?, :boolean, default: true, doc: "whether this page may change the document now")
  attr(:locked, :string, default: nil, doc: "why it may not, `KindHost.locked_said/1`")

  @doc """
  The Inspector: the tab that follows what is chosen (`MishkaCmsBuilderWeb.Live.KindParts.follows?/1`),
  the one whose `selection` names the chosen part's type, or, with nothing chosen, the kind's tab
  for that (`config.empty`), else the first of them. While the page may not change the document
  (`editable?` false) its body is pale and `inert`: nothing in it takes a press or the keyboard, it
  still scrolls, and the reason the canvas gives (`locked`) stands over it. A head
  names what it shows: the tab's icon, the part's kind in the tab's words ("Step") and the part's
  name (the document's `label/2`; an edge with no name is named by the parts it joins,
  "Collect → Decide", from the canvas's `tree/1`), or the document's own name while nothing is
  chosen. A tab whose module answers `head/1` (`MishkaCmsBuilderWeb.Live.KindParts.head/2`) draws
  its own icon, in its own colours, with the name over the line it gives.
  """
  def inspector(assigns) do
    tab = chosen_tab(Enum.filter(assigns.rails, &KindParts.follows?/1), assigns.session.selection)

    assigns =
      assign(assigns,
        tab: tab,
        name: part_name(assigns),
        head: KindParts.head(tab, assigns)
      )

    ~H"""
    <div id="pb-kind-inspector" data-tab={@tab.key} class="flex min-h-0 flex-1 flex-col">
      <header
        :if={@head}
        id="pb-kind-inspector-head"
        class="flex flex-none items-center gap-[11px] px-4 pt-3.5"
      >
        <span
          class="grid size-10 flex-none place-items-center rounded-[11px]"
          style={"background:#{@head.tile};color:#{@head.ink}"}
        >
          <svg
            width="19"
            height="19"
            viewBox="0 0 24 24"
            aria-hidden="true"
            fill="none"
            stroke="currentColor"
            stroke-width="1.6"
            stroke-linecap="round"
            stroke-linejoin="round"
          >
            <path d={@head.svg} />
          </svg>
        </span>
        <span class="flex min-w-0 flex-col">
          <.inspector_name
            :if={@name}
            name={@name}
            selection={@session.selection}
            class="font-['Space_Grotesk'] text-[16px] font-semibold tracking-[-0.01em]"
          />
          <span
            id="pb-kind-inspector-line"
            class="truncate text-[12px] font-medium text-(--pb-text-hint)"
          >
            {@head.line}
          </span>
        </span>
      </header>
      <header
        :if={is_nil(@head)}
        id="pb-kind-inspector-head"
        class="mx-3.5 mt-3 flex flex-none items-center gap-2.5 rounded-[11px] border border-(--pb-border) bg-(--pb-subtle) px-2.5 py-2"
      >
        <span class="grid size-[26px] flex-none place-items-center rounded-[8px] bg-(--pb-focus-soft) text-(--pb-focus)">
          <Panels.icon name={Panels.known_icon(@tab.icon) || :sliders} size={14} />
        </span>
        <span class="flex min-w-0 flex-col">
          <span class="text-[10px] font-bold uppercase tracking-[0.06em] text-(--pb-text-muted-2)">
            {translate(@tab.label)}
          </span>
          <.inspector_name
            :if={@name}
            name={@name}
            selection={@session.selection}
            class="text-[13px] font-bold"
          />
        </span>
      </header>
      <p
        :if={@locked}
        id="pb-kind-inspector-locked"
        role="note"
        class="mx-4 mb-0 mt-3 flex-none text-[12px] font-semibold text-(--pb-warning-6)"
      >
        {@locked}
      </p>
      <div
        class={["min-h-0 flex-1 overflow-y-auto", !@editable? && "cursor-not-allowed"]}
        title={@locked}
      >
        <div id="pb-kind-inspector-body" class={!@editable? && "opacity-50"} inert={!@editable?}>
          <.rail_body
            tab={@tab}
            session={@session}
            kind={@kind}
            findings={@findings}
            current_user={@current_user}
            overlay={@overlay}
            editable?={@editable?}
            locked={@locked}
          />
        </div>
      </div>
    </div>
    """
  end

  attr(:name, :string, required: true)
  attr(:selection, :any, required: true)
  attr(:class, :string, required: true)

  defp inspector_name(assigns) do
    ~H"""
    <span
      id="pb-kind-inspector-name"
      data-rename-id={renamed(@selection, :id)}
      data-rename-type={renamed(@selection, :type)}
      data-rename-label={@name}
      class={["truncate text-(--pb-text)", @class]}
      title={@name}
    >
      {@name}
    </span>
    """
  end

  # What the Inspector's name renames (`pb:graph-rename`): a node or a container, never an edge.
  defp renamed({type, id}, :id) when type in [:node, :container], do: id
  defp renamed({type, _id}, :type) when type in [:node, :container], do: type
  defp renamed(_selection, _which), do: nil

  defp part_name(%{session: %{selection: {type, id}} = session} = assigns) do
    case session.document_module.label(session.document, id) do
      label when label in [nil, ""] and type == :edge -> joined(assigns, id)
      label -> label
    end
  end

  defp part_name(assigns), do: assigns.title

  defp joined(assigns, id) do
    assigns.canvas
    |> tree_rows(assigns.scene)
    |> Enum.find_value(fn row ->
      Enum.find_value(row[:targets] || [], fn
        %{edge: ^id, label: to} -> "#{row.label} → #{to}"
        _other -> nil
      end)
    end)
  end

  # The Layers tab's rows and what it needs, worked out only while it is open.
  defp layers(%{right_tab: "layers", kind_host: kind_host, session: session} = assigns) do
    %{
      canvas: kind_host.canvas,
      rows: tree_rows(kind_host.canvas, assigns.scene),
      tree: assigns.tree,
      actions: kind_host.context_actions,
      editable?: assigns.hold.mine? and not assigns.read_only?,
      fixed: fixed_rows(kind_host.canvas, session, assigns.current_user),
      marks: assigns.marks,
      library?: kind_host.palette != []
    }
  end

  defp layers(_assigns), do: nil

  defp fixed_rows(canvas, session, actor) do
    case function_exported?(canvas, :fixed, 2) do
      true ->
        canvas.fixed(session, KindHost.ctx(actor, %{"id" => session.resource_id}, session.token))

      false ->
        []
    end
  end

  defp tree_rows(canvas, scene) do
    case scene != nil and canvas != nil and function_exported?(canvas, :tree, 1) do
      true -> canvas.tree(scene)
      false -> []
    end
  end

  attr(:palette, :list, required: true)

  attr(:tab, :string,
    default: nil,
    doc: "the palette tab the reader chose last, the one it opens on"
  )

  attr(:query, :string, default: "", doc: "the words the reader searched by last")
  attr(:picked, :string, default: nil)
  attr(:class, :any, default: nil)
  attr(:current_user, :map, default: nil)

  # The Library: a MishkaGervaz table over `MishkaCmsBuilder.LibraryEntry`, drawn by
  # `MishkaCmsBuilderWeb.Templates.Library`. It is taken out of the DOM while another left tab is
  # open, so it opens with the tab and the words the reader chose last, which the kind's host keeps
  # from the table's `on_filter` hook.
  defp library(assigns) do
    ~H"""
    <.live_component
      module={MishkaGervaz.Table.Web.Live}
      id="pb-kind-library-body"
      resource={LibraryEntry}
      current_user={@current_user}
      filters={%{tab: @tab, search: @query}}
      url_state={%{path_params: %{palette: @palette, picked: @picked, class: @class}}}
    />
    """
  end

  attr(:tab, :map, required: true)
  attr(:session, :map, required: true)
  attr(:kind, :atom, required: true)
  attr(:findings, :list, default: [])
  attr(:current_user, :map, default: nil)
  attr(:overlay, :map, default: %{})
  attr(:editable?, :boolean, default: true, doc: "whether this page may change the document now")
  attr(:query, :string, default: "", doc: "the words the Library is searched by, for its tab")

  attr(:search_target, :string,
    default: nil,
    doc: "the Library's table, which a tab's own search box sends its `filter` to"
  )

  attr(:locked, :string, default: nil, doc: "why it may not, `KindHost.locked_said/1`")
  attr(:layers, :map, default: nil, doc: "what the Layers tab draws, while it is open")
  attr(:palette, :list, default: [], doc: "the kind's library, whose icons the Audit draws")

  attr(:may_publish?, :boolean,
    default: nil,
    doc: "whether this person may publish, for the Audit"
  )

  attr(:stage, :map,
    default: %{},
    doc: "the stage's words (`KindPublish.stage/2`), for the Audit"
  )

  attr(:refusal, :string,
    default: nil,
    doc: "why this page may not publish now (`refusal/1`), for the Audit"
  )

  defp rail_body(%{tab: %{key: "layers", render: nil}, layers: %{} = layers} = assigns) do
    assigns = assign(assigns, layers)

    ~H"""
    <div id="pb-kind-layers" class="flex h-full min-h-0 flex-col">
      <KindTree.tree
        rows={@rows}
        library?={@library?}
        selection={@session.selection}
        filter={@tree[:filter] || ""}
        collapsed={@tree[:collapsed] || []}
        actions={@actions}
        editable?={@editable?}
        findings={@findings}
        fixed={@fixed}
        kind={@kind}
        overlay={@overlay}
        marks={@marks}
      />
    </div>
    """
  end

  defp rail_body(%{tab: %{key: "assistant", render: nil}} = assigns) do
    ~H"""
    <KindAssistant.empty kind={@kind} current_user={@current_user} pick={@tab.config[:pick]} />
    """
  end

  defp rail_body(%{tab: %{key: "audit", render: nil}} = assigns) do
    ~H"""
    <.island>
      <KindAudit.tab
        session={@session}
        kind={@kind}
        findings={@findings}
        current_user={@current_user}
        overlay={@overlay}
        palette={@palette}
        may_publish?={@may_publish?}
        refusal={@refusal}
        locked={@stage[:locked]}
        stage={@stage}
        asks?={@tab.config[:asks?] == true and @editable?}
      />
    </.island>
    """
  end

  defp rail_body(%{tab: %{render: module}} = assigns)
       when is_atom(module) and not is_nil(module) do
    ~H"""
    <.island kind={@kind} own?={@tab.config[:own] == true}>
      <.live_component
        module={@tab.render}
        id={"pb-kind-rail-#{@tab.key}"}
        session={@session}
        kind={@kind}
        current_user={@current_user}
        overlay={@overlay}
        editable?={@editable?}
        locked={@locked}
        query={@query}
        search_target={@search_target}
      />
    </.island>
    """
  end

  defp rail_body(assigns) do
    ~H"""
    <.island kind={@kind} own?={@tab.config[:own] == true}>
      {Descriptor.render(@tab, assigns)}
    </.island>
    """
  end

  attr(:kind, :atom, default: nil)
  attr(:own?, :boolean, default: false, doc: "whether the kind itself brings the tab")
  slot(:inner_block, required: true)

  # A plugin's or a library's tab body, which draws with colours of its own: `Shell.island/0`.
  # The kind's own tab is one only when its `chrome` keeps the filter (`Shell.island/2`).
  defp island(assigns) do
    assigns =
      assign(assigns, :island?, is_nil(assigns.kind) or Shell.island?(assigns.kind, assigns.own?))

    ~H"""
    <div data-pb-island={@island?} class={["h-full", @island? && Shell.island()]}>
      {render_slot(@inner_block)}
    </div>
    """
  end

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
      class="fixed inset-0 z-[95] hidden flex-col items-stretch justify-center gap-3 bg-(--pb-work) p-6 max-[560px]:flex"
    >
      <h2 class="m-0 text-[17px] font-bold text-(--pb-ink)">{@title}</h2>
      <p class="m-0 rounded-[12px] bg-(--pb-fill) px-3 py-2.5 text-[13px] font-semibold leading-[1.5] text-(--pb-text-3)">
        {@notice}
      </p>
      <a
        href={@back}
        class="inline-flex h-11 items-center justify-center rounded-[12px] border border-(--pb-border) bg-(--pb-float) text-[13.5px] font-bold text-(--pb-text-2)"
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
  attr(:editable?, :boolean, default: true, doc: "whether this page may change the document now")

  # A kind's `{:window, module}` or `{:drawer, module}` button: its LiveComponent, over the page. A
  # window is the kind's `chrome` `window` box (its width and corners), in the middle of the page
  # and never taller than the screen; below 680px it takes the whole screen. Escape closes it, and
  # so does a press outside it unless that would lose what is typed (`outside/1`). Escape is its own
  # (`data-pb-modal`), as the sheet's is: the editor's keys stand back in a field, and a window's
  # form puts the focus in its first one.
  defp window(assigns) do
    assigns =
      assign(assigns,
        box: Info.chrome_window!(assigns.kind),
        outside: outside(assigns.window)
      )

    ~H"""
    <div
      id="pb-kind-window"
      data-pb-modal
      phx-window-keydown={KindHost.leave_window()}
      phx-key="Escape"
      class={[
        "fixed inset-0 z-[90] flex bg-(--pb-scrim)/[.42]",
        (@window.as == :drawer && "justify-end") ||
          ["items-center justify-center px-6 py-8", Shell.full_bleed(:shade)]
      ]}
    >
      <div
        id="pb-kind-window-box"
        data-pb-island={Shell.island?(@kind)}
        phx-click-away={@outside}
        data-close={JS.push("close_window")}
        style={
          @window.as != :drawer && "max-width:#{@box[:width]}px; border-radius:#{@box[:radius]}px"
        }
        class={[
          "overflow-y-auto bg-(--pb-float)",
          Shell.island(@kind),
          (@window.as == :drawer &&
             "h-full w-full max-w-[480px] shadow-[0_30px_80px_rgba(20,18,26,.42)] max-[680px]:max-w-none") ||
            [
              "max-h-[calc(100vh-64px)] w-full shadow-[0_30px_80px_rgba(23,22,26,.32)]",
              Shell.full_bleed(:box)
            ]
        ]}
      >
        <.live_component
          module={@window.module}
          id="pb-kind-window-body"
          session={@session}
          kind={@kind}
          current_user={@current_user}
          overlay={@overlay}
          editable?={@editable?}
          params={@window[:params] || %{}}
        />
      </div>
    </div>
    """
  end

  # A press beside a window or a drawer closes one that only shows something, and otherwise asks the
  # box (`Shell.close_outside/2`), so a kind says nothing about its windows.
  defp outside(%{module: module}) do
    case KindHost.watching?(module) do
      true -> JS.push("close_window")
      false -> Shell.close_outside("#pb-kind-window-box", "close_window")
    end
  end

  defp footer(kind) do
    case Info.chrome_footer(kind) do
      {:ok, {module, function}} -> {module, function}
      :error -> nil
    end
  end

  # The canvas type's component for the view, handed the session, the kind and its scene.
  defp drawn(%{part: {module, function}} = assigns),
    do: apply(module, function, [Map.delete(assigns, :part)])

  defp selection_key({type, id}), do: "#{type}:#{id}"
  defp selection_key(nil), do: nil

  defp strip_tab(tab, findings) do
    %{
      key: tab.key,
      label: translate(tab.label),
      icon: Panels.known_icon(tab.icon),
      count: (tab.key == "audit" && to_fix(findings)) || nil
    }
  end

  # The Audit tab counts what the bar's chip counts: the errors and warnings, never a passed
  # check or a note.
  defp to_fix(findings), do: Enum.count(findings, &(&1[:level] in [:error, :warning]))

  # The left panel's tabs: the Library, the Inspector, then a plugin's own left tabs.
  defp left_tabs(%{palette: palette, rails: %{left: left} = rails}) do
    named = Map.new(left, &{&1.key, &1})

    for key <- KindParts.left_keys(palette, rails) do
      case key do
        "library" -> %{key: key, label: gettext("Library"), icon: :grid}
        "inspector" -> %{key: key, label: gettext("Inspector"), icon: :sliders}
        _plugin -> left_tab_of(named[key])
      end
    end
  end

  defp left_tab_of(tab),
    do: %{key: tab.key, label: translate(tab.label), icon: Panels.known_icon(tab.icon) || :box}

  defp left_tab([], _open), do: nil

  defp left_tab(tabs, open) do
    case Enum.any?(tabs, &(&1.key == open)) do
      true -> open
      false -> hd(tabs).key
    end
  end

  defp left_label([%{label: label} | _rest]), do: label

  defp right_tab([], _open), do: ""

  defp right_tab(tabs, open) do
    case Enum.find(tabs, &(&1.key == open)) do
      nil -> hd(tabs).key
      tab -> tab.key
    end
  end

  defp chosen_tab(tabs, {type, _id}),
    do: Enum.find(tabs, &(&1.config[:selection] == type)) || chosen_tab(tabs, nil)

  defp chosen_tab(tabs, nil),
    do: Enum.find(tabs, &(&1.config[:empty] == true)) || hd(tabs)

  defp undo_line(%{past: [%{label: label} | _rest]}), do: label
  defp undo_line(_session), do: nil

  defp redo_line(%{future: [%{label: label} | _rest]}), do: label
  defp redo_line(_session), do: nil

  defp translate(text) when is_binary(text), do: Gettext.gettext(MishkaCmsCore.Gettext, text)
  defp translate(other), do: other
end
