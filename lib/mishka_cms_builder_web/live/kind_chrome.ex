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
  toolbar never cuts a label.

  The panels are laid out as the page editor's. The left panel (`Shell.side_panel/1`, the kind's
  `chrome left_width` wide, 260 to 560 pixels by its grip) holds the Library and the Inspector:
  the kind's tabs that follow the selection, shown as one tab for what is chosen
  (`inspector/1`), and a plugin's tab that asks for the left. The right rail (`Shell.rail/1`)
  holds Layers, Assistant and Audit, then the kind's other tabs and a plugin's
  (`MishkaCmsBuilderWeb.Live.KindParts.rails/2`).

  A panel draws a tab by its descriptor's `render`: a LiveComponent module, handed `session`,
  `kind`, `id`, `current_user` (who acts, for the tab's own reads and writes), `overlay` (the
  live state the kind draws over its document, `MishkaCmsBuilderWeb.Live.KindHost`) and
  `editable?` (`false` while this page only watches, looks at a version or runs a preview: a form
  then shows its fields read-only; the session's funnel refuses its changes either way), or a
  `{module, function}` component handed the same assigns
  (`MishkaCmsCore.Builder.Descriptor.render/2`). A kind's window or drawer is handed the same, and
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

  alias MishkaCmsBuilderWeb.Live.KindAssistant
  alias MishkaCmsBuilderWeb.Live.KindAudit
  alias MishkaCmsBuilderWeb.Live.KindCode
  alias MishkaCmsBuilderWeb.Live.KindHost
  alias MishkaCmsBuilderWeb.Live.KindParts
  alias MishkaCmsBuilderWeb.Live.KindPreview
  alias MishkaCmsBuilderWeb.Live.KindTopbar
  alias MishkaCmsBuilderWeb.Live.KindTree
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsBuilderWeb.Live.Shell
  alias Phoenix.LiveView.JS
  alias MishkaCmsCore.Builder.Descriptor
  alias MishkaCmsCore.Builder.Kind.Info
  alias MishkaCmsCore.CoreComponents

  @narrow_only "hidden max-[900px]:flex"

  @library_drawer "max-[900px]:absolute max-[900px]:inset-y-0 max-[900px]:left-[34px] max-[900px]:z-30 max-[900px]:hidden max-[900px]:shadow-[0_16px_44px_rgba(20,18,26,.2)] max-[900px]:[[data-open-library]_&]:flex"

  @rail_drawer "max-[900px]:absolute max-[900px]:inset-y-0 max-[900px]:right-[34px] max-[900px]:z-30 max-[900px]:hidden max-[900px]:shadow-[0_16px_44px_rgba(20,18,26,.2)] max-[900px]:[[data-open-rail]_&]:flex"

  @doc """
  The whole page.

  Below 560px, a phone's width, the editor is not offered: a notice in the kind's words
  (`chrome` `narrow_notice`) covers it, with the way back. Below 900px, a tablet's width, the
  canvas keeps the screen: the two panels leave the row and become drawers over it, each opened
  and closed by pressing its 34px strip on the screen's edge (`Phoenix.LiveView.JS` sets
  `data-open-library` or `data-open-rail` on the body, and the press opens the panel if it was
  folded), and the toolbar stays one row that scrolls sideways. One drawer is open at a time:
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
        library_drawer: @library_drawer,
        rail_drawer: @rail_drawer,
        read_only?: read_only?(assigns),
        left_hidden?: Map.get(assigns, :left_hidden?, false),
        may_publish?: Map.get(assigns, :may_publish?, true),
        marks: Map.get(assigns, :marks, %{}),
        hold_editable?: Map.get(assigns, :holds?, assigns.hold.mine?),
        editable?: assigns.hold.mine? and not read_only?(assigns),
        refusal: refusal(assigns),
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
      class="flex h-screen flex-col overflow-hidden bg-[#f6f5f2] font-[Manrope,ui-sans-serif,system-ui,sans-serif] text-[#1b1a18] antialiased [&_button]:cursor-pointer [&_button:disabled]:cursor-not-allowed [[data-theme=dark]_&]:[filter:invert(0.92)_hue-rotate(180deg)]"
    >
      <span id="pb-kind-clip" phx-hook="PbClip" data-kind={@session.section} hidden></span>
      <KindTopbar.bar
        kind_host={@kind_host}
        session={@session}
        hold={@hold}
        editors={@editors}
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
            tab={@palette_tab || elem(hd(@kind_host.palette), 0)}
            query={@palette_query}
            picked={@picked}
            class={@read_only? && "pointer-events-none opacity-50"}
          />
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
            />
          </div>
        </Shell.side_panel>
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
            marks={@marks}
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
            editable?={@editable?}
          />
          <.notices flash={@flash} lifted?={@footer != nil and @session.view in [:canvas, :outline]} />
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
      <.window
        :if={@window}
        window={@window}
        session={@session}
        kind={@kind_host.kind}
        current_user={@current_user}
        overlay={@overlay}
        editable?={@editable?}
      />
    </div>
    """
  end

  defp read_only?(assigns), do: assigns[:preview] != nil or assigns[:looking] != nil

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
    <div id={"pb-kind-view-body-#{@view.key}"} class="min-h-0 flex-1 overflow-auto">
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

  @doc """
  The Inspector: the tab that follows what is chosen (`MishkaCmsBuilderWeb.Live.KindParts.follows?/1`),
  the one whose `selection` names the chosen part's type, or, with nothing chosen, the kind's tab
  for that (`config.empty`), else the first of them. While the page may not change the document
  (`editable?` false) its body is `inert`: nothing in it takes a press or the keyboard. A head
  names what it shows: the tab's icon, the part's kind in the tab's words ("Step") and the part's
  name (the document's `label/2`; an edge with no name is named by the parts it joins,
  "Collect → Decide", from the canvas's `tree/1`), or the document's own name while nothing is
  chosen.
  """
  def inspector(assigns) do
    tab = chosen_tab(Enum.filter(assigns.rails, &KindParts.follows?/1), assigns.session.selection)

    assigns =
      assign(assigns,
        tab: tab,
        name: part_name(assigns)
      )

    ~H"""
    <div id="pb-kind-inspector" data-tab={@tab.key} class="flex min-h-0 flex-1 flex-col">
      <header
        id="pb-kind-inspector-head"
        class="mx-3.5 mt-3 flex flex-none items-center gap-2.5 rounded-[11px] border border-[#ecebe6] bg-[#faf9f6] px-2.5 py-2"
      >
        <span class="grid size-[26px] flex-none place-items-center rounded-[8px] bg-[#f2f1fc] text-[#4f4bcc]">
          <Panels.icon name={Panels.known_icon(@tab.icon) || :sliders} size={14} />
        </span>
        <span class="flex min-w-0 flex-col">
          <span class="text-[10px] font-bold uppercase tracking-[0.06em] text-[#7a776f]">
            {translate(@tab.label)}
          </span>
          <span
            :if={@name}
            id="pb-kind-inspector-name"
            data-rename-id={renamed(@session.selection, :id)}
            data-rename-type={renamed(@session.selection, :type)}
            data-rename-label={@name}
            class="truncate text-[13px] font-bold text-[#1b1a18]"
            title={@name}
          >
            {@name}
          </span>
        </span>
      </header>
      <div id="pb-kind-inspector-body" class="min-h-0 flex-1 overflow-y-auto" inert={!@editable?}>
        <.rail_body
          tab={@tab}
          session={@session}
          kind={@kind}
          findings={@findings}
          current_user={@current_user}
          overlay={@overlay}
          editable?={@editable?}
        />
      </div>
    </div>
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
      marks: assigns.marks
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
  attr(:tab, :string, required: true)
  attr(:query, :string, default: "")
  attr(:picked, :string, default: nil)
  attr(:class, :any, default: nil)

  # THE LIBRARY: the kind's palette tabs, a search, and the entries in their groups. Pressing an
  # entry picks it (a press on a container then puts it there, a second press on it puts it back);
  # dragging it onto a container puts it there at once, through `PbGraph`'s drop. The note that
  # says an entry is picked floats over the panel's foot, so no entry moves under the pointer.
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
    <div id="pb-kind-library-body" class={["relative flex min-h-0 flex-1 flex-col", @class]}>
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
      <div class={["min-h-0 flex-1 space-y-1 overflow-y-auto px-3.5 py-3", @picked && "pb-14"]}>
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
              data-drag-tip={entry.config[:drag_tip]}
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
      <p
        :if={@picked}
        id="pb-kind-library-picked"
        phx-window-keydown="unpick_entry"
        phx-key="Escape"
        class="absolute inset-x-3.5 bottom-3 z-10 rounded-[9px] bg-[#f2f1fc] px-2.5 py-1.5 text-[11px] font-semibold text-[#4f4bcc] shadow-[0_4px_14px_rgba(30,28,24,.12)]"
      >
        {gettext("Press a group to put it there, or Escape to put it back.")}
      </p>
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

  attr(:tab, :map, required: true)
  attr(:session, :map, required: true)
  attr(:kind, :atom, required: true)
  attr(:findings, :list, default: [])
  attr(:current_user, :map, default: nil)
  attr(:overlay, :map, default: %{})
  attr(:editable?, :boolean, default: true, doc: "whether this page may change the document now")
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
    <KindAssistant.empty kind={@kind} current_user={@current_user} />
    """
  end

  defp rail_body(%{tab: %{key: "audit", render: nil}} = assigns) do
    ~H"""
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
    />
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
      editable?={@editable?}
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
  attr(:editable?, :boolean, default: true, doc: "whether this page may change the document now")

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
          editable?={@editable?}
          params={@window[:params] || %{}}
        />
      </div>
    </div>
    """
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
