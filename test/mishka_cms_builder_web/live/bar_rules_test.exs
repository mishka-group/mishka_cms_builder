# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BarRulesTest do
  @moduledoc """
  Every bar of every editor keeps the rules of `MishkaCmsBuilderWeb.Live.Shell.overflow_bar/1`:
  at most one primary (filled) action, no more than 14 controls in the row (a segmented control
  or a split button is one), and an entry in its
  ••• menu for each button that may leave a narrow bar, with the same words.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Dev.GraphDemo
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Test.ChromeKind
  alias MishkaCmsBuilder.Test.StageKind
  alias MishkaCmsBuilder.Test.TopbarKind

  @kinds [
    "/admin/dashboard/runtime/builder/test.topbar/demo",
    "/admin/dashboard/runtime/builder/test.chrome/demo",
    "/admin/dashboard/runtime/builder/test.stage/demo",
    "/admin/dashboard/runtime/builder/builder.graph_demo/demo"
  ]

  defp register!(plugin, event) do
    {:ok, _} =
      Event.write(%{name: plugin, event: event, extension: :mishka_installer, status: :started})

    :ok = EventHandler.do_compile(event, :start, false)
    on_exit(fn -> Event.unregister(:name, plugin, false) end)
  end

  setup do
    register!(TopbarKind.Plugin, "builder:kinds")
    register!(ChromeKind.Plugin, "builder:kinds")
    register!(StageKind.Plugin, "builder:kinds")
    register!(StageKind.Drafts, "builder:sheet:tabs")
    register!(GraphDemo.Kinds, "builder:kinds")

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    :ok
  end

  # What the row shows to press: its buttons and links, less the title block's, the ••• menu's and
  # a closed popover's. A group (a segmented control, a split button) is one control.
  defp controls(bar) do
    inside =
      for scope <- ~w([role=menu] [data-role=pb-identity] .hidden [role=group]),
          tag <- ~w(button a),
          node <- LazyHTML.query(bar, "#{scope} #{tag}"),
          do: LazyHTML.to_html(node)

    loose = bar |> LazyHTML.query("button, a") |> Enum.reject(&(LazyHTML.to_html(&1) in inside))

    groups =
      bar
      |> LazyHTML.query("[role=group]")
      |> Enum.filter(&(&1 |> LazyHTML.query("button, a") |> Enum.any?()))

    Enum.count(loose) + Enum.count(groups)
  end

  defp assert_rules(html, selector) do
    bar = html |> LazyHTML.from_document() |> LazyHTML.query(selector)
    assert Enum.count(bar) == 1, "#{selector} is drawn"

    primaries = bar |> LazyHTML.query("[data-primary]") |> Enum.count()
    assert primaries <= 1, "#{selector} has #{primaries} primary actions"

    count = controls(bar)
    assert count <= 14, "#{selector} has #{count} controls"

    for item <- bar |> LazyHTML.query("[data-priority]") |> Enum.to_list(),
        [id] = LazyHTML.attribute(item, "id") do
      entry = LazyHTML.query(bar, ~s([data-overflow-for="#{id}"]))
      assert Enum.count(entry) == 1, "#{selector} has a ••• entry for ##{id}"
      assert LazyHTML.attribute(entry, "hidden") == [""]

      assert LazyHTML.text(entry) =~ item |> LazyHTML.attribute("aria-label") |> hd(),
             "the entry for ##{id} has the button's words"
    end
  end

  test "each editor kind's top bar and toolbar", %{conn: conn} do
    for path <- @kinds do
      {:ok, view, _html} = live(conn, path)
      html = render(view)

      assert_rules(html, "#pb-topbar")
      if html =~ ~s(id="pb-kind-toolbar"), do: assert_rules(html, "#pb-kind-toolbar")
    end
  end

  test "the page editor's top bar", %{conn: conn, page: page} do
    {:ok, view, _html} = open_builder(conn, page)

    assert_rules(render(view), "#pb-topbar")
  end
end
