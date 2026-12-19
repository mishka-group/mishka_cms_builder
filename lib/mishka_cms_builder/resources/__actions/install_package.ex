# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Resources.Actions.InstallPackage do
  @moduledoc """
  The body of `MishkaCmsBuilder.RegistryPackage`'s `:install` and `:master_install`.

  The site comes from the call: the tenant, or `site_id` on the master twin, `nil` for every site
  (`MishkaCmsCore.Runtime.Handlers.UiKitHandler.install_scope/2` decides which the actor may ask
  for). The install is `MishkaCmsBuilder.Marketplace.install/4`, as the actor. A package the adapter
  does not offer is an `Ash.Error.Action.InvalidArgument` on `:package` carrying the adapter's own
  sentence, and a scope the actor may not use one on `:site_id`.
  """
  use Ash.Resource.Actions.Implementation
  use Gettext, backend: MishkaCmsCore.Gettext

  alias Ash.Error.Action.InvalidArgument
  alias MishkaCmsBuilder.Marketplace
  alias MishkaCmsCore.Runtime.Handlers.UiKitHandler

  @impl true
  def run(input, _opts, context) do
    %{package: package} = input.arguments
    requested = context.tenant || Map.get(input.arguments, :site_id) || :global

    with {:ok, site_id} <- UiKitHandler.install_scope(context.actor, requested),
         {:ok, installed} <- Marketplace.install(:package, package, site_id, context.actor) do
      {:ok, Map.put_new(installed, :installed, [package])}
    else
      {:error, {:not_available, message}} ->
        {:error, InvalidArgument.exception(field: :package, message: message)}

      {:error, :forbidden} ->
        {:error, InvalidArgument.exception(field: :site_id, message: forbidden())}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp forbidden, do: dgettext("errors", "You cannot install for that site.")
end
