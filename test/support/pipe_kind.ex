# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.PipeKind do
  @moduledoc """
  Test editor kind: the graph demo drawn the way a workflow's pipes are, 3 px lines with ringed
  ends (`edge(width: 3, ends: :dots)`), tinted badges per tone, and its own edge label, which
  words an unnamed chosen pipe "Always", with the rule its Layers row shows (`rule_text/2`), both worked out with the pipe's siblings.
  """
  use MishkaCmsCore.Builder.Kind
  import Phoenix.Component, only: [sigil_H: 2]

  editor do
    key "test.pipes"
    label "Pipes graph"
    canvas(:graph)
    views([:canvas, :outline])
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

  @doc """
  The rule a pipe's badge leaves out, worked out with its siblings: a pipe in the `ok` tone goes on
  when it is saved, and an unnamed plain one beside a named one is the otherwise path.
  """
  def rule_text(%{tone: :ok}, _siblings), do: "when: saved"
  def rule_text(edge, siblings), do: (otherwise?(edge, siblings) && "otherwise") || nil

  @doc "The words of a pipe among its siblings, so an otherwise path has its badge unchosen."
  def label_text(edge, siblings),
    do: edge.label || (otherwise?(edge, siblings) && "Otherwise") || nil

  @doc """
  A pipe's badge: its label, "Otherwise" for an unnamed plain one beside a named one, or
  "Always", with its place among its siblings (`data-test-place`, such as `2/3`).
  """
  def badge(assigns) do
    edge = assigns.edge
    siblings = assigns[:siblings] || [edge]

    assigns =
      Phoenix.Component.assign(assigns,
        words: edge.label || (otherwise?(edge, siblings) && "Otherwise") || "Always",
        place: "#{Enum.find_index(siblings, &(&1.id == edge.id)) + 1}/#{length(siblings)}"
      )

    ~H"""
    <span data-test-badge data-test-place={@place}>{@words}</span>
    """
  end

  defp otherwise?(%{label: nil, tone: :plain}, siblings),
    do: Enum.any?(siblings, &(is_binary(&1.label) and &1.label != ""))

  defp otherwise?(_edge, _siblings), do: false
end

defmodule MishkaCmsBuilder.Test.PipeKind.Plugin do
  @moduledoc "Adds `MishkaCmsBuilder.Test.PipeKind` on `builder:kinds`."
  use MishkaInstaller.Event.Hook, event: "builder:kinds"

  @impl true
  def call(%{kinds: kinds} = payload),
    do: {:reply, %{payload | kinds: kinds ++ [MishkaCmsBuilder.Test.PipeKind]}}

  def call(payload), do: {:reply, payload}
end
