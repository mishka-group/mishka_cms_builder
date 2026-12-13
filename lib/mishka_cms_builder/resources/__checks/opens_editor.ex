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

  For an editor kind (`MishkaCmsCore.Builder.Kind`), `kind:` names the argument holding the kind's
  key, and the check is the kind's own: `MishkaCmsCore.Builder.Kind.allowed?/2`, the check its
  editor page asks. A key no kind has is refused.

      authorize_if {MishkaCmsBuilder.Resources.Checks.OpensEditor, kind: :kind}

  ## Options

    * `:argument` — the argument holding the section (`"page"`, `"layout"`, `"component"`).
      Required unless `:kind` is given.
    * `:kind` — the argument holding an editor kind's key.
  """
  use Ash.Policy.SimpleCheck

  alias MishkaCmsCore.Builder.Kind
  alias MishkaCmsCore.Runtime.Authoring.Section

  @impl true
  def describe(opts), do: "actor may open the builder its #{opts[:argument] || opts[:kind]} names"

  @impl true
  def match?(actor, %{subject: %Ash.ActionInput{arguments: arguments}}, opts) do
    case opts[:kind] do
      nil -> Section.allowed?(actor, Map.get(arguments, opts[:argument]))
      kind -> opens_kind?(actor, Map.get(arguments, kind))
    end
  end

  def match?(_actor, _context, _opts), do: false

  defp opens_kind?(actor, key) when is_binary(key) do
    case Kind.fetch(key) do
      {:ok, kind} -> Kind.allowed?(kind, actor)
      :error -> false
    end
  end

  defp opens_kind?(_actor, _key), do: false
end
