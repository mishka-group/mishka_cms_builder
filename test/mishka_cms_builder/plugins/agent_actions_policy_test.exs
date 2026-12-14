# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Plugins.AgentActionsPolicyTest do
  @moduledoc """
  The editor's derived actions run as a reader of `"agent:actions"` runs them: a site user runs the
  map's `action` under its own site, a master the `master_action` twin, or the `action` with the
  site as its tenant when there is no twin. A site admin acts on its own site and is refused on
  another site's rows, a person without the permission is refused, and a master acts on any site.

  `async: false` — a snippet every site can insert is visible to every site.
  """
  use MishkaCmsCore.DataCase, async: false

  import MishkaCmsCore.Test.Factory

  alias MishkaCmsBuilder.{AgentAccess, SeoSettings, Snippet}
  alias MishkaCmsBuilder.Plugins.AgentActions
  alias MishkaCmsCore.Agent.Actions

  @moduletag :capture_log

  @heex "<section><h2>Hi</h2></section>"

  @agent %{shared: %{hub: %{client_name: "Claude Code"}}}

  setup do
    site = create_site!()
    other = create_site!()
    admin = create_user_with_permissions!(["admin:dashboard:runtime:page"], site_id: site.id)

    %{
      site: site,
      other: other,
      admin: admin,
      stranger: create_user_with_permissions!(["admin:dashboard:blog:post"], site_id: site.id),
      nobody: create_user!(site_id: site.id),
      master: create_user_with_permissions!(["*"]),
      page: create_page!(site_id: site.id),
      other_page: create_page!(site_id: other.id)
    }
  end

  defp map!(name), do: Enum.find(Actions.actions(AgentActions), &(&1.name == name))

  defp acting(%{master_action: master} = _map, %{site_id: nil}, _site) when not is_nil(master),
    do: {master, nil}

  defp acting(map, _actor, site), do: {map.action, site && site.id}

  defp create(name, input, actor, site) do
    map = map!(name)
    {action, tenant} = acting(map, actor, site)

    map.resource
    |> Ash.Changeset.for_create(action, master_input(input, action, site),
      actor: actor,
      tenant: tenant
    )
    |> Ash.create()
  end

  defp read(name, args, actor, site) do
    map = map!(name)
    {action, tenant} = acting(map, actor, site)

    map.resource
    |> Ash.Query.for_read(action, args, actor: actor, tenant: tenant)
    |> Ash.read(paged(map.resource, action))
    |> rows()
  end

  defp paged(resource, action) do
    case Ash.Resource.Info.action(resource, action) do
      %{pagination: false} -> []
      _paginated -> [page: [limit: 100]]
    end
  end

  defp destroy(name, record, actor, site) do
    map = map!(name)
    {action, tenant} = acting(map, actor, site)

    record
    |> Ash.Changeset.for_destroy(action, %{}, actor: actor, tenant: tenant)
    |> Ash.destroy()
  end

  defp master_input(input, action, site) do
    case Atom.to_string(action) do
      "master_" <> _stem -> Map.put(input, :site_id, site.id)
      _tenant_action -> input
    end
  end

  defp snippet!(site, name) do
    Snippet
    |> Ash.Changeset.for_create(:create, %{name: name, source: @heex, section: :page},
      tenant: site.id,
      authorize?: false
    )
    |> Ash.create!()
  end

  defp forbidden?({:error, %Ash.Error.Forbidden{}}), do: true
  defp forbidden?(_result), do: false

  defp rows({:ok, %{results: results}}), do: {:ok, results}
  defp rows(result), do: result

  defp nothing?(result), do: forbidden?(result) or result == {:ok, []}

  describe "builder:snippet:create" do
    test "a site admin saves one on its own site", %{admin: admin, site: site} do
      assert {:ok, snippet} =
               create(
                 "builder:snippet:create",
                 %{name: "Hero", source: @heex, section: :page},
                 admin,
                 site
               )

      assert snippet.site_id == site.id
    end

    test "a site admin is refused another site, and a stranger and nobody every site", ctx do
      input = %{name: "Hero", source: @heex, section: :page}

      assert forbidden?(create("builder:snippet:create", input, ctx.admin, ctx.other))
      assert forbidden?(create("builder:snippet:create", input, ctx.stranger, ctx.site))
      assert forbidden?(create("builder:snippet:create", input, ctx.nobody, ctx.site))
    end

    test "a master saves one on any site through the master twin", %{master: master, other: other} do
      assert {:ok, snippet} =
               create(
                 "builder:snippet:create",
                 %{name: "Hero", source: @heex, section: :page},
                 master,
                 other
               )

      assert snippet.site_id == other.id
    end

    test "a master's is held to the same template rules", %{master: master, other: other} do
      assert {:error, %Ash.Error.Invalid{}} =
               create(
                 "builder:snippet:create",
                 %{name: "Hero", source: "<p><div>x</div></p>", section: :page},
                 master,
                 other
               )
    end
  end

  describe "builder:snippet:read and :destroy" do
    test "a site admin reads and deletes its own site's, never another site's", ctx do
      mine = snippet!(ctx.site, "Mine")
      theirs = snippet!(ctx.other, "Theirs")

      assert {:ok, rows} = read("builder:snippet:read", %{}, ctx.admin, ctx.site)
      ids = Enum.map(rows, & &1.id)
      assert mine.id in ids
      refute theirs.id in ids

      assert nothing?(read("builder:snippet:read", %{}, ctx.admin, ctx.other))
      assert {:error, _refused} = destroy("builder:snippet:destroy", theirs, ctx.admin, ctx.site)
      assert Ash.get!(Snippet, theirs.id, authorize?: false, tenant: ctx.other.id)

      assert :ok = destroy("builder:snippet:destroy", mine, ctx.admin, ctx.site)
    end

    test "nobody reads none, and a master reads every site's", ctx do
      mine = snippet!(ctx.site, "Mine")
      theirs = snippet!(ctx.other, "Theirs")

      assert {:ok, []} = read("builder:snippet:read", %{}, ctx.nobody, ctx.site)

      assert {:ok, rows} = read("builder:snippet:read", %{}, ctx.master, ctx.site)
      ids = Enum.map(rows, & &1.id)
      assert mine.id in ids
      assert theirs.id in ids
    end
  end

  describe "builder:agent_access" do
    test "a site admin turns agents on for its own page, never another site's", ctx do
      input = %{section: :page, document_id: ctx.page.id}

      assert {:ok, access} = create("builder:agent_access:turn_on", input, ctx.admin, ctx.site)
      assert access.site_id == ctx.site.id
      assert access.turned_on_by_id == ctx.admin.id

      assert {:error, _refused} =
               create(
                 "builder:agent_access:turn_on",
                 %{section: :page, document_id: ctx.other_page.id},
                 ctx.admin,
                 ctx.site
               )

      assert forbidden?(create("builder:agent_access:turn_on", input, ctx.admin, ctx.other))
      assert forbidden?(create("builder:agent_access:turn_on", input, ctx.stranger, ctx.site))
      assert forbidden?(create("builder:agent_access:turn_on", input, ctx.nobody, ctx.site))
    end

    test "a master turns agents on for any site's page through the master twin", ctx do
      assert {:ok, access} =
               create(
                 "builder:agent_access:turn_on",
                 %{section: :page, document_id: ctx.other_page.id},
                 ctx.master,
                 ctx.other
               )

      assert access.site_id == ctx.other.id
    end

    test "a site admin reads its own site's switches, a master every site's", ctx do
      {:ok, mine} = AgentAccess.turn_on(:page, ctx.page, ctx.admin)
      {:ok, theirs} = AgentAccess.turn_on(:page, ctx.other_page, ctx.master)

      assert {:ok, rows} = read("builder:agent_access:read", %{}, ctx.admin, ctx.site)
      assert Enum.map(rows, & &1.id) == [mine.id]

      assert nothing?(read("builder:agent_access:read", %{}, ctx.admin, ctx.other))
      assert {:ok, []} = read("builder:agent_access:read", %{}, ctx.nobody, ctx.site)

      assert {:ok, rows} = read("builder:agent_access:read", %{}, ctx.master, nil)
      ids = Enum.map(rows, & &1.id)
      assert mine.id in ids
      assert theirs.id in ids
    end
  end

  describe "builder:design_token:read" do
    setup %{site: site, other: other} do
      sheet!(site, "--brand-mine")
      sheet!(other, "--brand-theirs")
      :ok
    end

    defp sheet!(site, token) do
      MishkaCmsCore.Runtime.Stylesheet
      |> Ash.Changeset.for_create(
        :master_create,
        %{
          name: "agent-theme-#{System.unique_integer([:positive])}",
          kind: :theme,
          content: ":root { #{token}: #123456; }",
          site_id: site.id,
          active: true
        },
        authorize?: false
      )
      |> Ash.create!()
    end

    defp keys({:ok, rows}), do: Enum.map(rows, & &1.key)

    test "a site admin reads its own site's tokens, and nothing of another site's", ctx do
      mine = keys(read("builder:design_token:read", %{}, ctx.admin, ctx.site))
      assert "brand-mine" in mine
      refute "brand-theirs" in mine

      assert nothing?(read("builder:design_token:read", %{}, ctx.admin, ctx.other))
    end

    test "a master reads any site's, and nobody reads none", ctx do
      theirs = keys(read("builder:design_token:read", %{}, ctx.master, ctx.other))
      assert "brand-theirs" in theirs
      refute "brand-mine" in theirs

      assert nothing?(read("builder:design_token:read", %{}, ctx.nobody, ctx.site))
    end
  end

  # A PAGE'S SEO IS THE PAGE'S, so an agent writes it only where a person turned agents on for that
  # page, as for its markup. A layout's reaches every page drawn in it and keeps the `:ask` rule.
  describe "builder:seo_settings:update" do
    defp seo_update(id, input, actor, site, context) do
      with {:ok, seo} <- Ash.get(SeoSettings, id, actor: actor, tenant: site.id) do
        seo
        |> Ash.Changeset.for_update(:update, input,
          actor: actor,
          tenant: site.id,
          context: context
        )
        |> Ash.update()
      end
    end

    test "an agent writes a page's SEO only while agents are on for the page", ctx do
      id = "page:" <> ctx.page.id

      assert {:error, %Ash.Error.Invalid{} = error} =
               seo_update(id, %{description: "By an agent"}, ctx.admin, ctx.site, @agent)

      assert Exception.message(error) =~ "Agents are off for this page"

      assert Ash.get!(MishkaCmsCore.Runtime.Page, ctx.page.id,
               action: :master_get,
               authorize?: false
             ).description != "By an agent"

      {:ok, _on} = AgentAccess.turn_on(:page, ctx.page, ctx.admin)

      assert {:ok, %SeoSettings{}} =
               seo_update(id, %{description: "By an agent"}, ctx.admin, ctx.site, @agent)

      assert Ash.get!(MishkaCmsCore.Runtime.Page, ctx.page.id,
               action: :master_get,
               authorize?: false
             ).description == "By an agent"
    end

    test "a person writes a page's SEO with agents off", ctx do
      assert {:ok, %SeoSettings{}} =
               seo_update(
                 "page:" <> ctx.page.id,
                 %{description: "Mine"},
                 ctx.admin,
                 ctx.site,
                 %{}
               )
    end

    test "a head tag that could run a script is refused, a person's or an agent's", ctx do
      layout = create_layout!(site_id: ctx.site.id)

      refresh = %{
        "tag" => "meta",
        "attrs" => %{"http-equiv" => "refresh"},
        "content" => "0;url=/x"
      }

      for {id, context} <- [{"page:" <> ctx.page.id, %{}}, {"layout:" <> layout.id, @agent}] do
        assert {:error, %Ash.Error.Invalid{errors: [%{field: :tags, message: message}]}} =
                 seo_update(id, %{tags: [refresh]}, ctx.master, ctx.site, context)

        assert message =~ ~s|<meta http-equiv="refresh"> cannot be a head tag|
      end

      assert Ash.get!(MishkaCmsCore.Runtime.Layout, layout.id, authorize?: false).seo_tags ==
               layout.seo_tags
    end

    test "an agent writes a layout's SEO with no page switch; the hub asks first", ctx do
      layout = create_layout!(site_id: ctx.site.id)

      assert {:ok, %SeoSettings{}} =
               seo_update("layout:" <> layout.id, %{tags: []}, ctx.master, ctx.site, @agent)

      assert map!("builder:seo_settings:update").rule == :ask
    end
  end

  # WHAT THE HUB HANDS AN AGENT IS JSON: each row's public attributes, encoded with `JSON.encode!/1`.
  # Every declared read is run here with a row to answer, and its answer is encoded.
  describe "every declared read's answer" do
    defp answer(rows) when is_list(rows), do: Enum.map(rows, &answer/1)

    defp answer(%resource{} = row) do
      fields =
        for %{sensitive?: false} = field <- Ash.Resource.Info.public_attributes(resource),
            do: field.name

      Map.take(row, fields)
    end

    defp reads, do: for(%{type: :read} = map <- Actions.actions(AgentActions), do: map.name)

    defp read_args("builder:snippet:for_editor", ctx),
      do: %{site_id: ctx.site.id, section: :page, document_id: ctx.page.id}

    defp read_args("builder:page_comment:for_editor", ctx),
      do: %{site_id: ctx.site.id, section: :page, document_id: ctx.page.id}

    defp read_args("builder:history_event:for_anchor", ctx),
      do: %{source_type: :page, source_id: ctx.page.id}

    defp read_args(_name, _ctx), do: %{}

    defp answered("builder:seo_settings:read", ctx) do
      for id <- ["page:" <> ctx.page.id, "layout:" <> ctx.layout.id] do
        {:ok, seo} = Ash.get(SeoSettings, id, actor: ctx.master, tenant: ctx.site.id)
        seo
      end
    end

    defp answered(name, ctx) do
      {:ok, rows} = read(name, read_args(name, ctx), ctx.master, ctx.site)
      rows
    end

    setup ctx do
      snippet!(ctx.site, "Hero")
      sheet!(ctx.site, "--brand-encoded")
      {:ok, _on} = AgentAccess.turn_on(:page, ctx.page, ctx.admin)
      MishkaCmsBuilder.LiveCase.record_assistant_change(ctx.page, ctx.admin, "Added a hero")

      MishkaCmsBuilder.PageComment
      |> Ash.Changeset.for_create(
        :create,
        %{body: "Check this", type: :bug, section: :page, document_id: ctx.page.id},
        tenant: ctx.site.id,
        actor: ctx.admin,
        authorize?: false
      )
      |> Ash.create!()

      %{layout: create_layout!(site_id: ctx.site.id)}
    end

    test "encodes as JSON, each read answering a row", ctx do
      for name <- reads() do
        rows = answered(name, ctx)
        assert rows != [], name
        assert is_binary(JSON.encode!(answer(rows))), name
      end
    end

    test "an SEO update answers what encodes too", ctx do
      {:ok, _on} = AgentAccess.turn_on(:page, ctx.page, ctx.admin)

      {:ok, seo} =
        Ash.get(SeoSettings, "page:" <> ctx.page.id, actor: ctx.admin, tenant: ctx.site.id)

      {:ok, saved} =
        seo
        |> Ash.Changeset.for_update(:update, %{description: "Encoded"},
          actor: ctx.admin,
          tenant: ctx.site.id,
          context: @agent
        )
        |> Ash.update()

      assert %{"description" => "Encoded"} = saved |> answer() |> JSON.encode!() |> JSON.decode!()
    end
  end
end
