# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Resources.Checks.AssistantAsked do
  @moduledoc """
  A policy check for a generic action of `MishkaCmsBuilder.AgentKindDocument` or
  `MishkaCmsBuilder.AgentDocument`: the call is the site's assistant at work on what the actor asked of it, on the record the action names
  (`MishkaCmsBuilder.Assistant.standing_on/4`). It stands beside
  `MishkaCmsBuilder.Resources.Checks.AgentsOn`, so such a call needs no switch, and every other
  call still does.

      policy action([:read_kind, :apply_ops, :undo, :check]) do
        error_message &MishkaCmsBuilder.Resources.Checks.AssistantAsked.refusal/2
        authorize_if {MishkaCmsBuilder.Resources.Checks.AssistantAsked, kind: :kind, id: :id}
        authorize_if {MishkaCmsBuilder.Resources.Checks.AgentsOn, kind: :kind, id: :id}
      end

  The ask is read from the call's context (`MishkaCmsBuilder.Assistant.context/1`), which code
  sets and an agent's arguments do not reach. A call with none is refused here.

  ## Options

    * `:kind` — the argument holding the editor kind's key.
    * `:section` — the argument holding a section of the page editor. Required unless `:kind` is
      given.
    * `:id` — the argument holding the record's id. Required.
  """
  use Ash.Policy.SimpleCheck

  alias MishkaCmsBuilder.Assistant
  alias MishkaCmsBuilder.Resources.Checks.AgentsOn
  alias MishkaCmsCore.Runtime.Authoring.Section

  @impl true
  def describe(opts),
    do: "the actor asked the site's assistant on the #{opts[:kind] || opts[:section]} it names"

  @impl true
  def match?(actor, %{subject: %Ash.ActionInput{arguments: arguments, context: context}}, opts) do
    case Assistant.asked_in(context) do
      nil ->
        false

      ask ->
        id = Map.get(arguments, opts[:id])
        ask |> Assistant.standing_on(editor(arguments, opts), id, actor) |> stands?()
    end
  end

  def match?(_actor, _context, _opts), do: false

  defp editor(arguments, opts) do
    case opts[:kind] do
      nil -> arguments |> Map.get(opts[:section]) |> Section.normalize()
      kind -> Map.get(arguments, kind)
    end
  end

  defp stands?({:ok, _asked, _session}), do: true
  defp stands?({:error, _sentence}), do: false

  @doc """
  The sentence a refused call reads: for one that carries an ask, that it is over; else that
  agents are off for the record (`AgentsOn.refusal/2`, `AgentsOn.kind_refusal/2`).
  """
  @spec refusal(term(), map()) :: String.t()
  def refusal(%Ash.ActionInput{context: context} = subject, given) do
    case Assistant.asked_in(context) do
      nil -> off(subject, given)
      _ask -> Assistant.over()
    end
  end

  def refusal(subject, given), do: AgentsOn.kind_refusal(subject, given)

  defp off(%{arguments: %{source: _section}} = subject, given),
    do: AgentsOn.refusal(subject, given)

  defp off(subject, given), do: AgentsOn.kind_refusal(subject, given)
end
