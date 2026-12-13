# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.BuilderAccess do
  @moduledoc """
  A policy check: the actor may open the builder the row's own section names — its runtime area or
  `admin:dashboard:code` (`MishkaCmsCore.Runtime.Authoring.Section.permissions/1`).

  Snippets, review notes and builder history each carry the section they were written in, so the
  names they need are read off the row:

      policies do
        policy action_type([:create, :read, :update, :destroy]) do
          authorize_if {MishkaCmsBuilder.BuilderAccess, field: :section}
        end
      end

  A create is decided by the section it writes; a read, update or destroy reaches the rows whose
  section the actor holds. The site scope of `MishkaCmsCore.Accounts.Checks.AccessPermissions`
  applies: a site user holds nothing under another site's tenant.

  A row about an editor kind's record (`MishkaCmsCore.Builder.Kind`) has the section `:kind` and
  the kind's key in the attribute `:kind` names: it is reached by whom the kind lets open its
  editor, any of its `permissions` (any admin when it lists none), as
  `MishkaCmsCore.Builder.Kind.allowed?/2` decides it.

  ## Options

    * `:field` — the attribute holding the section (`:page`, `:layout`, `:component`,
      `:error_page`, `:kind`). Required.
    * `:kind` — the attribute holding a kind's key on a `:kind` row. Without it no `:kind` row is
      reached.
  """
  use Ash.Policy.FilterCheck

  alias MishkaCmsCore.Accounts.Checks.AccessPermissions
  alias MishkaCmsCore.Builder.Kind
  alias MishkaCmsCore.Builder.Kind.Info
  alias MishkaCmsCore.Runtime.Authoring.Section

  @impl true
  def describe(opts), do: "actor may open the builder its #{opts[:field]} names"

  @impl true
  def filter(actor, %{subject: %Ash.Changeset{action_type: :create} = changeset} = context, opts) do
    case {Ash.Changeset.get_attribute(changeset, opts[:field]), opts[:kind]} do
      {:kind, nil} -> false
      {:kind, kind} -> Ash.Changeset.get_attribute(changeset, kind) in kinds(actor, context)
      {section, _kind} -> section in sections(actor, context)
    end
  end

  def filter(actor, context, opts) do
    field = Ash.Expr.ref(opts[:field])
    sections = sections(actor, context)

    case opts[:kind] do
      nil ->
        expr(^field in ^sections)

      kind ->
        kind = Ash.Expr.ref(kind)
        kinds = kinds(actor, context)
        expr(^field in ^sections or (^field == :kind and ^kind in ^kinds))
    end
  end

  @doc "The sections whose builder `actor` may open, as the atoms the builder's rows store."
  @spec sections(map() | nil, map()) :: [atom()]
  def sections(nil, _context), do: []

  def sections(actor, context) do
    actor = AccessPermissions.with_permissions(actor)

    Enum.filter(Section.atoms(), fn section ->
      AccessPermissions.match?(actor, context, permissions: Section.permissions(section))
    end)
  end

  @doc "The keys of the editor kinds whose editor `actor` may open, as a `:kind` row stores them."
  @spec kinds(map() | nil, map()) :: [String.t()]
  def kinds(nil, _context), do: []

  def kinds(actor, context) do
    actor = AccessPermissions.with_permissions(actor)

    for kind <- Kind.all(),
        opens?(actor, context, Info.editor_permissions!(kind)),
        do: Info.editor_key!(kind)
  end

  defp opens?(_actor, _context, []), do: true

  defp opens?(actor, context, permissions),
    do: AccessPermissions.match?(actor, context, permissions: permissions)
end
