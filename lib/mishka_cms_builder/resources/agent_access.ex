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

  ## An archived document, and one deleted for good

  An archived document keeps its switch, since it may come back. One deleted for good loses it
  (`forget/2`, from `MishkaCmsBuilder.Plugins.CloseToAgents`); the package of a kind calls it for the
  records it deletes.

  ## Realtime

  Each change is published on `"builder_agent_access:<document_id>"`, so every editor open on the
  document redraws its switch, and an agent's next call meets the new state at once: the check
  reads the row on every call. It is published again on `"builder_agent_access:created"` and
  `"builder_agent_access:destroyed"`, and the same with the site between
  (`"builder_agent_access:<site_id>:created"`), so the list of every switch
  (`MishkaCmsBuilderWeb.Live.OpenToAgents`, this resource's gervaz table) follows them as they move,
  wherever they are turned.

  ## The list of switches

  `:listed` reads the switches the reader may reach, newest first, a page at a time: a site user
  its own site's and the shared ones a master turned on for a shared component, a master every
  site's. `:document` names each row's document (`MishkaCmsBuilder.OpenToAgents.name_all/2`), one
  read per section on the page. The table turns one off through `:turn_off` or `:master_turn_off`,
  and its form turns one on through `:turn_on` or `:master_turn_on`: the same actions, and so the
  same policy, as the editor's switch.
  """
  use Ash.Resource,
    otp_app: :mishka_cms_builder,
    domain: MishkaCmsBuilder,
    data_layer: AshPostgres.DataLayer,
    extensions: [MishkaGervaz.Resource],
    notifiers: [Ash.Notifier.PubSub],
    authorizers: [Ash.Policy.Authorizer]

  use MishkaGervaz.Messages, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.OpenToAgents
  alias MishkaCmsBuilderWeb.Live.OpenToAgents, as: OpenToAgentsLive
  alias MishkaCmsCore.Runtime.Resources.Validations.SameSiteReference
  alias MishkaCmsBuilder.Resources.Validations.KindRecordReachable
  alias MishkaCmsCore.Runtime.Resources.Validations.TenantContext

  require Ash.Query
  require Logger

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

  mishka_gervaz do
    table do
      identity do
        name :open_to_agents
        route "/admin/dashboard/runtime/builder"
        stream_name :open_to_agents
      end

      source do
        actions do
          read :listed
          get :get_listed
          destroy {:master_turn_off, :turn_off}
        end

        preload do
          always [:site, :turned_on_by, :document]
        end
      end

      columns do
        default_sort [{:inserted_at, :desc}]

        column :what do
          static true
          requires [:section, :kind, :document]
          label fn -> dgettext("mishka_gervaz", "Kind") end
          position :first
          render fn record -> OpenToAgentsLive.kind_cell(%{record: record}) end
        end

        column :document_name do
          static true
          requires [:document_id, :document]
          label fn -> dgettext("mishka_gervaz", "Name") end

          ui do
            width "minmax(220px,2fr)"
          end

          render fn record -> OpenToAgentsLive.name_cell(%{record: record}) end
        end

        column :site_info do
          static true
          requires [:site_id, :site]
          label fn -> dgettext("mishka_gervaz", "Site") end
          visible fn state -> state.master_user? end
          render fn record -> OpenToAgentsLive.site_cell(%{record: record}) end
        end

        column :turned_on do
          static true
          requires [:id, :turned_on_by_id, :turned_on_by, :inserted_at]
          label fn -> dgettext("mishka_gervaz", "Turned on") end
          sortable true
          sort_field [:inserted_at]

          render fn record, state ->
            OpenToAgentsLive.by_cell(%{record: record, viewer: state.current_user})
          end
        end
      end

      filters do
        filter :search, :text do
          virtual true
          apply fn query, value, context -> OpenToAgents.searched(query, value, context) end

          ui do
            label fn -> dgettext("mishka_gervaz", "Search by title or name") end
          end
        end

        filter :target, :select do
          virtual true
          options fn state -> OpenToAgents.target_options(state.current_user) end
          apply fn query, value, _context -> OpenToAgents.of_target(query, value) end

          ui do
            prompt dgettext_noop("mishka_gervaz", "Every kind")
            label fn -> dgettext("mishka_gervaz", "Kind") end
          end
        end
      end

      row_actions do
        action :open do
          type :link
          path fn record -> OpenToAgentsLive.editor_path(record) end
          visible fn record, _state -> is_binary(OpenToAgentsLive.editor_path(record)) end

          ui do
            label fn -> dgettext("mishka_gervaz", "Open in its editor") end
            icon "hero-arrow-top-right-on-square"
          end
        end

        action :turn_off do
          type :destroy

          confirm fn _record ->
            dgettext("mishka_gervaz", "Turn agents off for this document?")
          end

          visible fn record, state -> OpenToAgents.switchable?(record, state.current_user) end

          ui do
            label fn -> dgettext("mishka_gervaz", "Turn off") end
            icon "hero-power"
          end
        end
      end

      pagination do
        page_size 20
      end

      realtime do
        prefix "builder_agent_access"

        visible fn record, user ->
          is_nil(user.site_id) or is_nil(record.site_id) or record.site_id == user.site_id
        end
      end

      url_sync do
        enabled false
      end

      empty_state message: dgettext_noop("mishka_gervaz", "No document is open to agents"),
                  filtered_message:
                    dgettext_noop("mishka_gervaz", "No document open to agents matches"),
                  icon: "hero-sparkles"
    end

    form do
      identity do
        name :open_to_agents_form
        route "/admin/dashboard/runtime/builder"
      end

      source do
        actions do
          create {:master_turn_on, :turn_on}
        end

        access :update, false
      end

      fields do
        field :target, :select do
          virtual true
          required true
          options fn state -> OpenToAgents.target_options(state.current_user) end

          ui do
            label fn -> dgettext("mishka_gervaz", "Kind") end
            placeholder fn -> dgettext("mishka_gervaz", "Pick a kind") end
          end
        end

        field :document_id, :select do
          required true
          readonly fn state -> not OpenToAgents.kind_picked?(state) end
          mode :search
          page_size 15
          options fn state -> OpenToAgents.candidate_options(state) end

          ui do
            label fn -> dgettext("mishka_gervaz", "Document") end
            placeholder fn -> dgettext("mishka_gervaz", "Search by title or name") end
            description fn state -> OpenToAgents.pick_help(state) end
            no_match_text fn -> dgettext("mishka_gervaz", "No document matches") end

            empty_text fn ->
              dgettext("mishka_gervaz", "No document of this kind is left to open")
            end
          end
        end
      end

      hooks do
        before_save fn params, state -> OpenToAgents.form_params(params, state) end

        js do
          after_save fn _id -> OpenToAgentsLive.saved() end
        end
      end
    end
  end

  actions do
    read :read do
      primary? true
      pagination keyset?: true, required?: false
      description "Lists the documents of the site agents may work on, and who turned each one on"
    end

    read :listed do
      multitenancy :bypass

      pagination offset?: true,
                 countable: true,
                 default_limit: 20,
                 max_page_size: 100,
                 required?: false

      description "Lists the documents open to agents the person may reach, a page at a time: their site's and the shared ones"
    end

    read :get_listed do
      get? true
      multitenancy :bypass
      description "Reads one document open to agents the person may reach"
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

      validate KindRecordReachable, where: [attribute_equals(:section, :kind)]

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

      validate KindRecordReachable, where: [attribute_equals(:section, :kind)]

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

    publish :turn_on, [[nil, :site_id], "created"]
    publish :master_turn_on, [[nil, :site_id], "created"]
    publish :turn_off, [[nil, :site_id], "destroyed"]
    publish :master_turn_off, [[nil, :site_id], "destroyed"]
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

  calculations do
    calculate :document,
              :map,
              fn switches, context -> OpenToAgents.name_all(switches, context.actor) end do
      load [:section, :kind, :document_id]

      description "The document's name and, for a kind's record, its editor's address, and whether it is archived; nil once it is gone"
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

  @doc """
  Turns agents off for the document `document_id` of `section` on every site, as the system: it was
  deleted for good. Always `:ok`, since the delete is done; a failure is logged, and leaves a row the list
  still turns off.
  """
  @spec forget(section(), String.t()) :: :ok
  def forget(section, document_id) when is_binary(document_id) do
    __MODULE__
    |> of_document(section, document_id)
    |> Ash.bulk_destroy(:master_turn_off, %{},
      authorize?: false,
      strategy: [:stream],
      notify?: true,
      return_errors?: true
    )
    |> case do
      %Ash.BulkResult{status: :success} ->
        :ok

      %Ash.BulkResult{errors: errors} ->
        Logger.warning(
          "[AgentAccess] agents were not turned off for the deleted document #{document_id}: " <>
            inspect(errors)
        )
    end
  end

  defp section_atom(section) when section in @sections, do: section

  defp section_atom(section),
    do: MishkaCmsCore.Runtime.Authoring.Section.to_atom!(section)
end
