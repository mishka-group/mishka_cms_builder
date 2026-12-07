# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindDrawer do
  @moduledoc """
  The dark drawer an editor kind opens at the foot of its canvas (its `chrome` `footer`), drawn as
  the page editor's Code Editor drawer is: a grip to drag its height, the `#17161a` panel, a head
  row and a body, arriving from below (`MishkaCmsBuilderWeb.Live.Panels`'s `drawer_in/0`) and
  leaving the same way, in the same time.

  The kind's own component draws what goes in it and opens and closes it: `drawer/1` is drawn only
  while it is open, and its close button sends `close` (a `Phoenix.LiveView.JS` or an event name,
  to `target` when the kind's component should hear it).

  ## Closing

  The close button runs `close/3`: the drawer and its grip leave first, in the browser, and only
  then is `close` sent. LiveView holds the server's answer until the leaving ends, so the page the
  kind draws closed (its line, its own background) arrives after the drawer is gone, never beside
  it: the foot does not grow by the line's height or show the line's light ground while the drawer
  leaves. The drawer fades while its height closes from the height it has to its `rest_height`,
  the height of what the kind draws closed in its place (nothing by default), so the canvas
  above grows with it and the closed page arrives at the same height; the dragged height is kept
  for the next opening. Under `prefers-reduced-motion: reduce` the editor's box ends the leaving at once
  (`MishkaCmsBuilderWeb.Live.Shell`).

  ## Its height

  The grip is the page editor's `PbGrip`. A drag paints `--pb-kind-drawer-h` on the page's root
  while the pointer is down, between `Panels.resize_bounds(:drawer)`, and tells the page `resize`
  `{panel: "kind-drawer", value}` once when it ends; `MishkaCmsBuilderWeb.Live.KindHost` takes it
  and keeps nothing, since the size lives in the browser's custom property for the life of the
  page. The drawer reads `height:var(--pb-kind-drawer-h, <height>px)`, so it opens at `height`
  until it is dragged.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsBuilderWeb.Live.Shell
  alias Phoenix.LiveView.JS

  @var "--pb-kind-drawer-h"

  # The drawer fades while its height closes to its rest (`--pb-kind-drawer-rest`, set on the
  # drawer only, so the grip closes to nothing), so the canvas above grows with it instead of
  # jumping by the drawer's height when the leaving ends.
  @rest "--pb-kind-drawer-rest"
  @leave {"transition-[height,opacity] ease-in duration-200", "opacity-100",
          "opacity-0 !h-[var(--pb-kind-drawer-rest,0px)] !border-t-0"}
  @leave_ms 200

  @doc "The custom property the drawer's height is dragged on."
  @spec height_var() :: String.t()
  def height_var, do: @var

  @doc "The drawer `id` and its grip leaving: they fade while their height closes to the drawer's rest."
  @spec leave(String.t()) :: JS.t()
  def leave(id), do: JS.hide(to: "##{id}-grip, ##{id}", transition: @leave, time: @leave_ms)

  # The same leaving, for the element it is on: a drawer the page takes away without its close
  # button. One the close button already hid is not shown, so this does nothing to it.
  defp leave, do: JS.hide(transition: @leave, time: @leave_ms)

  @doc """
  What the close button runs: the drawer `id` leaves (`leave/1`), then `close` is sent, an event
  name pushed to `target`, or a `JS` run after the leaving.
  """
  @spec close(String.t(), JS.t() | String.t(), any()) :: JS.t()
  def close(id, %JS{} = close, _target), do: JS.concat(leave(id), close)
  def close(id, event, nil) when is_binary(event), do: JS.push(leave(id), event)

  def close(id, event, target) when is_binary(event),
    do: JS.push(leave(id), event, target: target)

  attr(:id, :string, required: true, doc: "the drawer's id; its grip is `<id>-grip`")
  attr(:height, :integer, default: 320, doc: "the height it opens at, in pixels")

  attr(:rest_height, :integer,
    default: 0,
    doc:
      "the height it folds to when it leaves, in pixels: what the kind draws closed in its place"
  )

  attr(:close, :any, required: true, doc: "what the close button sends: a `JS` or an event name")
  attr(:target, :any, default: nil, doc: "the component `close` is sent to")
  attr(:close_label, :string, default: nil, doc: "the close button's words; \"Close\" by default")
  attr(:label, :string, default: nil, doc: "the drawer's name for a screen reader")
  attr(:rest, :global)

  slot(:head, required: true, doc: "the head row, left of the close button")
  slot(:inner_block, required: true, doc: "the body, under the head")

  @doc "The open drawer: its grip, its head with the close button, and its body."
  def drawer(assigns) do
    {min, max} = Panels.resize_bounds(:drawer)
    assigns = assign(assigns, min: min, max: max, var: @var, rest_var: @rest)

    ~H"""
    <div
      id={"#{@id}-grip"}
      data-role="pb-grip"
      phx-hook="PbGrip"
      data-panel="kind-drawer"
      data-target={@id}
      data-min={@min}
      data-max={@max}
      data-var={@var}
      role="separator"
      aria-orientation="horizontal"
      aria-valuemin={@min}
      aria-valuemax={@max}
      aria-valuenow={@height}
      tabindex="0"
      title={gettext("Drag to resize")}
      phx-mounted={Panels.drawer_in()}
      phx-remove={leave()}
      class={[
        "flex h-2 flex-none cursor-row-resize items-center justify-center bg-(--pb-code-grip) hover:bg-(--pb-code-line) focus-visible:outline-2 focus-visible:outline-(--pb-code-focus)",
        Shell.grip_reach()
      ]}
    >
      <span class="h-[3px] w-[34px] rounded-[2px] bg-(--pb-code-handle)"></span>
    </div>
    <section
      id={@id}
      data-role="pb-kind-drawer"
      data-accent-panel
      aria-label={@label}
      phx-mounted={Panels.drawer_in()}
      phx-remove={leave()}
      style={"height:var(#{@var}, #{@height}px);#{@rest_var}:#{@rest_height}px"}
      class={[
        "flex flex-none flex-col overflow-hidden border-t border-(--pb-code-line) bg-(--pb-code) text-(--pb-code-text) [[data-theme=dark]_[data-pb-island]_&]:[filter:invert(1)_hue-rotate(180deg)] [[data-theme=dark]_[data-pb-island]_&]:!bg-(--pb-code-deep) [[data-theme=dark]_[data-pb-island]_&]:!border-(--pb-code-line-2)",
        Shell.code_scroll()
      ]}
      {@rest}
    >
      <header class="flex min-w-0 flex-none items-center gap-3 border-b border-(--pb-code-line) px-4 py-[9px]">
        <div class="flex min-w-0 flex-1 flex-wrap items-center gap-x-3 gap-y-1">
          {render_slot(@head)}
        </div>
        <button
          type="button"
          id={"#{@id}-close"}
          phx-click={close(@id, @close, @target)}
          phx-target={@target}
          title={@close_label || gettext("Close")}
          aria-label={@close_label || gettext("Close")}
          aria-expanded="true"
          aria-controls={@id}
          class="grid size-7 flex-none place-items-center rounded-[8px] text-(--pb-code-text-faint) hover:bg-(--pb-code-hover) hover:text-white focus-visible:outline-2 focus-visible:outline-(--pb-code-focus)"
        >
          <Panels.icon name={:chevron_down} size={16} />
        </button>
      </header>
      <div class="flex min-h-0 flex-1">
        {render_slot(@inner_block)}
      </div>
    </section>
    """
  end
end
