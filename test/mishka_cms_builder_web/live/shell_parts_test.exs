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
      assert attribute(html, "#pb-x-try", "class") =~ "text-(--pb-success)"
      assert html |> doc() |> LazyHTML.query("#pb-x-try-count") |> LazyHTML.text() =~ "2"
    end
  end

  test "bar_button/1 with fold :always is a 32px square whose label is its title" do
    html =
      render_component(&Shell.bar_button/1,
        id: "pb-x-history",
        label: "History",
        icon: :history,
        event: "open_sheet",
        fold: :always
      )

    assert attribute(html, "#pb-x-history", "class") =~ "w-8"
    assert attribute(html, "#pb-x-history", "aria-label") == "History"
    assert attribute(html, "#pb-x-history [data-role=pb-lbl]", "class") == "sr-only"
  end

  describe "stage/1" do
    defp stage(attrs),
      do:
        render_component(
          &Shell.stage/1,
          Keyword.merge(
            [
              id: "pb-x-stage",
              label: "Publish v4",
              items: [%{key: "drafts", label: "Drafts", event: "open_sheet"}]
            ],
            attrs
          )
        )

    test "with something to publish is the violet button, 32px, with no number inside" do
      html = stage([])

      assert attribute(html, "#pb-x-stage", "data-state") == "changes"
      assert attribute(html, "#pb-x-stage-main", "class") =~ "h-8"
      assert attribute(html, "#pb-x-stage-main", "class") =~ "linear-gradient"
      # An upright tablet (768px) keeps the word.
      assert attribute(html, "[data-role=pb-lbl]", "class") == "max-[700px]:sr-only"
      assert html |> doc() |> LazyHTML.query("#pb-x-stage-blocked") |> Enum.count() == 0
    end

    test "blocked by problems carries a red corner dot and says how many on hover" do
      html = stage(problems: 4, label: "Publish")

      assert attribute(html, "#pb-x-stage", "data-state") == "blocked"
      assert attribute(html, "#pb-x-stage-main", "title") == "Fix 4 things first"
      assert html |> doc() |> LazyHTML.query("#pb-x-stage-blocked") |> Enum.count() == 1
      refute html |> doc() |> LazyHTML.query("#pb-x-stage-main") |> LazyHTML.text() =~ "4"
      refute attribute(html, "#pb-x-stage-main", "class") =~ "linear-gradient"
    end

    test "with nothing new is the quiet tint" do
      html = stage(state: :live, label: "v3 is live")

      assert attribute(html, "#pb-x-stage", "data-state") == "live"
      assert attribute(html, "#pb-x-stage-main", "class") =~ "bg-(--pb-focus-soft)"
      assert attribute(html, "#pb-x-stage-main", "title") == "Nothing new to publish"
    end

    test "for a person who may not publish is a dulled Publish with a lock, and the caret stays" do
      html = stage(publish?: false, locked: "A publisher publishes it")

      assert attribute(html, "#pb-x-stage", "data-state") == "locked"
      assert attribute(html, "#pb-x-stage-main", "disabled") == ""
      assert attribute(html, "#pb-x-stage-main", "title") == "A publisher publishes it"
      assert html |> doc() |> LazyHTML.query("#pb-x-stage-main") |> LazyHTML.text() =~ "Publish"
      assert html |> doc() |> LazyHTML.query("#pb-x-stage-caret") |> Enum.count() == 1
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
      assert attribute(button, "#pb-x-count", "class") =~ "text-(--pb-danger)"
      assert label |> doc() |> LazyHTML.query("span#pb-x-scope") |> Enum.count() == 1
      assert attribute(label, "#pb-x-scope", "class") =~ "text-(--pb-text-3)"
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

    test "the title wears the design's 15px Manrope at 800, as a button or a heading" do
      heading = render_component(&Shell.title_block/1, id: "pb-x-block", title: "Home")

      button =
        render_component(&Shell.title_block/1,
          id: "pb-x-block",
          title: "Walk C",
          title_event: "kind_action"
        )

      for html <- [heading, button] do
        class = attribute(html, "#pb-x-block-title", "class")
        assert class =~ "Manrope" and class =~ "font-extrabold" and class =~ "text-[15px]"
        refute class =~ "Space_Grotesk"
      end
    end
  end

  describe "side_panel/1" do
    test "a marked key's tab carries a dot, the others none" do
      assigns = %{}

      html =
        rendered_to_string(~H"""
        <Shell.side_panel
          id="pb-x"
          panel="left"
          width={320}
          var="--pb-x-w"
          min={260}
          max={560}
          tabs={[{"library", "Library", :plus}, {"inspector", "Inspector", :sliders}]}
          tab="library"
          tab_event="set_tab"
          marked={["inspector"]}
          toggle_event="toggle"
          rail_label="Library"
          rail_title="Show the panel"
        >
          <p>Body</p>
        </Shell.side_panel>
        """)

      assert html
             |> doc()
             |> LazyHTML.query("#pb-xtab-inspector #pb-xtab-inspector-mark")
             |> Enum.count() == 1

      assert html |> doc() |> LazyHTML.query("#pb-xtab-library-mark") |> Enum.count() == 0
    end
  end

  describe "on a narrow or touch screen" do
    test "a grip takes presses 14px past it under a finger, and looks the same" do
      html =
        render_component(&Shell.grip/1,
          id: "pb-grip-x",
          panel: "left",
          min: 260,
          max: 560,
          var: "--pb-x-w"
        )

      class = attribute(html, "[data-role=pb-grip]", "class")

      assert class =~ "pointer-coarse:after:-inset-[14px]"
      assert class =~ "w-1.5"
    end

    test "a press on a drawer's shade runs its close" do
      html = render_component(&Shell.drawer_backdrop/1, id: "pb-x-shade", click: "close")

      assert attribute(html, "#pb-x-shade", "phx-click") == "close"
      assert attribute(html, "#pb-x-shade", "aria-hidden") == "true"
      assert attribute(html, "#pb-x-shade", "class") =~ "hidden"
    end

    test "the command palette takes the whole screen below 680px" do
      html =
        render_component(&Shell.command_palette/1, commands: [], goto: [])

      assert attribute(html, "#pb-command", "class") =~ Shell.full_bleed(:shade)
      assert html =~ Shell.full_bleed(:box)
    end
  end

  describe "toasts/1" do
    test "a dark strip for each kind said, which takes no press but on its buttons" do
      html =
        render_component(&Shell.toasts/1,
          flash: %{"info" => "Saved.", "error" => "Refused."},
          undo: {:info, "Saved."}
        )

      strips =
        html |> doc() |> LazyHTML.query("[data-role=pb-toasts] > [phx-hook=FlashAutoDismiss]")

      assert Enum.count(strips) == 2
      assert attribute(html, "#mishka-flash", "class") =~ "pointer-events-none"
      refute attribute(html, "#flash-info", "class") =~ "pointer-events-auto"
      assert attribute(html, "#flash-info", "class") =~ "bg-(--pb-toast)"

      for button <- ~w(#flash-info-undo #flash-info-close #flash-error-close) do
        assert attribute(html, button, "class") =~ "pointer-events-auto"
      end

      refute html =~ ~s(id="flash-error-undo")
      assert attribute(html, "#flash-error", "role") == "alert"
      assert attribute(html, "#flash-info", "role") == "status"
    end

    test "each names its signal with an icon, and rises in over 0.16s unless motion is reduced" do
      html = render_component(&Shell.toasts/1, flash: %{"warning" => "Careful."})

      assert html =~ "hero-exclamation-triangle"
      assert attribute(html, "#flash-warning", "data-dismiss-after") == "8000"

      [["transition", %{"time" => 160, "transition" => [moving, _from, _to]}]] =
        html |> attribute("#flash-warning", "phx-mounted") |> JSON.decode!()

      assert "motion-safe:duration-[160ms]" in moving
    end

    test "a confirmation that offers Undo stays 8 seconds, as long as a warning; one without stays 5" do
      html =
        render_component(&Shell.toasts/1,
          flash: %{"success" => "Removed the step.", "info" => "Saved."},
          undo: {:success, "Removed the step."}
        )

      assert attribute(html, "#flash-success", "data-dismiss-after") == "8000"
      assert attribute(html, "#flash-info", "data-dismiss-after") == "5000"

      html =
        render_component(&Shell.toasts/1,
          flash: %{"success" => "Removed the step."},
          undo: {:success, "Something else."}
        )

      assert attribute(html, "#flash-success", "data-dismiss-after") == "5000"
    end

    test "with nothing to say the stack is still drawn, empty" do
      html = render_component(&Shell.toasts/1, flash: %{})

      assert html =~ ~s(id="mishka-flash")
      refute html =~ "FlashAutoDismiss"
    end
  end
end
