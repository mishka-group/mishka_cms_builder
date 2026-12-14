# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Resources.Validations.KindRecordReachable do
  @moduledoc """
  Refuses an agent switch on a record of an editor kind (`section: :kind`) that the person may not
  open, or that belongs to another site than the switch.

  A page, a layout, an error page and a component are checked by `SameSiteReference`, since the
  builder reads them. A kind's record belongs to the package that brings the kind, so it is asked
  on `"builder:agent:documents"` (`MishkaCmsBuilder.OpenToAgents.record/3`), as the actor: one
  answer for the one record. A kind no package answers for (no noun) is left as it is, since
  nothing here can read its records.

      create :turn_on do
        validate KindRecordReachable, where: [attribute_equals(:section, :kind)]
      end
  """
  use Ash.Resource.Validation
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.OpenToAgents

  @impl true
  def validate(changeset, _opts, context) do
    kind = Ash.Changeset.get_attribute(changeset, :kind)
    id = Ash.Changeset.get_attribute(changeset, :document_id)
    site_id = Ash.Changeset.get_attribute(changeset, :site_id) || Map.get(context, :tenant)

    case OpenToAgents.record({:kind, kind}, id, Map.get(context, :actor)) do
      :unknown -> :ok
      %{site_id: ^site_id} -> :ok
      _other -> {:error, field: :document_id, message: refusal()}
    end
  end

  defp refusal,
    do: dgettext_noop("errors", "This document is not one you may open on this site.")

  @impl true
  def has_validate?, do: true

  @impl true
  def supports(_opts), do: [Ash.Changeset]
end
