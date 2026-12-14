# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Resources.Checks.AgentsOn do
  @moduledoc """
  A policy check for a generic action of `MishkaCmsBuilder.AgentDocument`: a person has turned
  agents on for the document the action names (`MishkaCmsBuilder.AgentAccess.on/3`), for the
  call's site: the actor's own, else the call's tenant, else any site's switch of that document,
  for a master with no tenant.

      policy action([:read_document, :apply_ops, :undo]) do
        error_message &MishkaCmsBuilder.Resources.Checks.AgentsOn.refusal/2
        authorize_if {MishkaCmsBuilder.Resources.Checks.AgentsOn, section: :source, id: :id}
      end

  It is read on every call, so turning agents off refuses the agent's very next call.

  An editor kind's record (`MishkaCmsBuilder.AgentKindDocument`) names the argument holding the
  kind's key instead of a section:

      authorize_if {MishkaCmsBuilder.Resources.Checks.AgentsOn, kind: :kind, id: :id}

  ## Options

    * `:section` — the argument holding the section (`:page`, `:layout`, `:error_page`,
      `:component`). Required unless `:kind` is given.
    * `:kind` — the argument holding an editor kind's key.
    * `:id` — the argument holding the document's id. Required.
  """
  use Ash.Policy.SimpleCheck
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.AgentAccess

  @impl true
  def describe(opts),
    do: "a person turned agents on for the #{opts[:section] || opts[:kind]} the action names"

  @impl true
  def match?(actor, %{subject: %Ash.ActionInput{arguments: arguments, tenant: tenant}}, opts) do
    arguments
    |> section(opts)
    |> AgentAccess.on(Map.get(arguments, opts[:id]), site(actor, tenant))
    |> is_struct(AgentAccess)
  end

  def match?(_actor, _context, _opts), do: false

  defp section(arguments, opts) do
    case opts[:kind] do
      nil -> Map.get(arguments, opts[:section])
      kind -> {:kind, Map.get(arguments, kind)}
    end
  end

  @doc "The sentence an agent reads when agents are off for the document it named."
  @spec refusal(term(), map()) :: String.t()
  def refusal(_subject, _context),
    do:
      gettext(
        "Agents are off for this page. A person turns them on in the editor's Assistant tab."
      )

  @doc "The sentence an agent reads when agents are off for the record of an editor kind it named."
  @spec kind_refusal(term(), map()) :: String.t()
  def kind_refusal(_subject, _context),
    do:
      gettext(
        "Agents are off for this document. A person turns them on in its editor's Assistant tab."
      )

  defp site(%{site_id: site_id}, _tenant) when is_binary(site_id), do: site_id
  defp site(_actor, tenant), do: tenant
end
