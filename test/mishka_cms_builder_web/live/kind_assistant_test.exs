# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindAssistantTest do
  @moduledoc """
  The Assistant's empty state (`MishkaCmsBuilderWeb.Live.KindAssistant.empty/1`) says no
  assistant is connected and what one will do, and offers nothing to type into.
  """
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias MishkaCmsBuilder.Test.LiveKind
  alias MishkaCmsBuilderWeb.Live.KindAssistant

  @moduletag :unit

  test "says no assistant is connected, with no form, no input and no Send" do
    html = render_component(&KindAssistant.empty/1, kind: LiveKind)

    assert html =~ "No assistant is connected"
    refute html =~ "<form"
    refute html =~ "<input"
    refute html =~ "<textarea"
    refute html =~ "roadmap"
    refute html =~ "pb-kind-assistant-pick"
  end

  test "with assistants to pick it says so, and links to the form for who may change settings" do
    master = %{id: "m", site_id: nil, permissions: [%{name: "*"}]}

    pick =
      &render_component(fn a -> KindAssistant.empty(a) end,
        kind: LiveKind,
        pick: :unpicked,
        current_user: &1
      )

    assert pick.(master) =~ "This site has not picked an assistant"
    assert pick.(master) =~ ~s(href="/admin/dashboard/settings?tab=assistant")
    refute pick.(nil) =~ "/admin/dashboard/settings"
  end
end
