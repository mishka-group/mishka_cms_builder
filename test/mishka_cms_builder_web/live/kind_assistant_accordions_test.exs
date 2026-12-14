# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindAssistantAccordionsTest do
  @moduledoc """
  The agents banner's two accordions (`MishkaCmsBuilderWeb.Live.KindAssistant.agents/1`): the
  press flips `data-open` and `inert` in the browser, and the target animates its height and
  fade over 200 ms in both directions, with no motion under reduced motion. "Connect an agent"
  sits inside the details, so its own height is capped: an animated height the details' cap
  would clip shows as a jump.
  """
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias MishkaCmsBuilderWeb.Live.KindAssistant

  @moduletag :unit

  @card %{on?: true, by: nil, at: nil, agents: [], entries: []}

  setup_all do
    %{html: render_component(&KindAssistant.agents/1, card: @card) |> LazyHTML.from_fragment()}
  end

  defp attr!(html, selector, name),
    do: html |> LazyHTML.query(selector) |> LazyHTML.attribute(name) |> List.first()

  defp ops!(html, selector),
    do: html |> attr!(selector, "phx-click") |> JSON.decode!()

  for {row, target} <- [
        {"#pb-agents-more", "#pb-agents-details"},
        {"#pb-agents-connect-more", "#pb-agents-connect-body"}
      ] do
    test "#{row} flips data-open and inert on #{target}", %{html: html} do
      ops = ops!(html, unquote(row))

      for attr <- ["data-open", "inert"] do
        assert Enum.any?(ops, fn
                 ["toggle_attr", %{"attr" => [^attr | _], "to" => unquote(target)}] -> true
                 _op -> false
               end)
      end
    end

    test "#{target} starts folded and inert and animates height and fade both ways", %{
      html: html
    } do
      classes = attr!(html, unquote(target), "class")

      assert LazyHTML.query(html, unquote(target)) |> LazyHTML.attribute("inert") == [""]
      assert classes =~ "grid-rows-[0fr]"
      assert classes =~ "opacity-0"
      assert classes =~ "transition-[grid-template-rows,opacity]"
      assert classes =~ "duration-200"
      assert classes =~ "data-open:grid-rows-[1fr]"
      assert classes =~ "data-open:opacity-100"
      assert classes =~ "motion-reduce:transition-none"
    end
  end

  test "Connect an agent scrolls inside its own cap so its height shows as it animates", %{
    html: html
  } do
    classes = attr!(html, "#pb-agents-connect", "class")

    assert classes =~ ~r/max-h-\[min\(\d+vh,\d+px\)\]/
    assert classes =~ "overflow-y-auto"
  end

  test "the details' cap is larger than Connect's, so it never clips Connect's growth", %{
    html: html
  } do
    details =
      html
      |> LazyHTML.query("#pb-agents-details .overflow-y-auto")
      |> LazyHTML.attribute("class")
      |> List.first()

    [outer_px] = Regex.run(~r/max-h-\[min\(\d+vh,(\d+)px\)\]/, details, capture: :all_but_first)
    connect = attr!(html, "#pb-agents-connect", "class")
    [inner_px] = Regex.run(~r/max-h-\[min\(\d+vh,(\d+)px\)\]/, connect, capture: :all_but_first)

    assert String.to_integer(outer_px) >= String.to_integer(inner_px) + 242
  end

  test "the decision block sits inset under the tab bar, with room above and a rounded card" do
    connect = %{
      cards: [
        %{id: "c1", title: "Run it", asked_at: nil, who: "Claude Code", body: nil, tool: nil}
      ],
      settled: %{"c1" => %{tone: :ok, text: "Approved"}}
    }

    html =
      render_component(&MishkaCmsBuilderWeb.Live.AgentConnect.cards/1, connect: connect)
      |> LazyHTML.from_fragment()

    classes = attr!(html, "#pb-agent-cards", "class")

    for class <- ["mx-3", "mt-3", "mb-1", "rounded-[16px]", "border", "p-2.5"],
        do: assert(classes =~ class)

    refute classes =~ "border-b"
  end
end
