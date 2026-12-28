# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.OverlayCanvasTest do
  @moduledoc """
  A dialog on the canvas: shut by default and drawn as a chip, opened only when the author asks.

  The chip is a handle: a click selects the overlay and a drag moves it, as in Elementor, Bricks,
  Oxygen and Webflow. "Open on canvas" in the Inspector and the pin on its layers row open it in the
  flow until it is closed again; a node inside it selected from the layers rail opens it for as long
  as that selection lasts. A sidebar that stays on the screen from a breakpoint up is an ordinary
  element at that width and an overlay below it.

  ## What was wrong

  Two things at once, and they masked each other.

  Every component that renders its own content closed was held OPEN for the whole session. A page
  with a dialog, a drawer and a dropdown on it drew all three over the content they belong to,
  permanently, and the author could not see the page they were building.

  And the kit's overlays dismiss themselves on a click outside — `phx-click-away` on
  `chelekom-modal`'s focus wrap, and the same on the drawer and the dropdown. On the canvas EVERY
  click is outside: selecting the heading beside a dialog, a row in the layers rail, the page
  itself. Each one ran the component's own cancel sequence and shut the thing being edited, and the
  only way back was the eye on the layers row, off and then on again. Reported as: put a modal on a
  page, click anywhere, it disappears.

  ## What is pinned here

  That the wrapper carries a label while the overlay is shut (the chip an author clicks), that the
  pin and only the pin writes `data-pb-reveal`, that selecting the chip itself opens nothing, that
  the self-closing bindings are gone from what the editor draws, and that a visitor gets none of it.
  """
  use MishkaCmsCore.ConnCase

  import MishkaCmsBuilder.LiveCase, only: [token: 1, has_text?: 3]

  import Phoenix.LiveViewTest
  import MishkaCmsBuilder.Test.Settled
  import MishkaCmsCore.Test.Factory

  alias MishkaCmsCore.Accounts.{Permission, User, UserPermission}
  alias MishkaCmsBuilder.PaletteEntry
  alias MishkaCmsBuilder.EditorSession
  alias MishkaCmsCore.Runtime.Authoring.Tree
  alias MishkaCmsCore.Runtime.Authoring.Tree.Node
  alias MishkaCmsCore.Runtime.States.SiteState
  alias MishkaCmsBuilderWeb.Live.Panels

  require Ash.Query

  @password "Password123!"

  # The shape of `chelekom-modal`: `hidden` on the root, and a focus wrap that cancels on a click
  # away and on Escape. Both halves matter — the first is what makes the palette call it an overlay,
  # the second is what used to shut it under the author's pointer.
  @stored ~S"""
  <div id={@id} data-pb-open={show_modal(@id)} class="relative z-50 hidden">
    <div class="fixed inset-0" aria-hidden="true"></div>
    <div phx-click-away="cancel" phx-window-keydown="cancel" phx-key="escape" class="hidden">
      {render_slot(@inner_block)}
    </div>
  </div>
  """

  @drawn ~S(<div class="relative z-50 hidden"><div phx-click-away="cancel" phx-window-keydown="cancel" phx-key="escape" class="hidden">Body</div></div>)

  setup %{conn: conn} do
    SiteState.clear()
    site = create_site!(name: "localhost", host: "localhost", active: true, master: true)
    cache_site(site)
    :persistent_term.put(:mishka_installed, true)

    on_exit(fn ->
      :persistent_term.erase(:mishka_installed)
      SiteState.clear()
    end)

    create_component!(site_id: site.id, name: "acme-dialog", template: @stored)
    define_component!("acme-dialog", site, @drawn)

    page =
      create_page!(
        site_id: site.id,
        template:
          ~s(<div id="wrap"><h1>Hello</h1><.component component_name="acme-dialog" site="#{site.name}" id="d1">Body</.component></div>)
      )

    conn =
      conn
      |> Map.put(:host, "localhost")
      |> Map.update!(:req_headers, &[{"host", "localhost"} | List.keydelete(&1, "host", 0)])

    {:ok, conn: log_in(conn, create_admin("boss@example.com")), site: site, page: page}
  end

  defp create_admin(email) do
    {:ok, user} =
      User
      |> Ash.Changeset.for_create(
        :register_with_password,
        %{email: email, password: @password, password_confirmation: @password},
        authorize?: false
      )
      |> Ash.create()

    UserPermission
    |> Ash.Changeset.for_create(:assign, %{}, authorize?: false)
    |> Ash.Changeset.force_change_attribute(:user_id, user.id)
    |> Ash.Changeset.force_change_attribute(:permission_id, permission!("*").id)
    |> Ash.create!(authorize?: false)

    user
  end

  defp permission!(name) do
    case Permission |> Ash.Query.filter(name == ^name) |> Ash.read_one(authorize?: false) do
      {:ok, nil} ->
        Permission
        |> Ash.Changeset.for_create(:create, %{name: name}, authorize?: false)
        |> Ash.create!()

      {:ok, permission} ->
        permission
    end
  end

  defp log_in(conn, user) do
    conn
    |> Plug.Test.init_test_session(%{})
    |> Plug.Conn.put_session(:master_mode, true)
    |> AshAuthentication.Plug.Helpers.store_in_session(user)
  end

  defp cache_site(site) do
    SiteState.save(%{
      id: site.id,
      name: site.name,
      host: site.host,
      priority: site.priority,
      active: site.active,
      master: site.master
    })
  end

  defp open_builder(conn, page) do
    {:ok, view, _html} = live(conn, "/admin/dashboard/runtime/builder/page/#{page.id}")
    settled(view)
    view
  end

  defp canvas(conn, view) do
    {:ok, canvas, html} = live(conn, "/admin/dashboard/runtime/builder-canvas/#{token(view)}")
    {canvas, html}
  end

  defp editor(view), do: elem(EditorSession.fetch(token(view)), 1)

  # THE WRAPPER'S OWN OPENING TAG. Asserting on the whole document cannot tell an attribute apart
  # from the `#pb-canvas-chrome` rule that names it in a selector, and every one of these attributes
  # appears in both places.
  defp wrapper(html, name \\ "acme-dialog") do
    html
    |> String.split("<")
    |> Enum.find("", &String.contains?(&1, ~s(data-component="#{name}")))
  end

  defp dialog_id(view) do
    editor(view).tree
    |> Tree.walk()
    |> Enum.find(&(Node.component_name(&1) == "acme-dialog"))
    |> Map.fetch!(:id)
  end

  describe "an overlay while it is shut" do
    test "says what it is instead of collapsing to nothing", %{conn: conn, page: page} do
      view = open_builder(conn, page)
      {_canvas, html} = canvas(conn, view)

      assert wrapper(html) =~ ~s(data-pb-overlay="dialog"),
             "a shut dialog draws no box of its own, so the wrapper has to carry the label"
    end

    test "is not held open until somebody asks", %{conn: conn, page: page} do
      view = open_builder(conn, page)
      {_canvas, html} = canvas(conn, view)

      refute wrapper(html) =~ "data-pb-reveal",
             "every overlay on the page used to be forced open for the whole session"
    end

    test "and nothing else on the page gets a chip", %{conn: conn, page: page} do
      view = open_builder(conn, page)
      {_canvas, html} = canvas(conn, view)

      chips =
        html
        |> String.split("<")
        |> Enum.count(&String.contains?(&1, "data-pb-overlay="))

      assert chips == 1, "the page holds one overlay and a heading, a wrap and a body beside it"
    end
  end

  # A FLOATING PANEL IS AN OVERLAY TOO, and it hides itself differently from a dialog.
  #
  # `chelekom-tooltip`, `chelekom-popover` and `chelekom-dropdown-content` each put their panel
  # behind the bare `hidden` ATTRIBUTE and nothing else — no hiding class, no dialog role, no
  # click-away, because those live on the parent. So the reveal above never matched them, the scrim
  # rule meant for a modal's backdrop force-closed them on top of that, and an author who selected
  # one saw the trigger and no panel at all.
  describe "a floating panel" do
    setup %{conn: conn, page: page} do
      view = open_builder(conn, page)
      {_canvas, html} = canvas(conn, view)
      {:ok, chrome: html}
    end

    test "is opened by the same reveal a dialog is", %{chrome: chrome} do
      assert chrome =~ "[hidden])",
             "the reveal names hiding CLASSES only, so a panel hidden by the attribute stays shut"
    end

    # NAMING `[hidden]` WAS NOT ENOUGH. Tailwind's preflight keeps the attribute shut with
    # `[hidden] { display: none !important }` inside `@layer base`, and an `!important` in a cascade
    # layer beats every unlayered one, whatever its selector. The reveal was unlayered, so a selected
    # `chelekom-dropdown-content` lost its chip and drew a box 0px high around fifteen children.
    # Inside the same layer the reveal's selector is the more specific one, and it wins.
    test "and the reveal sits in the base layer, where the rule keeping `[hidden]` shut is", %{
      chrome: chrome
    } do
      assert [_before, layered] = String.split(chrome, "@layer base {", parts: 2),
             "the reveal is unlayered, so Tailwind's layered `[hidden]` rule outranks it"

      block = layer_block(layered)

      assert block =~ "[hidden]) {"
      assert block =~ "display: block !important"
      assert block =~ ~S|[aria-hidden="true"]:not([data-floating-content])|
      assert block =~ ".fixed { position: static !important"
    end

    test "and the rule that hides a backdrop leaves the panel alone", %{chrome: chrome} do
      assert chrome =~ ~S|[aria-hidden="true"]:not([data-floating-content])|,
             "the scrim rule was hiding the panel the reveal had just opened"
    end

    # `chelekom-dropdown-content`'s shape, which is the one none of the other signals reach: a bare
    # `hidden`, `role="menu"`, and no dialog role, no click-away, no hiding class — those all live on
    # the parent dropdown. Without a chip there is no wrapper, so no reveal reaches it however the
    # CSS reads.
    test "and the kit's own word for a panel is what makes it an overlay" do
      panel = %{
        "name" => "acme-menu",
        "template" =>
          ~S|<div id={@id} role="menu" data-floating-content="true" aria-hidden="true" hidden class="absolute">{render_slot(@inner_block)}</div>|
      }

      assert PaletteEntry.concealed?(panel)
    end
  end

  # PINNED TO THE VIEWPORT IS THE PROBLEM; POSITIONED IS NOT. The chrome un-pins a dialog while it is
  # being edited, because a dialog fixed to the viewport covers the page it belongs to. `.absolute`
  # was swept into that rule with `.fixed`, and it is ordinary layout inside a component's own box —
  # a carousel was in the concealed set then, so selecting one un-positioned its own prev and next
  # buttons and both fell into a heap in the top-left corner.
  describe "what the chrome un-pins" do
    setup %{conn: conn, page: page} do
      view = open_builder(conn, page)
      {_canvas, html} = canvas(conn, view)
      {:ok, chrome: html}
    end

    test "a dialog fixed to the viewport is put back in the flow", %{chrome: chrome} do
      assert chrome =~ ~r/\)\s*\.fixed \{ position: static/,
             "a selected dialog will pin itself over the page it belongs to"
    end

    test "and an element merely positioned inside the component is left alone", %{chrome: chrome} do
      refute chrome =~ ~r/:is\(\.fixed, \.absolute\)/,
             "a carousel's own controls are absolute, and this drops them in the corner"
    end

    # A DRAWER AND `chelekom-sidebar` ARE `fixed h-screen`, and back in the flow the viewport's
    # height stood a panel of a few links as tall as the screen over the page below it. A drawer is
    # also slid off the screen with Tailwind v4's `translate` property, which `transform` is not.
    test "and an opened panel takes its content's height and stays in view", %{chrome: chrome} do
      assert chrome =~
               ~r/\)\s*\.fixed \{ position: static !important; transform: none !important; translate: none !important; height: auto !important; \}/,
             "an opened drawer keeps `h-screen`, or its `-translate-x-full` keeps it off the canvas"

      refute chrome =~ ~r/\.fixed \{[^}]*min-height/,
             "a panel's own minimum, a modal's `min-h-full` row among them, is left alone"
    end

    # A DOCKED SIDEBAR IS `fixed` AND STAYS SO, and an opened drawer in the flow beside it was drawn
    # under it. The wrapper is `position: relative` already, so a z-index is all it takes.
    test "and an opened overlay is drawn above a docked sidebar", %{chrome: chrome} do
      assert chrome =~
               ~r/\)\s*\{ outline: 2px dotted #8580d8; outline-offset: 3px; min-height: 0; z-index: 50; \}/,
             "an opened drawer is painted under the fixed sidebar docked beside it"

      assert chrome =~ ~r/\[data-pb-overlay\] \{\s*position: relative;/
    end
  end

  # AN OPEN BUTTON THAT DOES NOTHING IS WORSE THAN NO BUTTON. A component may be written as two
  # alternative roots with exactly one of them rendering, and the editor cannot know which. So it
  # may only promise what every root agrees on.
  describe "the commands a component declares" do
    test "are read off every root, not the first one" do
      both = %{
        "name" => "acme-both",
        "template" =>
          ~S|<span :if={@inline} data-pb-open="x"></span><div :if={!@inline} data-pb-open="x"></div>|
      }

      only_first = %{
        "name" => "acme-first",
        "template" => ~S|<span :if={@inline} data-pb-open="x"></span><div :if={!@inline}></div>|
      }

      assert PaletteEntry.opens(both) == %{"show" => "data-pb-open"}

      assert PaletteEntry.opens(only_first) == %{},
             "the tooltip declared its commands on the branch its default does not draw"
    end

    test "and the kit's floating components declare them on both" do
      entries =
        MishkaCmsCore.Runtime.Handlers.UiKitHandler.default_bundle_path()
        |> File.read!()
        |> Jason.decode!()
        |> Map.fetch!("components")
        |> Map.new(&{&1["name"], &1})

      for name <- ~w(chelekom-tooltip chelekom-popover) do
        assert PaletteEntry.opens(entries[name]) != %{},
               "#{name} offers an Open button its rendered root cannot answer"
      end
    end
  end

  describe "the pin" do
    test "holds it open, and letting go shuts it again", %{conn: conn, page: page} do
      view = open_builder(conn, page)
      id = dialog_id(view)

      render_click(view, "toggle_pinned", %{"id" => id})
      assert EditorSession.pinned?(editor(view), id)

      {_canvas, html} = canvas(conn, view)
      assert wrapper(html) =~ ~s(data-pb-reveal="true")

      render_click(view, "toggle_pinned", %{"id" => id})
      refute EditorSession.pinned?(editor(view), id)

      {_canvas, html} = canvas(conn, view)
      refute wrapper(html) =~ "data-pb-reveal"
    end

    test "is offered on an overlay and on nothing else" do
      assert Panels.overlay?(%{name: "acme-dialog", concealed?: true})
      refute Panels.overlay?(%{name: "acme-card", concealed?: false})
      refute Panels.overlay?(%{name: "acme-card"})
      refute Panels.overlay?(nil)
    end

    # A pinned id whose node has gone is an id that would be pinned again by whatever is minted next.
    test "does not outlive the node it points at", %{conn: conn, page: page} do
      view = open_builder(conn, page)
      id = dialog_id(view)

      render_click(view, "toggle_pinned", %{"id" => id})
      render_click(view, "op", %{"kind" => "delete", "node_id" => id})

      refute EditorSession.pinned?(editor(view), id)
    end
  end

  # THE CHIP IS A HANDLE. A click on a shut overlay selects it — the Inspector shows its properties
  # and a drag moves it — and covered the page it was being arranged on when it also opened it.
  # Opening is asked for: the Inspector's button or the pin on its row.
  describe "opening an overlay" do
    setup %{conn: conn, page: page} do
      view = open_builder(conn, page)
      {_canvas, html} = canvas(conn, view)
      {:ok, view: view, chrome: html}
    end

    test "is not what selecting its chip does", %{chrome: chrome} do
      refute chrome =~ ~s|[data-pb-overlay][data-selected="true"]|,
             "a click on the chip opened the overlay over the page"
    end

    test "is what selecting something inside it from the layers does", %{chrome: chrome} do
      assert chrome =~ ~s|[data-pb-overlay]:has([data-selected="true"])|

      assert chrome =~ ~s|[data-pb-overlay][data-pb-anchored="true"]|,
             "a slot has no element, so the hook rings its component and marks the ring"
    end

    test "is a button in the Inspector, and the same button closes it", %{conn: conn, view: view} do
      id = dialog_id(view)
      render_click(view, "inspect", %{"id" => id})

      assert view |> element("#pb-overlay-open") |> render() =~ "Open on canvas"

      view |> element("#pb-overlay-open") |> render_click()

      assert EditorSession.pinned?(editor(view), id)
      assert has_element?(view, ~s(#pb-overlay-open[aria-pressed="true"]), "Close on canvas")
      {_canvas, html} = canvas(conn, view)
      assert wrapper(html) =~ ~s(data-pb-reveal="true")

      view |> element("#pb-overlay-open") |> render_click()

      refute EditorSession.pinned?(editor(view), id)
      assert has_element?(view, ~s(#pb-overlay-open[aria-pressed="false"]), "Open on canvas")
    end

    test "is not offered for anything that does not close", %{view: view} do
      heading = editor(view).tree |> Tree.walk() |> Enum.find(&(&1.tag == "h1"))
      render_click(view, "inspect", %{"id" => heading.id})

      refute has_element?(view, "#pb-overlay-open")
    end

    test "is a pin on its layers row that is there without the pointer", %{view: view} do
      id = dialog_id(view)
      pin = view |> element("#pb-layer-pin-#{id}") |> render()

      assert pin =~ ~s(class="grid ),
             "the pin showed only under the pointer or on the selected row"

      refute pin =~ "group-hover:grid"

      view |> element("#pb-layer-pin-#{id}") |> render_click()
      assert EditorSession.pinned?(editor(view), id)
    end

    # AN OPENED OVERLAY IS DRAWN IN THE FLOW, where its chip stood, and every way of opening it
    # gets the same rules.
    test "draws it in the flow whichever way it was opened", %{chrome: chrome} do
      opened =
        ~s|:is([data-pb-reveal="true"], [data-pb-overlay]:has([data-selected="true"]), | <>
          ~s|[data-pb-overlay][data-pb-anchored="true"]):not([data-pb-persistent]) .fixed { position: static|

      assert chrome =~ opened
    end
  end

  # `chelekom-sidebar` IS A DRAWER ON A PHONE AND A COLUMN FROM `md` UP. Drawn as a chip at every
  # width, the always-visible column of a desktop page had to be opened before it could be edited,
  # and then it was drawn in the flow, not where it sits.
  describe "a sidebar that stays on the screen from md up" do
    @sidebar ~S"""
    <aside id={@id} phx-click-away="hide" class="fixed h-screen -translate-x-full md:translate-x-0">
      {render_slot(@inner_block)}
    </aside>
    """

    setup %{conn: conn, site: site} do
      create_component!(site_id: site.id, name: "acme-sidebar", template: @sidebar)

      define_component!(
        "acme-sidebar",
        site,
        ~S(<aside class="fixed h-screen -translate-x-full md:translate-x-0">Links</aside>)
      )

      page =
        create_page!(
          site_id: site.id,
          template:
            ~s(<div id="wrap"><.component component_name="acme-sidebar" site="#{site.name}" id="s1">Links</.component></div>)
        )

      view = open_builder(conn, page)

      sidebar =
        editor(view).tree
        |> Tree.walk()
        |> Enum.find(&(Node.component_name(&1) == "acme-sidebar"))

      {:ok, view: view, sidebar: sidebar}
    end

    test "is read off the class list that slides it away and brings it back" do
      assert PaletteEntry.persistent_at(%{"name" => "acme-sidebar", "template" => @sidebar}) ==
               "md"

      helper = %{
        "name" => "acme-side",
        "template" => ~S|<aside class={["fixed", hide(@at)]}></aside>|,
        "helpers" => [%{"name" => "hide", "code" => ~S|"translate-x-full lg:translate-x-0"|}]
      }

      assert PaletteEntry.persistent_at(helper) == "lg"
    end

    test "and a transition that moves a panel a few pixels is not that" do
      modal = %{
        "name" => "acme-modal",
        "template" => ~S|<div class="hidden opacity-0 translate-y-4 sm:translate-y-0">x</div>|
      }

      assert PaletteEntry.persistent_at(modal) == nil
    end

    test "and the kit's own sidebar says md, while its modal and drawer say nothing" do
      entries =
        MishkaCmsCore.Runtime.Handlers.UiKitHandler.default_bundle_path()
        |> File.read!()
        |> Jason.decode!()
        |> Map.fetch!("components")
        |> Map.new(&{&1["name"], &1})

      assert PaletteEntry.persistent_at(entries["chelekom-sidebar"]) == "md"
      assert PaletteEntry.persistent_at(entries["chelekom-modal"]) == nil
      assert PaletteEntry.persistent_at(entries["chelekom-drawer"]) == nil
    end

    test "says so on its wrapper", %{conn: conn, view: view} do
      {_canvas, html} = canvas(conn, view)

      assert wrapper(html, "acme-sidebar") =~ ~s(data-pb-persistent="md")
      assert wrapper(html, "acme-sidebar") =~ ~s(data-pb-overlay="sidebar")
      refute wrapper(html) =~ "data-pb-persistent", "a dialog is an overlay at every width"
    end

    test "has no chip and nothing reopened from that width up, and is a drawer below it", %{
      conn: conn,
      view: view
    } do
      {_canvas, chrome} = canvas(conn, view)

      assert [_before, wide] = String.split(chrome, "@media (width >= 48rem) {", parts: 2)
      assert wide =~ ~r/\[data-pb-persistent="md"\]::before[^{]*\{ display: none; \}/

      assert [_before, narrow] = String.split(chrome, "@media (width < 48rem) {", parts: 2)
      [narrow | _rest] = String.split(narrow, "@media (width >= 48rem)", parts: 2)

      assert narrow =~ ~s|[data-pb-persistent="md"] .fixed { position: static|,
             "below md the sidebar is a drawer, opened in the flow like any other"
    end

    test "the Inspector says it is edited where it sits on Desktop, and opens it on Mobile", %{
      view: view,
      sidebar: sidebar
    } do
      render_click(view, "inspect", %{"id" => sidebar.id})

      assert has_text?(
               view,
               "#pb-overlay-docked",
               "Always visible at this width — edit it on the page"
             )

      refute has_element?(view, "#pb-overlay-open")

      render_click(view, "set_device", %{"device" => "mobile"})

      assert has_text?(view, "#pb-overlay-open", "Open on canvas")
      refute has_element?(view, "#pb-overlay-docked")

      render_click(view, "set_device", %{"device" => "frames"})

      assert has_text?(view, "#pb-overlay-open", "Open on canvas")
      assert has_text?(view, "#pb-overlay-docked", "From md up it is always visible")
    end
  end

  describe "a component's own dismissal" do
    test "does not run on the canvas", %{conn: conn, page: page} do
      view = open_builder(conn, page)
      {_canvas, html} = canvas(conn, view)

      refute html =~ "phx-click-away",
             "a click anywhere on the canvas is a click away from the dialog being edited"

      refute html =~ "phx-window-keydown"
    end

    test "still runs for a visitor", %{conn: conn, page: page} do
      view = open_builder(conn, page)
      render_click(view, "toggle_preview", %{})

      {_canvas, html} = canvas(conn, view)

      assert html =~ "phx-click-away", "preview is what a visitor gets, whole"
      refute html =~ "data-pb-overlay=", "and none of the editor's chrome"
    end

    test "and nothing else the component wrote is touched", %{conn: conn, page: page} do
      view = open_builder(conn, page)
      {_canvas, html} = canvas(conn, view)

      assert html =~ ~s(phx-key="escape"),
             "only the two bindings that dismiss are dropped, not the attributes around them"
    end
  end

  # The body of the block a split at `@layer base {` starts, up to its own closing brace.
  defp layer_block(rest) do
    rest
    |> String.graphemes()
    |> Enum.reduce_while({1, []}, fn
      "}", {1, acc} -> {:halt, {0, acc}}
      "}", {depth, acc} -> {:cont, {depth - 1, ["}" | acc]}}
      "{", {depth, acc} -> {:cont, {depth + 1, ["{" | acc]}}
      char, {depth, acc} -> {:cont, {depth, [char | acc]}}
    end)
    |> elem(1)
    |> Enum.reverse()
    |> Enum.join()
  end
end
