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
    refute html =~ "pb-kind-assistant-install"
  end

  test "links to the extensions for a person who may install one" do
    html = render_component(&KindAssistant.empty/1, kind: LiveKind, install_path: "/x/extensions")

    assert html =~ ~s(href="/x/extensions")
  end
end
