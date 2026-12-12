# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Resources.Checks.OpensEditor do
  @moduledoc """
  A policy check for a generic action: the actor may open the builder on the section one of the
  action's arguments names (`MishkaCmsCore.Runtime.Authoring.Section.allowed?/2`), the permission
  the editor page itself asks for.

      policy action(:read_document) do
        authorize_if {MishkaCmsBuilder.Resources.Checks.OpensEditor, argument: :source}
      end

  It answers for the permission alone. Whose document it is, the actor's own site or any site for a
  master, is the action's read of the document, as it is the editor page's.

  ## Options

    * `:argument` — the argument holding the section (`"page"`, `"layout"`, `"component"`).
      Required.
  """
  use Ash.Policy.SimpleCheck

  alias MishkaCmsCore.Runtime.Authoring.Section

  @impl true
  def describe(opts), do: "actor may open the builder its #{opts[:argument]} names"

  @impl true
  def match?(actor, %{subject: %Ash.ActionInput{arguments: arguments}}, opts),
    do: Section.allowed?(actor, Map.get(arguments, opts[:argument]))

  def match?(_actor, _context, _opts), do: false
end
