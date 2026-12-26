# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindPublishStageTest do
  @moduledoc """
  The stage the top bar draws (`MishkaCmsBuilderWeb.Live.KindPublish.stage/2`) carries the look
  its button takes: what the kind's `stage state` answers, `:changes` when it says nothing or
  answers something the builder does not know. A refused publish names the first error
  (`MishkaCmsBuilderWeb.Live.KindPublish.refusal/2`). The top bar's controls carry their place and
  tone (`MishkaCmsBuilderWeb.Live.KindParts.topbar/1`).
  """
  use ExUnit.Case, async: false

  import MishkaCmsCore.Test.Text

  alias MishkaCmsBuilder.Test.ChromeKind
  alias MishkaCmsBuilder.Test.LiveKind
  alias MishkaCmsBuilder.Test.StageKind
  alias MishkaCmsBuilderWeb.Live.KindParts
  alias MishkaCmsBuilderWeb.Live.KindPublish

  @ctx %{actor: nil, site_id: nil, id: "demo", params: %{}, token: nil}

  setup do
    on_exit(fn -> StageKind.Document.state(nil, :set) end)
  end

  test "a kind's stage state is the button's look" do
    assert %{state: :changes, label: "Publish v3", locked: nil} =
             KindPublish.stage(StageKind, @ctx)

    :ok = StageKind.Document.state(:blocked, :set)
    assert %{state: :blocked} = KindPublish.stage(StageKind, @ctx)

    :ok = StageKind.Document.state(:live, :set)
    assert %{state: :live} = KindPublish.stage(StageKind, @ctx)
  end

  test "an answer the builder does not know, or no stage state, is :changes" do
    :ok = StageKind.Document.state(:nowhere, :set)

    assert %{state: :changes} = KindPublish.stage(StageKind, @ctx)
    assert %{state: :changes} = KindPublish.stage(ChromeKind, @ctx)
    assert KindPublish.stage(LiveKind, @ctx) == nil
  end

  test "a refused publish names the first error and how many more there are" do
    findings = [
      %{level: :warning, message: "Name is long."},
      %{level: :error, message: "URL is required."},
      %{level: :error, message: "Body is empty."},
      %{level: :error, message: "Key is taken."}
    ]

    assert {:fix, told} = KindPublish.refusal(findings, true)
    assert unmarked(told) == "Fix 3 things first: URL is required, and 2 more."

    assert {:fix, told} = KindPublish.refusal(Enum.take(findings, 2), true)
    assert unmarked(told) == "Fix 1 thing first: URL is required."

    assert KindPublish.refusal(Enum.take(findings, 1), true) == nil
  end

  test "a refused publish counts the warnings that hold it, as the Audit does, and names the error" do
    due = %{level: :warning, holds: true, message: "It was never tried."}
    error = %{level: :error, message: "URL is required."}

    assert {:fix, told} = KindPublish.refusal([due, error, %{due | holds: false}], true)
    assert unmarked(told) == "Fix 2 things first: URL is required, and 1 more."

    # Alone it refuses nothing here: the kind's own window names it.
    assert KindPublish.refusal([due], true) == nil
  end

  test "a top bar control carries its place and tone, the bar's place when it says nothing" do
    assert [_one | _rest] = actions = KindParts.topbar(LiveKind)
    assert Enum.all?(actions, &(&1.config.place == :bar and is_nil(&1.config.tone)))
  end
end
