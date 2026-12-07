# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindDrawerTest do
  @moduledoc """
  The kind drawer's close (`MishkaCmsBuilderWeb.Live.KindDrawer`): the drawer and its grip leave
  in the browser before the close is sent, fading while their height closes to nothing in the
  time `Panels.drawer_in/0` takes, and nothing touches the height they were dragged to.
  """
  use ExUnit.Case, async: true

  import Phoenix.Component, only: [sigil_H: 2]
  import Phoenix.LiveViewTest

  alias MishkaCmsBuilderWeb.Live.KindDrawer

  @moduletag :unit

  defp drawer(close, target \\ nil) do
    assigns = %{close: close, target: target}

    ~H"""
    <KindDrawer.drawer id="run-drawer" close={@close} target={@target} height={340}>
      <:head>head</:head>
      body
    </KindDrawer.drawer>
    """
    |> rendered_to_string()
    |> LazyHTML.from_fragment()
  end

  defp ops(html, selector, attribute) do
    html
    |> LazyHTML.query(selector)
    |> LazyHTML.attribute(attribute)
    |> hd()
    |> JSON.decode!()
  end

  defp arrival do
    [["transition", %{"time" => time, "transition" => [classes, from, to]}]] =
      ops(drawer("toggle"), "#run-drawer", "phx-mounted")

    {time, classes, from, to}
  end

  test "the close button hides the drawer and its grip, then pushes the close" do
    assert [
             ["hide", %{"to" => "#run-drawer-grip, #run-drawer"} = hide],
             ["push", %{"event" => "toggle"}]
           ] = ops(drawer("toggle"), "#run-drawer-close", "phx-click")

    {time, _classes, _from, _to} = arrival()
    assert %{"time" => ^time, "transition" => leaving} = hide
    assert_folds(leaving)
  end

  defp assert_folds([classes, from, to]) do
    assert "transition-[height,opacity]" in classes
    assert "opacity-100" in from
    assert "opacity-0" in to and "!h-[var(--pb-kind-drawer-rest,0px)]" in to
  end

  test "the push goes to the component that closes it" do
    target = %Phoenix.LiveComponent.CID{cid: 7}

    assert [["hide", _hide], ["push", %{"event" => "toggle", "target" => 7}]] =
             ops(drawer("toggle", target), "#run-drawer-close", "phx-click")
  end

  test "a JS close runs after the leaving" do
    close = Phoenix.LiveView.JS.dispatch("closed")

    assert [["hide", %{"to" => "#run-drawer-grip, #run-drawer"}], ["dispatch", _dispatch]] =
             ops(drawer(close), "#run-drawer-close", "phx-click")
  end

  test "nothing in the close resets the dragged height" do
    html = drawer("toggle")

    assert ops(html, "#run-drawer-close", "phx-click") |> Enum.map(&hd/1) == ["hide", "push"]

    assert html |> LazyHTML.query("#run-drawer") |> LazyHTML.attribute("style") ==
             ["height:var(#{KindDrawer.height_var()}, 340px);--pb-kind-drawer-rest:0px"]
  end

  test "a drawer taken away without its button leaves the same way" do
    {time, _classes, _from, _to} = arrival()
    html = drawer("toggle")

    for selector <- ["#run-drawer", "#run-drawer-grip"] do
      assert [["hide", %{"time" => ^time, "transition" => leaving} = hide]] =
               ops(html, selector, "phx-remove")

      assert_folds(leaving)
      refute Map.has_key?(hide, "to")
    end
  end
end
