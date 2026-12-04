# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.ShellPartsTest do
  @moduledoc """
  The top bar parts both editors share (`MishkaCmsBuilderWeb.Live.Shell`): one button recipe, the
  divider between groups, the status chip and the title block, each drawn from its attributes
  alone.
  """
  use ExUnit.Case, async: true

  import Phoenix.Component, only: [sigil_H: 2]
  import Phoenix.LiveViewTest

  alias MishkaCmsBuilderWeb.Live.Shell

  @moduletag :unit

  defp doc(html), do: LazyHTML.from_fragment(html)

  defp attribute(html, selector, name),
    do: html |> doc() |> LazyHTML.query(selector) |> LazyHTML.attribute(name) |> List.first()

  describe "bar_button/1" do
    test "is 32px high, pushes its event with its value and names itself on hover" do
      html =
        render_component(&Shell.bar_button/1,
          id: "pb-x-history",
          label: "History",
          icon: :history,
          event: "open_sheet",
          value: %{tab: "history"}
        )

      assert attribute(html, "#pb-x-history", "class") =~ "h-8"
      assert attribute(html, "#pb-x-history", "title") == "History"
      assert attribute(html, "#pb-x-history", "phx-click") =~ "open_sheet"
      assert attribute(html, "#pb-x-history", "phx-click") =~ "history"
      refute html =~ "pb-x-history-count"
    end

    test "pressed takes its tone, and a count shows after the label" do
      html =
        render_component(&Shell.bar_button/1,
          id: "pb-x-try",
          label: "Try",
          event: "preview_toggle",
          active: true,
          tone: :green,
          count: 2
        )

      assert attribute(html, "#pb-x-try", "aria-pressed") == "true"
      assert attribute(html, "#pb-x-try", "class") =~ "text-[#177a53]"
      assert html |> doc() |> LazyHTML.query("#pb-x-try-count") |> LazyHTML.text() =~ "2"
    end
  end

  test "divider/1 is a line hidden from readers" do
    html = render_component(&Shell.divider/1, %{})

    assert attribute(html, "span", "aria-hidden") == "true"
  end

  describe "status_chip/1" do
    test "with an event is a button, without one a label" do
      button =
        render_component(&Shell.status_chip/1,
          id: "pb-x-count",
          label: "4 to fix",
          tone: :error,
          dot: true,
          event: "set_rail_tab",
          value: %{tab: "audit"}
        )

      label = render_component(&Shell.status_chip/1, id: "pb-x-scope", label: "site-b")

      assert button |> doc() |> LazyHTML.query("button#pb-x-count") |> Enum.count() == 1
      assert attribute(button, "#pb-x-count", "class") =~ "text-[#a23a52]"
      assert label |> doc() |> LazyHTML.query("span#pb-x-scope") |> Enum.count() == 1
      assert attribute(label, "#pb-x-scope", "class") =~ "text-[#5c5a54]"
    end
  end

  describe "title_block/1" do
    test "a title with an event is a button, with the lead, the chips and the status line" do
      assigns = %{}

      html =
        rendered_to_string(~H"""
        <Shell.title_block
          id="pb-x-block"
          title="Walk C"
          title_event="kind_action"
          title_value={%{key: "rename"}}
          title_hint="Rename"
        >
          <:lead><a href="/workflows">Workflows ›</a></:lead>
          <:chips><Shell.status_chip id="pb-x-project" label="General" /></:chips>
          <:status><span id="pb-x-saved">Saved</span></:status>
        </Shell.title_block>
        """)

      assert attribute(html, "button#pb-x-block-title", "title") == "Rename"
      assert attribute(html, "button#pb-x-block-title", "phx-click") =~ "rename"
      assert html =~ "Workflows ›"
      assert html =~ "pb-x-project"
      assert html =~ "pb-x-saved"
    end

    test "a title without an event is a heading and no status line is drawn empty" do
      html = render_component(&Shell.title_block/1, id: "pb-x-block", title: "Home")

      assert html |> doc() |> LazyHTML.query("h1#pb-x-block-title") |> Enum.count() == 1
      refute html =~ "mt-0.5"
    end
  end
end
