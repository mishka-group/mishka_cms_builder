# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.ShellThemeTest do
  @moduledoc """
  The editor's design tokens (`MishkaCmsBuilderWeb.Live.Shell.theme/1`): every colour the shared
  chrome draws is a token, every token it reads is declared with a light and a dark value and a
  forced-colours one, and the theme box sets the dark colour scheme only where the page reads the
  tokens' dark values.
  """
  use ExUnit.Case, async: true

  import Phoenix.Component, only: [sigil_H: 2]
  import Phoenix.LiveViewTest

  alias MishkaCmsBuilderWeb.Live.Shell

  @moduletag :unit

  @chrome ~w(shell.ex graph_canvas.ex kind_assistant.ex kind_chrome.ex kind_code.ex kind_drawer.ex
             kind_preview.ex kind_publish.ex kind_sheet.ex kind_topbar.ex kind_tree.ex
             ../ui_adapters/library.ex ../templates/library.ex)

  # A person's colour on a disc (`Shell.avatar_tint/1`) and a notice's background are data, the
  # same in both modes, with white words on them.
  @data_colours ~w(#5b57d6 #1f9d6b #c07a2a #b5495f #2f7fb5 #16a34a #2563eb #b45309 #dc2626)

  defp theme_classes(dark) do
    assigns = %{dark: dark}

    ~H"""
    <Shell.theme dark={@dark}>
      <p>x</p>
    </Shell.theme>
    """
    |> rendered_to_string()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("[data-role=pb-theme]")
    |> LazyHTML.attribute("class")
    |> hd()
    |> String.split()
  end

  defp declared(classes) do
    for class <- classes,
        [_, name, value] <- [Regex.run(~r/^\[--pb-([a-z0-9-]+):(.+)\]$/, class)],
        into: %{},
        do: {name, value}
  end

  defp source(file), do: File.read!(Path.join("lib/mishka_cms_builder_web/live", file))

  test "every token the chrome reads is declared, with a forced-colours value" do
    classes = theme_classes(:tokens)
    tokens = declared(classes)

    forced =
      for class <- classes,
          [_, name] <- [Regex.run(~r/^forced-colors:\[--pb-([a-z0-9-]+):[A-Za-z]+\]$/, class)],
          do: name

    read =
      for file <- @chrome ++ ["panels.ex"],
          [_, name] <- Regex.scan(~r/[\(]--pb-([a-z0-9-]+)\)/, source(file)),
          not String.ends_with?(name, ["-w", "-h", "-zoom", "-guide"]),
          uniq: true,
          do: name

    assert read != []
    assert read -- Map.keys(tokens) == []
    assert Map.keys(tokens) -- forced == []
  end

  test "a token holds its light value first and its dark value second" do
    tokens = declared(theme_classes(:tokens))

    assert tokens["work"] == "light-dark(#f6f5f2,#1e1d1a)"
    assert tokens["focus"] =~ ~r/^light-dark\(#4f4bcc,#[0-9a-f]{6}\)$/
    assert tokens["code"] == "#17161a"

    for {name, value} <- tokens do
      assert value =~ ~r/^(light-dark\(#[0-9a-f]{6},#[0-9a-f]{6}\)|#[0-9a-f]{6})$/, name
    end
  end

  # WCAG's relative luminance and contrast ratio, for `#rrggbb`.
  defp luminance("#" <> hex) do
    [r, g, b] =
      for <<pair::binary-size(2) <- hex>> do
        c = String.to_integer(pair, 16) / 255
        if c <= 0.03928, do: c / 12.92, else: :math.pow((c + 0.055) / 1.055, 2.4)
      end

    0.2126 * r + 0.7152 * g + 0.0722 * b
  end

  defp contrast(a, b) do
    [low, high] = Enum.sort([luminance(a), luminance(b)])
    (high + 0.05) / (low + 0.05)
  end

  test "every word colour but the disabled one reads at 4.5:1 on the dark surfaces" do
    tokens = declared(theme_classes(:tokens))
    dark = fn name -> tokens[name] |> String.split([",", ")"]) |> Enum.at(1) end

    for name <- Map.keys(tokens),
        String.starts_with?(name, "text"),
        name != "text-disabled",
        ground <- ~w(float work fill) do
      assert contrast(dark.(name), dark.(ground)) >= 4.5, "#{name} on #{ground}"
    end
  end

  # The hues a line out of a group may be drawn in, besides the signals: its line, its badge's
  # words and its badge's fill.
  @line_hues [
    {"text-muted-3", "text-3", "fill"},
    {"success-solid", "success", "success-soft-5"},
    {"danger-solid-2", "danger", "danger-soft"},
    {"focus-cool-solid", "focus-cool", "focus-cool-soft"},
    {"purple-solid", "purple", "purple-soft"},
    {"teal-solid", "teal", "teal-soft"},
    {"pink-solid", "pink", "pink-soft"}
  ]

  test "every line hue reads at 3:1 on the canvas and its badge's words at 4.5:1, light and dark" do
    tokens = declared(theme_classes(:tokens))
    mode = fn name, at -> tokens[name] |> String.split(["(", ",", ")"]) |> Enum.at(at) end

    for {line, ink, fill} <- @line_hues, at <- [1, 2] do
      assert contrast(mode.(line, at), mode.("work-canvas", at)) >= 3, "#{line} (#{at})"
      assert contrast(mode.(ink, at), mode.(fill, at)) >= 4.5, "#{ink} on #{fill} (#{at})"
    end
  end

  test "four signals and three line hues, and no other chromatic family" do
    families =
      theme_classes(:tokens)
      |> declared()
      |> Map.keys()
      |> Enum.map(&(&1 |> String.split("-") |> hd()))
      |> Enum.uniq()

    assert Enum.sort(
             families --
               ~w(chrome toolbox inspector float work fill hover subtle toast
                                   scrim inverse on border divider handle dot ink text code scroll)
           ) ==
             ~w(danger focus pink purple success teal warning)
  end

  test "only a page that reads the dark values turns the colour scheme dark" do
    assert "[[data-theme=dark]_&]:[color-scheme:dark]" in theme_classes(:tokens)
    refute "[[data-theme=dark]_&]:[color-scheme:dark]" in theme_classes(:filter)
    assert "[[data-theme=dark]_&]:[color-scheme:light]" in theme_classes(:filter)
  end

  test "the box adds no layout, and carries the focus ring and the reduced motion" do
    classes = theme_classes(:tokens)

    assert "contents" in classes

    assert Enum.any?(
             classes,
             &(&1 =~ ":focus-visible" and &1 =~ "outline:2px_solid_var(--pb-focus)")
           )

    assert Enum.any?(
             classes,
             &String.starts_with?(&1, "motion-reduce:[&_*]:[transition-duration")
           )
  end

  test "every scroll area inside the box is thin and quiet, from one set of classes" do
    classes = theme_classes(:tokens)
    tokens = declared(classes)

    assert "[:where(&)_*]:[scrollbar-width:thin]" in classes

    assert "[:where(&)_:where(:not(:hover,:focus-within))]:[scrollbar-color:transparent_transparent]" in classes

    assert "[:where(&)_:where(:hover,:focus-within)]:[scrollbar-color:var(--pb-scroll)_transparent]" in classes

    assert Enum.any?(classes, &(&1 =~ "::-webkit-scrollbar-thumb" and &1 =~ "bg-(--pb-scroll)"))
    assert Enum.any?(classes, &(&1 =~ "::-webkit-scrollbar-thumb" and &1 =~ "rounded-full"))
    assert Enum.any?(classes, &(&1 =~ "::-webkit-scrollbar-track" and &1 =~ "bg-transparent"))

    assert tokens["scroll"] =~ ~r/^light-dark\(#[0-9a-f]{6},#[0-9a-f]{6}\)$/
    assert tokens["scroll-hover"] =~ ~r/^light-dark\(#[0-9a-f]{6},#[0-9a-f]{6}\)$/
  end

  test "a scroll area's bar shows only while that area is hovered or holds the focus, never passed down from a hovered wrapper" do
    colours = Enum.filter(theme_classes(:tokens), &(&1 =~ "scrollbar-color:"))

    for class <- colours, not String.starts_with?(class, "forced-colors:") do
      assert String.starts_with?(class, "[:where(&)_"),
             "#{class} sets scrollbar-color on the box itself, which every pane inherits"
    end

    assert [hover] = Enum.filter(colours, &(&1 =~ "var(--pb-scroll)"))
    assert [rest] = Enum.filter(colours, &(&1 =~ "transparent_transparent"))
    assert hover =~ ":where(:hover,:focus-within)"
    assert rest =~ ":where(:not(:hover,:focus-within))"
  end

  test "under forced colours the scroll areas fall back to the system's, and a code surface has its own greys" do
    classes = theme_classes(:tokens)

    assert "forced-colors:[:where(&)_*]:[scrollbar-color:auto]!" in classes
    assert "forced-colors:[:where(&)_*]:[scrollbar-width:auto]!" in classes
    assert "forced-colors:[--pb-scroll:GrayText]" in classes

    assert Shell.code_scroll() =~ "[--pb-scroll:var(--pb-code-handle)]"
    assert Shell.code_scroll() =~ "[--pb-scroll-hover:var(--pb-code-text-faint)]"
  end

  test "the shared chrome types no colour of its own" do
    for file <- @chrome,
        {line, number} <- file |> source() |> String.split("\n") |> Enum.with_index(1),
        not String.starts_with?(String.trim_leading(line), "#"),
        hex <- Regex.scan(~r/-\[#[0-9a-fA-F]{3,8}\]|\[[^\]\s"]*#[0-9a-fA-F]{6}[^\]\s"]*\]/, line),
        hex = hd(hex),
        not String.starts_with?(hex, "[--pb-"),
        not Enum.any?(@data_colours, &String.contains?(hex, &1)) do
      flunk("#{file}:#{number} types #{hex}; read a token from `Shell.theme/1` instead")
    end
  end
end
