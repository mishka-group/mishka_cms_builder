# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Resources.Validations.HeldSource do
  @moduledoc """
  Holds a snippet's `source` to `MishkaCmsCore.Runtime.AgentHeex` when an agent writes it
  (`MishkaCmsCore.Runtime.AgentHeex.agent?/1` on the changeset's context) or the deployment turned
  page code off (`MishkaCmsCore.Runtime.Authoring.CodeAccess.enabled?/0`). Anyone else's snippet
  is checked by its `guardedstruct` alone, as a page template is.

  The error is on `source`, with the sentence that names the expression refused.
  """
  use Ash.Resource.Validation

  alias MishkaCmsCore.Runtime.AgentHeex
  alias MishkaCmsCore.Runtime.Authoring.CodeAccess

  @impl true
  def init(opts), do: {:ok, opts}

  @impl true
  def validate(changeset, _opts, _context) do
    case held?(changeset.context) do
      true -> changeset |> Ash.Changeset.get_attribute(:source) |> checked()
      false -> :ok
    end
  end

  @doc "Whether a write with this context is held to `MishkaCmsCore.Runtime.AgentHeex`."
  @spec held?(map()) :: boolean()
  def held?(context), do: AgentHeex.agent?(context) or not CodeAccess.enabled?()

  defp checked(source) when is_binary(source) do
    case AgentHeex.check(source) do
      :ok -> :ok
      {:error, message} -> {:error, field: :source, message: message}
    end
  end

  defp checked(_no_source), do: :ok

  @impl true
  def describe(_opts) do
    [message: "Validates that the source holds only the Elixir an agent may write", vars: []]
  end
end
