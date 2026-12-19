# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.RegistryPackage do
  @moduledoc """
  The Studio's package registry as an Ash action: the Install button of a package, for a person in
  the editor and for an agent in the hub.

  No table of its own. A package is what the configured marketplace adapter offers
  (`MishkaCmsBuilder.Marketplace`; by default one kit component the site has not installed), and
  installing one runs `MishkaCmsBuilder.Marketplace.install/4`, which for a kit component installs
  it with its dependency closure, writing every component as the actor through the runtime
  component actions, so their policies and history stay the components'.

  | Action | Master twin | Answers |
  |---|---|---|
  | `:install` | | `%{installed: [names]}`: the package and what it depends on |
  | | `:master_install` | the same, for one site (`site_id`) or, with none, for every site |

  ## Who may

  The actor writes components: `admin:dashboard:runtime:component`, `admin:dashboard:code` or
  `admin:api:runtime:component`. A site's user installs on its own site only; a master installs on
  any site, or on every site at once through the twin (`MishkaCmsCore.Runtime.Handlers.UiKitHandler.install_scope/2`).
  A package no adapter offers is refused on `:package` with a sentence.
  """
  use Ash.Resource,
    otp_app: :mishka_cms_builder,
    domain: MishkaCmsBuilder,
    authorizers: [Ash.Policy.Authorizer]

  alias MishkaCmsBuilder.Resources.Actions.InstallPackage
  alias MishkaCmsCore.Accounts.Checks.AccessPermissions
  alias MishkaCmsCore.Runtime.Resources.Validations.TenantContext

  @writers [
    "admin:dashboard:runtime:component",
    "admin:dashboard:code",
    "admin:api:runtime:component"
  ]

  actions do
    action :install, :map do
      description "Installs a package of the Studio's registry on the site, with the components it depends on: a kit component this site has not installed, named as the registry lists it. Answers the names installed"
      argument :package, :string, allow_nil?: false, constraints: [min_length: 1, max_length: 200]
      validate {TenantContext, require_master: false}
      run InstallPackage
    end

    action :master_install, :map do
      description "Installs a package of the Studio's registry on one site (site_id), or on every site when there is none, with the components it depends on (master only)"
      argument :site_id, :uuid
      argument :package, :string, allow_nil?: false, constraints: [min_length: 1, max_length: 200]
      validate {TenantContext, require_master: true}
      run InstallPackage
    end
  end

  policies do
    policy always() do
      access_type :strict
      authorize_if {AccessPermissions, permissions: @writers}
    end

    policy action(:master_install) do
      authorize_if actor_attribute_equals(:site_id, nil)
    end
  end

  multitenancy do
    strategy :context
    global? true
  end
end
