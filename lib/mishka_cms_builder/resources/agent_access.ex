# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.AgentAccess do
  @moduledoc """
  The switch a person turns on in the editor's Assistant tab so agents may work on one document:
  a page, a layout, an error page, a component, or the record of an editor kind
  (`MishkaCmsCore.Builder.Kind`, such as a workflow). A row is the switch on, for one site, and
  says who turned it on and when; no row is off, which is how every document starts.

  `MishkaCmsBuilder.AgentDocument` and `MishkaCmsBuilder.AgentKindDocument` ask it before every
  call (`MishkaCmsBuilder.Resources.Checks.AgentsOn`), so an agent with the editor's permission
  still works only where a person has said yes. The hub's own rules and the person's permissions
  still apply on top.

  A kind's record is `section: :kind` with the kind's key in `kind`; the functions below take it
  as `{:kind, key}`. Its `document_id` is the id the kind's address names, which need not be a
  UUID.

  ## Who may

  Turning it on or off takes the editor's own permission for the section, or the kind's
  `permissions` for a kind (`MishkaCmsBuilder.BuilderAccess`). A site user turns it on for its own
  site's documents and the shared ones (`:turn_on`); a master for any site's, the row stored on
  the document's site (`:master_turn_on`). A page, a layout, an error page or a component of
  another site is refused as it is for a review note
  (`MishkaCmsCore.Runtime.Resources.Validations.SameSiteReference`); a kind's record is the kind's
  to read, and the switch is turned from its editor, which the kind opened for that person.

  ## Realtime

  Each change is published on `"builder_agent_access:<document_id>"`, so every editor open on the
  document redraws its switch, and an agent's next call meets the new state at once: the check
  reads the row on every call.
  """
  use Ash.Resource,
    otp_app: :mishka_cms_builder,
    domain: MishkaCmsBuilder,
    data_layer: AshPostgres.DataLayer,
    notifiers: [Ash.Notifier.PubSub],
    authorizers: [Ash.Policy.Authorizer]

  use MishkaGervaz.Messages, backend: MishkaCmsCore.Gettext

  alias MishkaCmsCore.Runtime.Resources.Validations.SameSiteReference
  alias MishkaCmsCore.Runtime.Resources.Validations.TenantContext

  require Ash.Query

  @sections [:page, :layout, :error_page, :component, :kind]

  @documents %{
    page: MishkaCmsCore.Runtime.Page,
    layout: MishkaCmsCore.Runtime.Layout,
    error_page: MishkaCmsCore.Runtime.ErrorPage,
    component: MishkaCmsCore.Runtime.Component
  }

  postgres do
    table "builder_agent_access"
    repo Application.compile_env!(:mishka_cms_core, :repo)

    references do
      reference :site, on_delete: :delete
      reference :turned_on_by, on_delete: :delete
    end

    custom_indexes do
      index [:document_id]
    end
  end

  actions do
    read :read do
      primary? true
      pagination keyset?: true, required?: false
      description "Lists the documents of the site agents may work on, and who turned each one on"
    end

    create :turn_on do
      accept [:section, :kind, :document_id]
      upsert? true
      upsert_identity :one_per_document
      upsert_fields [:turned_on_by_id, :updated_at]

      validate {TenantContext, require_master: false}
      change &Ash.Changeset.force_change_attribute(&1, :site_id, &2.tenant)
      change set_attribute(:turned_on_by_id, actor(:id))

      validate {SameSiteReference,
                field: :document_id,
                resource: {:section, @documents},
                label: dgettext_noop("errors", "document"),
                shared?: true},
               where: [attribute_does_not_equal(:section, :kind)]

      description "Lets agents work on one of the site's documents"
    end

    create :master_turn_on do
      multitenancy :bypass
      accept [:section, :kind, :document_id, :site_id]
      upsert? true
      upsert_identity :one_per_document
      upsert_fields [:turned_on_by_id, :updated_at]

      validate {TenantContext, require_master: true}
      change set_attribute(:turned_on_by_id, actor(:id))

      validate {SameSiteReference,
                field: :document_id,
                resource: {:section, @documents},
                label: dgettext_noop("errors", "document"),
                shared?: true},
               where: [attribute_does_not_equal(:section, :kind)]

      description "Lets agents work on a document of any site (master users)"
    end

    destroy :turn_off do
      primary? true
      validate {TenantContext, require_master: false}
      description "Stops agents working on one of the site's documents"
    end

    destroy :master_turn_off do
      multitenancy :bypass
      validate {TenantContext, require_master: true}
      description "Stops agents working on a document of any site (master users)"
    end
  end

  policies do
    policy action_type([:create, :read, :destroy]) do
      authorize_if {MishkaCmsBuilder.BuilderAccess, field: :section, kind: :kind}
    end

    policy action_type([:read, :destroy]) do
      authorize_if actor_attribute_equals(:site_id, nil)
      authorize_if expr(is_nil(site_id) or site_id == ^actor(:site_id))
    end
  end

  pub_sub do
    module Application.compile_env!(:mishka_cms_core, :endpoint)
    prefix "builder_agent_access"

    publish :turn_on, [:document_id]
    publish :master_turn_on, [:document_id]
    publish :turn_off, [:document_id]
    publish :master_turn_off, [:document_id]
  end

  validations do
    validate present(:kind), where: [attribute_equals(:section, :kind)]
    validate absent(:kind), where: [attribute_does_not_equal(:section, :kind)]
  end

  multitenancy do
    strategy :attribute
    attribute :site_id
    global? true
  end

  attributes do
    uuid_primary_key :id

    attribute :section, :atom do
      allow_nil? false
      public? true
      constraints one_of: @sections
      description "Which editor the document opens in"
    end

    attribute :kind, :string do
      allow_nil? true
      public? true
      constraints max_length: 120, allow_empty?: false
      description "The editor kind's key, for a kind's record (section kind); nil otherwise"
    end

    attribute :document_id, :string do
      allow_nil? false
      public? true
      constraints max_length: 120, allow_empty?: false
      description "The page, layout, error page, component or kind's record agents may work on"
    end

    create_timestamp :inserted_at
    update_timestamp :updated_at
  end

  relationships do
    belongs_to :site, MishkaCmsCore.Runtime.Site do
      read_action :read_any
      allow_nil? true
      public? true
      description "The site the switch is for (nil for a shared component turned on by a master)"
    end

    belongs_to :turned_on_by, MishkaCmsCore.Accounts.User do
      read_action :related
      sortable? false
      allow_nil? false
      public? true
      domain MishkaCmsCore.Accounts
      description "The person who turned agents on"
    end
  end

  identities do
    identity :one_per_document, [:site_id, :section, :kind, :document_id], nils_distinct?: false
  end

  @doc "The topic every change of `document_id`'s switch is published on."
  @spec topic(String.t()) :: String.t()
  def topic(document_id), do: "builder_agent_access:#{document_id}"

  @typedoc "A builder section (`:page`, `\"error-page\"`...), or `{:kind, key}` for a kind's record."
  @type section :: atom() | String.t() | {:kind, String.t()}

  @doc """
  The switch of a document while it is on, `nil` while it is off: the row for `site_id`, or a
  shared one (no site). A call with no site, a master's with no tenant, finds the document's row
  whichever site it is for.

  Read as the system, one indexed read, because it answers an agent's call and the editor's
  switch, not a person's list.
  """
  @spec on(section(), String.t(), String.t() | nil) :: struct() | nil
  def on(section, document_id, site_id) when is_binary(document_id) do
    __MODULE__
    |> of_document(section, document_id)
    |> for_site(site_id)
    |> Ash.Query.sort(inserted_at: :asc)
    |> Ash.Query.limit(1)
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, access} -> access
      {:error, _reason} -> nil
    end
  end

  def on(_section, _document_id, _site_id), do: nil

  defp of_document(query, {:kind, key}, document_id),
    do: Ash.Query.filter(query, section == :kind and kind == ^key and document_id == ^document_id)

  defp of_document(query, section, document_id),
    do:
      Ash.Query.filter(
        query,
        section == ^section_atom(section) and document_id == ^document_id
      )

  defp for_site(query, nil), do: query

  defp for_site(query, site_id),
    do: Ash.Query.filter(query, is_nil(site_id) or site_id == ^site_id)

  @doc """
  Turns agents on for `record` of `section` as `actor`: a site user on its own site, a master on
  the record's (`record.site_id`, which may be `nil` for a shared one). `record` needs its `id`
  and `site_id`. Answers the row, or the action's error.
  """
  @spec turn_on(section(), map(), map()) :: {:ok, struct()} | {:error, term()}
  def turn_on(section, record, %{site_id: nil} = actor) do
    __MODULE__
    |> Ash.Changeset.for_create(
      :master_turn_on,
      section |> fields(record) |> Map.put(:site_id, record.site_id),
      actor: actor
    )
    |> Ash.create()
  end

  def turn_on(section, record, actor) do
    __MODULE__
    |> Ash.Changeset.for_create(:turn_on, fields(section, record),
      actor: actor,
      tenant: actor.site_id
    )
    |> Ash.create()
  end

  defp fields({:kind, key}, record), do: %{section: :kind, kind: key, document_id: record.id}
  defp fields(section, record), do: %{section: section_atom(section), document_id: record.id}

  @doc """
  Turns agents off for `record` of `section` as `actor`: every row `actor` may reach for it.
  Answers `:ok`, or the action's error.
  """
  @spec turn_off(section(), map(), map()) :: :ok | {:error, term()}
  def turn_off(section, record, %{site_id: nil} = actor),
    do: switched_off(section, record, actor, :master_turn_off, nil)

  def turn_off(section, record, actor),
    do: switched_off(section, record, actor, :turn_off, actor.site_id)

  defp switched_off(section, record, actor, action, tenant) do
    __MODULE__
    |> of_document(section, record.id)
    |> Ash.Query.set_tenant(tenant)
    |> Ash.bulk_destroy(action, %{},
      actor: actor,
      tenant: tenant,
      strategy: [:stream],
      notify?: true,
      return_errors?: true
    )
    |> case do
      %Ash.BulkResult{status: :success} -> :ok
      %Ash.BulkResult{errors: [error | _rest]} -> {:error, error}
      %Ash.BulkResult{} -> {:error, :not_turned_off}
    end
  end

  defp section_atom(section) when section in @sections, do: section

  defp section_atom(section),
    do: MishkaCmsCore.Runtime.Authoring.Section.to_atom!(section)
end
