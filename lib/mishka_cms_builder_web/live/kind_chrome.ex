# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindChrome do
  @moduledoc """
  What the builder page draws for an editor kind (`MishkaCmsBuilderWeb.Live.KindHost`), built from
  the same `MishkaCmsBuilderWeb.Live.Shell` parts as the page editor: the top bar with the back
  link, crumbs, title, saved state, views, the kind's top bar buttons and everyone with the record
  open; the toolbar over the canvas; the canvas type's drawing of the document; the right rail;
  the ⌘K palette; and a kind's window or drawer.

  The rail draws a tab by its descriptor's `render`: a LiveComponent module, handed `session`,
  `kind` and `id`, or a `{module, function}` component handed the same assigns
  (`MishkaCmsCore.Builder.Descriptor.render/2`). `checks` is the builder's own: the document's
  problems and what `builder:audit:checks` adds for the kind.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsBuilderWeb.Live.Shell
  alias MishkaCmsCore.Builder.Descriptor
  alias MishkaCmsCore.Builder.Kind.Info
  alias MishkaCmsCore.Layouts

  @doc "The whole page."
  def page(assigns) do
    ~H"""
    <Layouts.flash_group flash={@flash} />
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
              dirty?={@session.dirty?}
              title={(@session.dirty? && gettext("Unsaved changes")) || gettext("Saved")}
            />
          </div>
        </div>
        <.views kind={@kind_host.kind} view={@session.view} />
        <.action
          :for={action <- @kind_host.topbar}
          action={action}
          session={@session}
          id={"pb-kind-top-#{action.key}"}
        />
        <Shell.avatars current_user={@current_user} editors={@editors} />
      </Shell.top_bar>

      <div data-role="pb-body" class="flex min-h-0 flex-1">
        <main id="pb-kind-center" class="flex min-w-0 flex-1 flex-col">
          <div
            :if={@kind_host.toolbar != [] and @session.view == :canvas}
            id="pb-kind-toolbar"
            class="flex flex-none flex-wrap items-center gap-2 border-b border-[#e6e4de] bg-white px-3.5 py-[9px]"
          >
            <.action
              :for={action <- @kind_host.toolbar}
              action={action}
              session={@session}
              id={"pb-kind-tool-#{action.key}"}
            />
          </div>
          <.drawn
            :if={@session.view in [:canvas, :outline]}
            part={{@kind_host.canvas, @session.view}}
            session={@session}
            kind={@kind_host.kind}
          />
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
          toggle_event="toggle_rail"
          rail_label={gettext("Panel")}
          rail_title={gettext("Show the panel")}
        >
          <div class="min-h-0 flex-1 overflow-y-auto">
            <.rail_body
              :for={tab <- @kind_host.rails}
              :if={tab.key == @rail.tab}
              tab={tab}
              session={@session}
              kind={@kind_host.kind}
              findings={@findings}
            />
          </div>
        </Shell.rail>
      </div>

      <Shell.command_palette
        :if={@command_open}
        commands={@kind_host.commands}
        goto={@kind_host.goto}
        command_query={@command_query}
      />
      <.window :if={@window} window={@window} session={@session} kind={@kind_host.kind} />
    </div>
    """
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
      {action_label(@action, @session)}
    </button>
    """
  end

  attr(:tab, :map, required: true)
  attr(:session, :map, required: true)
  attr(:kind, :atom, required: true)
  attr(:findings, :list, default: [])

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
    />
    """
  end

  defp rail_body(%{tab: tab} = assigns), do: Descriptor.render(tab, assigns)

  attr(:window, :map, required: true)
  attr(:session, :map, required: true)
  attr(:kind, :atom, required: true)

  # A kind's `{:window, module}` or `{:drawer, module}` button: its LiveComponent, over the page.
  defp window(assigns) do
    ~H"""
    <div
      id="pb-kind-window"
      class={[
        "fixed inset-0 z-[90] flex bg-[#17161a]/[.44]",
        (@window.as == :drawer && "justify-end") || "items-start justify-center px-5 pt-[9vh]"
      ]}
    >
      <div
        phx-click-away="close_window"
        class={[
          "overflow-y-auto bg-white shadow-[0_30px_80px_rgba(20,18,26,.42)]",
          (@window.as == :drawer && "h-full w-full max-w-[480px]") ||
            "max-h-[80vh] w-full max-w-[640px] rounded-[16px]"
        ]}
      >
        <.live_component
          module={@window.module}
          id="pb-kind-window-body"
          session={@session}
          kind={@kind}
        />
      </div>
    </div>
    """
  end

  # The canvas type's component for the view, handed the session and the kind.
  defp drawn(%{part: {module, function}} = assigns),
    do: apply(module, function, [Map.delete(assigns, :part)])

  defp finding_target(%{node: id}) when is_binary(id), do: {"node", id}
  defp finding_target(%{edge: id}) when is_binary(id), do: {"edge", id}
  defp finding_target(_finding), do: nil

  defp selection_key({type, id}), do: "#{type}:#{id}"
  defp selection_key(nil), do: nil

  defp action_label(%{config: %{label: {module, function}}}, session),
    do: apply(module, function, [session])

  defp action_label(%{label: label}, _session) when is_binary(label), do: translate(label)

  defp action_label(%{key: key}, _session),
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
