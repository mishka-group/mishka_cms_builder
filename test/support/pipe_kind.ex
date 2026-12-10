# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.PipeKind do
  @moduledoc """
  Test editor kind: the graph demo drawn the way a workflow's pipes are, 3 px lines with ringed
  ends (`edge(width: 3, ends: :dots)`), tinted badges per tone, and its own edge label, which
  words an unnamed chosen pipe "Always", with the rule its Layers row shows (`rule_text/1`).
  """
  use MishkaCmsCore.Builder.Kind
  import Phoenix.Component, only: [sigil_H: 2]

  editor do
    key "test.pipes"
    label "Pipes graph"
    canvas(:graph)
    document(MishkaCmsBuilder.Dev.GraphDemo.Document)
  end

  graph do
    edge(width: 3, ends: :dots)
    edge_label_component({MishkaCmsBuilder.Test.PipeKind, :badge})

    edge_colours(
      plain: [line: "#8a877f", fill: "#f2f1ec", border: "#ecebe6", ink: "#5c5a54"],
      ok: [line: "#1f9d6b", fill: "#f3f8f4", border: "#bfe0cd", ink: "#177a53"],
      no: [line: "#c8546d", fill: "#fdf4f6", border: "#f0d5dc", ink: "#a23a52"]
    )
  end

  @doc "The rule a pipe's badge leaves out: a pipe in the `ok` tone goes on when it is saved."
  def rule_text(%{tone: :ok}), do: "when: saved"
  def rule_text(_edge), do: nil

  @doc "A pipe's badge: its label, or \"Always\" for an unnamed one."
  def badge(assigns) do
    assigns = Phoenix.Component.assign(assigns, :words, assigns.edge.label || "Always")

    ~H"""
    <span data-test-badge>{@words}</span>
    """
  end
end

defmodule MishkaCmsBuilder.Test.PipeKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.PipeKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [MishkaCmsBuilder.Test.PipeKind]}}

  def call(payload), do: {:reply, payload}
end
