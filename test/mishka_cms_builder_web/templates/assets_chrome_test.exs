# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Templates.AssetsChromeTest do
  @moduledoc """
  "Select all" of the Assets sheet has something to pick only while the sheet holds a file, and an
  empty sheet says whether the folder is empty or the search found none.
  """
  use ExUnit.Case, async: true
  @moduletag :unit

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias MishkaCmsBuilderWeb.Templates.AssetsChrome
  alias MishkaGervaz.UIAdapters.Tailwind

  for {files, all?, shut?} <- [
        {0, false, true},
        {0, true, false},
        {1, false, false},
        {nil, false, false}
      ] do
    test "over #{inspect(files)} files, on: #{all?}, the box is shut: #{shut?}" do
      box =
        (&AssetsChrome.selection/1)
        |> render_component(
          static: %{id: "assets", ui_adapter: Tailwind},
          state: %{total_count: unquote(files), select_all?: unquote(all?)},
          myself: nil,
          show_checkboxes: true,
          show_bulk_actions: false
        )
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#assets-select-all")

      assert Enum.count(box) == 1
      assert LazyHTML.attribute(box, "disabled") != [] == unquote(shut?)
    end
  end

  for {typed, said} <- [
        {nil, "No files in this folder yet"},
        {"", "No files in this folder yet"},
        {"zzz", "No file matches your search"}
      ] do
    test "an empty sheet searched for #{inspect(typed)} says so" do
      html =
        render_component(&AssetsChrome.empty/1,
          static: %{id: "assets", ui_adapter: Tailwind},
          state: %{filter_values: %{search: unquote(typed)}},
          myself: nil,
          empty?: true
        )

      assert html =~ unquote(said)
    end
  end
end
