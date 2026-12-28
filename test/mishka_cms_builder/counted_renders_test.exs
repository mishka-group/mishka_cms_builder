# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.CountedRendersTest do
  @moduledoc "No test waits for a page by counting (`MishkaCmsBuilder.Test.CountedRenders`)."
  use ExUnit.Case, async: true

  alias MishkaCmsBuilder.Test.CountedRenders

  # `settled/1` itself asks `render_async/2`, and looks again.
  @helper "test/support/settled.ex"

  test "a test waits for a page until it is done, not for a count of renders" do
    found =
      for file <- Path.wildcard("test/**/*.{ex,exs}"),
          file != @helper,
          line <- file |> File.read!() |> CountedRenders.lines(),
          do: "#{file}:#{line}"

    assert found == [], """
    These wait for a page by counting:

    #{Enum.join(found, "\n")}

    Wait for the event itself, with assert_receive and a pattern on the message or the telemetry
    event, or call settled/1 (MishkaCmsBuilder.Test.Settled) for a page that has to be done.
    """
  end

  describe "a counted wait is found" do
    for {name, code} <- [
          {"an async render", "render_async(view)"},
          {"with a limit of its own", "render_async(view, 500)"},
          {"with a name for the answer", "html = render_async(view)"},
          {"in a pipe", "view |> render_async() |> unmarked()"},
          {"inside an assertion", "assert render_async(view) =~ row"},
          {"in the tuple a helper answers", "{:ok, view, render_async(view)}"},
          {"written in full", "Phoenix.LiveViewTest.render_async(view)"},
          {"the same page twice", "render(view)\nrender(view)"},
          {"with a comment and a blank line", "render(view)\n\n# again\nrender(view)"},
          {"a field of a map", "render(ctx.view)\nrender(ctx.view)"},
          {"in a pair", "render(view)\n{view, render(view)}"},
          {"both written in full",
           "Phoenix.LiveViewTest.render(view)\nPhoenix.LiveViewTest.render(view)"},
          {"a loop", "for _read <- 1..4, do: render(view)"},
          {"a loop with a body", "for _ <- 1..count do\n  render(a)\n  render(b)\nend"}
        ] do
      test name do
        assert CountedRenders.lines(unquote(code) <> "\n:ok") == [1]
      end
    end

    test "at the line where each starts" do
      code = """
      defp seen(view) do
        :ok = drain()
        render(view)
        render(view)
        assert_patch(view)
        render(view)
        render_async(view)
      end
      """

      assert CountedRenders.lines(code) == [3, 7]
    end
  end

  describe "it leaves alone" do
    for {name, code} <- [
          {"one render", "render(view)\nassert has_element?(view, row)"},
          {"a page that is done", "settled(view)\nassert render(view) =~ row"},
          {"two pages", "render(first)\nrender(second)"},
          {"a render before and after a step", "render(view)\ndrain()\nrender(view)"},
          {"the render of a component", "Card.render(assigns)\nCard.render(assigns)"},
          {"two elements",
           "a = view |> element(x) |> render()\nb = view |> element(y) |> render()"},
          {"a loop over pages", "for page <- pages, do: render(page)"},
          {"a loop that presses", "for _ <- 1..6, do: render_click(view, zoom)"},
          {"words in a string", ~S|"render_async(view)\nrender(view)"|}
        ] do
      test name do
        assert CountedRenders.lines(unquote(code) <> "\n:ok") == []
      end
    end
  end
end
