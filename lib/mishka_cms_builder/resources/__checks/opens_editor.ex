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
  editor page asks. A key no kind has is refused, and `kind_refusal/2` says so with the keys the
  actor may name.

      policy action(:read_kind) do
        error_message &MishkaCmsBuilder.Resources.Checks.OpensEditor.kind_refusal/2
        authorize_if {MishkaCmsBuilder.Resources.Checks.OpensEditor, kind: :kind}
      end

  ## Options

    * `:argument` — the argument holding the section (`"page"`, `"layout"`, `"component"`).
      Required unless `:kind` is given.
    * `:kind` — the argument holding an editor kind's key.
  """
  use Ash.Policy.SimpleCheck
  use Gettext, backend: MishkaCmsCore.Gettext

  alias Ash.Error.Action.InvalidArgument
  alias MishkaCmsCore.Builder.Kind
  alias MishkaCmsCore.Builder.Kind.Info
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

  @doc """
  What a caller refused by `kind:` reads: for a key no kind has, an error on the argument that names
  the kinds the actor may open; for a kind of theirs to ask for, that they may not open its editor.
  """
  @spec kind_refusal(Ash.ActionInput.t(), Ash.Policy.Policy.error_message_context()) ::
          String.t() | Exception.t()
  def kind_refusal(%{arguments: %{kind: key}}, %{actor: actor}) do
    kinds = Kind.all()

    case Enum.any?(kinds, &(Info.editor_key!(&1) == key)) do
      true ->
        gettext("You may not open the editor of {$key}.", key: key)

      false ->
        InvalidArgument.exception(field: :kind, message: unknown(kinds, actor, key), value: key)
    end
  end

  defp unknown(kinds, actor, key) do
    case for(kind <- kinds, Kind.allowed?(kind, actor), do: Info.editor_key!(kind)) do
      [] ->
        gettext("No editor kind is called {$key}.", key: key)

      keys ->
        gettext("No editor kind is called {$key}. Name one of: {$keys}.",
          key: key,
          keys: Enum.join(keys, ", ")
        )
    end
  end
end
