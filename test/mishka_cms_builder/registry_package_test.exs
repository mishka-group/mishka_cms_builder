# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.RegistryPackageTest do
  @moduledoc """
  The Studio's Install button as an action (`MishkaCmsBuilder.RegistryPackage`), the way the editor
  and an agent through `MishkaCmsBuilder.Plugins.AgentActions` run it: a site's admin installs a
  package on its own site and is refused another's, a user without the component area is refused, a
  master installs on any site through the tenant action, and only a master reaches every site
  through the twin. A package no kit ships is refused with a sentence.
  """
  use MishkaCmsCore.DataCase, async: false

  import MishkaCmsCore.Test.Factory

  alias MishkaCmsBuilder.Plugins.AgentActions
  alias MishkaCmsBuilder.RegistryPackage
  alias MishkaCmsCore.Agent.Actions

  require Ash.Query

  @moduletag :capture_log

  setup do
    site = create_site!()
    other = create_site!()

    %{
      site: site,
      other: other,
      admin: create_user_with_permissions!(["admin:dashboard:code"], site_id: site.id),
      nobody: create_user!(site_id: site.id),
      master: create_user_with_permissions!(["*"])
    }
  end

  defp install(action, input, actor, opts \\ []) do
    RegistryPackage
    |> Ash.ActionInput.for_action(action, input, Keyword.put(opts, :actor, actor))
    |> Ash.run_action()
  end

  defp installed_names(site_id) do
    MishkaCmsCore.Runtime.Component
    |> Ash.Query.for_read(:read_any, %{}, authorize?: false)
    |> Ash.Query.filter(site_id == ^site_id)
    |> MishkaCmsCore.EveryPage.read!()
    |> Enum.map(& &1.name)
  end

  test "is a tool, paired with its master twin, in the content group" do
    assert %{action: :install, master_action: :master_install, group: "content"} =
             AgentActions
             |> Actions.actions()
             |> Enum.find(&(&1.name == "builder:registry_package:install"))
  end

  describe "a site's admin" do
    test "installs a package with what it depends on, on its own site", ctx do
      assert {:ok, %{installed: installed}} =
               install(:install, %{package: "chelekom-card"}, ctx.admin, tenant: ctx.site.id)

      assert "chelekom-card" in installed
      assert "chelekom-icon" in installed
      assert "chelekom-card" in installed_names(ctx.site.id)
      assert installed_names(ctx.other.id) == []
    end

    test "is refused another site, and the master twin", ctx do
      assert {:error, _refused} =
               install(:install, %{package: "chelekom-card"}, ctx.admin, tenant: ctx.other.id)

      assert {:error, _refused} =
               install(:master_install, %{package: "chelekom-card"}, ctx.admin)

      assert installed_names(ctx.other.id) == []
      assert installed_names(ctx.site.id) == []
    end

    test "is told a package no kit ships is not there", ctx do
      assert {:error, %Ash.Error.Invalid{errors: [%{field: :package, message: message}]}} =
               install(:install, %{package: "chelekom-nonesuch"}, ctx.admin, tenant: ctx.site.id)

      assert message =~ "not in any kit"
    end
  end

  test "a user without the component area is refused", ctx do
    assert {:error, %Ash.Error.Forbidden{}} =
             install(:install, %{package: "chelekom-card"}, ctx.nobody, tenant: ctx.site.id)

    assert installed_names(ctx.site.id) == []
  end

  describe "a master" do
    test "installs on any site through the tenant action", ctx do
      assert {:ok, %{installed: installed}} =
               install(:install, %{package: "chelekom-card"}, ctx.master, tenant: ctx.other.id)

      assert "chelekom-card" in installed
      assert "chelekom-card" in installed_names(ctx.other.id)
      assert installed_names(ctx.site.id) == []
    end

    test "installs on one site through the twin, with its site_id", ctx do
      assert {:ok, %{installed: installed}} =
               install(
                 :master_install,
                 %{package: "chelekom-card", site_id: ctx.site.id},
                 ctx.master
               )

      assert "chelekom-card" in installed
      assert "chelekom-card" in installed_names(ctx.site.id)
    end

    test "is refused the twin with a tenant", ctx do
      assert {:error, _refused} =
               install(:master_install, %{package: "chelekom-card"}, ctx.master,
                 tenant: ctx.site.id
               )
    end
  end
end
