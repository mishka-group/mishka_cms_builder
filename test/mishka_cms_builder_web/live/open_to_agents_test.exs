# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.OpenToAgentsTest.Harness do
  @moduledoc "A page that holds only Open to agents, as the MCP hub draws it, for the user its session names."
  use Phoenix.LiveView

  alias MishkaCmsCore.Accounts.Checks.AccessPermissions

  @impl true
  def mount(_params, %{"user_id" => id}, socket) do
    user =
      MishkaCmsCore.Accounts.User
      |> Ash.get!(id, authorize?: false)
      |> AccessPermissions.with_permissions()

    new_socket =
      socket
      |> assign(:current_user, user)
      |> MishkaGervaz.Table.Realtime.attach(halt: false)

    {:ok, new_socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.live_component
      module={MishkaCmsBuilderWeb.Live.OpenToAgents}
      id="hub-part-builder-open_to_agents"
      part={nil}
      record={nil}
      context={%{actor: @current_user}}
    />
    """
  end

  @impl true
  def handle_info(_message, socket), do: {:noreply, socket}
end

defmodule MishkaCmsBuilderWeb.Live.OpenToAgentsTest.KindDocuments do
  @moduledoc "Answers `builder:agent:documents` for `test.agent`: one shared record per id, named after it and archived when the id starts with `old-`, but none for an id that starts with `hidden-`."
  use MishkaInstaller.Event.Hook, event: "builder:agent:documents"

  @impl true
  def call(%{kind: "test.agent", ids: ids, documents: documents} = payload) do
    named =
      for id <- ids || [],
          not String.starts_with?(id, "hidden-"),
          do: %{
            id: id,
            name: "Flow " <> id,
            site_id: nil,
            path: "/flows/#{id}/edit",
            archived: String.starts_with?(id, "old-")
          }

    {:reply, %{payload | noun: "Flow", documents: documents ++ named}}
  end

  def call(payload), do: {:reply, payload}
end

defmodule MishkaCmsBuilderWeb.Live.OpenToAgentsTest do
  @moduledoc """
  Open to agents, the documents whose agent switch is on, as the builder adds them to the MCP hub
  (`MishkaCmsBuilderWeb.Live.OpenToAgents`): what a master and a site admin each see, the
  switch's own policy refusing another site's document and a master's shared one, turning one on
  and off from the list, and the list and an editor following each other's switch.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.{AgentAccess, OpenToAgents}
  alias MishkaCmsBuilder.Plugins.HubOpenToAgents
  alias MishkaCmsBuilderWeb.Live.OpenToAgentsTest.{Harness, KindDocuments}

  @page "admin:dashboard:runtime:page"

  setup %{site: site} do
    other = create_site!()
    master = create_admin("m#{System.unique_integer([:positive])}@example.com")
    admin = create_admin("a#{System.unique_integer([:positive])}@example.com", site.id)

    %{
      other: other,
      master: master,
      admin: admin,
      other_page: create_page!(site_id: other.id, name: "Other site's page"),
      shared: create_component!(name: "SharedCard#{System.unique_integer([:positive])}")
    }
  end

  defp list(user) do
    {:ok, view, _html} =
      live_isolated(build_conn_for_host(), Harness, session: %{"user_id" => user.id})

    settled(view)
    view
  end

  defp search(view, words) do
    view
    |> element(~s(#open-to-agents-table form[phx-change="filter"]))
    |> render_change(%{"search" => words})

    view |> settled() |> render()
  end

  defp pick_kind(view, kind) do
    view
    |> element("#open-to-agents-form-form")
    |> render_change(%{"form" => %{"target" => kind}})

    view |> settled() |> render()
  end

  defp search_picker(view, kind, words) do
    view
    |> element("#open-to-agents-form-form")
    |> render_change(%{
      "_target" => ["_search_document_id"],
      "_search_document_id" => words,
      "form" => %{"target" => kind}
    })

    view |> settled() |> render()
  end

  defp open_picker(view) do
    view
    |> element("#search-select-open-to-agents-form-document_id")
    |> render_hook("relation_focus", %{"filter" => "document_id"})

    view |> settled() |> render()
  end

  defp on!(section, record, actor) do
    {:ok, access} = AgentAccess.turn_on(section, record, actor)
    access
  end

  describe "who sees what" do
    test "a master sees every site's switches with the site named, and a shared component's",
         %{page: page, other_page: other_page, shared: shared, master: master, site: site} do
      on!(:page, page, master)
      on!(:page, other_page, master)
      on!(:component, shared, master)

      text = list(master) |> render()

      assert text =~ page.name
      assert text =~ other_page.name
      assert text =~ shared.name
      assert text =~ site.name
    end

    test "a site admin sees its own site's and a master's shared one, never another site's", %{
      page: page,
      other_page: other_page,
      shared: shared,
      master: master,
      admin: admin
    } do
      on!(:page, page, admin)
      on!(:page, other_page, master)
      on!(:component, shared, master)

      view = list(admin)
      text = render(view)

      assert text =~ page.name
      assert text =~ shared.name
      refute text =~ "Other site"
      refute text =~ master.email |> to_string()
      assert text =~ "A master"

      assert view
             |> element("#open-to-agents-table [phx-value-action=\"turn_off\"]")
             |> has_element?()
    end
  end

  describe "who turned it on" do
    test "a site admin who may not read accounts reads You for their own, and another admin for a colleague's",
         %{page: page, site: site} do
      editor =
        create_admin("e#{System.unique_integer([:positive])}@example.com", site.id, [@page])

      colleague =
        create_admin("c#{System.unique_integer([:positive])}@example.com", site.id, [@page])

      own = create_page!(site_id: site.id, name: "Editor's own page")
      on!(:page, page, colleague)
      on!(:page, own, editor)

      text = list(editor) |> render()

      assert text =~ "Another admin of this site"
      assert text =~ ~r/>\s*You\s*</
      refute text =~ to_string(colleague.email)
      refute text =~ "Unknown"
    end

    test "a master reads the address of whoever turned it on", %{
      page: page,
      master: master,
      site: site
    } do
      colleague =
        create_admin("c#{System.unique_integer([:positive])}@example.com", site.id, [@page])

      on!(:page, page, colleague)

      text = list(master) |> render()

      assert text =~ to_string(colleague.email)
      refute text =~ "Another admin of this site"
    end
  end

  describe "the switch's policy" do
    test "a site admin cannot turn on another site's document, nor a master's switch for every site",
         %{other_page: other_page, admin: admin, site: site} do
      assert {:error, _refused} = AgentAccess.turn_on(:page, other_page, admin)
      refute AgentAccess.on(:page, other_page.id, nil)

      assert {:error, _refused} =
               AgentAccess
               |> Ash.Changeset.for_create(
                 :master_turn_on,
                 %{section: :page, document_id: other_page.id, site_id: site.id},
                 actor: admin
               )
               |> Ash.create()
    end

    test "a site admin cannot turn off a master's switch on a shared component", %{
      shared: shared,
      master: master,
      admin: admin
    } do
      on!(:component, shared, master)

      assert :ok = AgentAccess.turn_off(:component, shared, admin)
      assert %AgentAccess{site_id: nil} = AgentAccess.on(:component, shared.id, nil)
      refute OpenToAgents.switchable?(AgentAccess.on(:component, shared.id, nil), admin)
    end

    test "the picker offers a site admin its own site's documents, a master every site's and the shared ones",
         %{page: page, other_page: other_page, shared: shared, master: master, admin: admin} do
      own = OpenToAgents.candidates(:page, admin) |> Enum.map(& &1.id)
      assert page.id in own
      refute other_page.id in own

      refute shared.id in Enum.map(OpenToAgents.candidates(:component, admin), & &1.id)
      assert shared.id in Enum.map(OpenToAgents.candidates(:component, master), & &1.id)

      everyone = OpenToAgents.candidates(:page, master) |> Enum.map(& &1.id)
      assert page.id in everyone and other_page.id in everyone

      on!(:page, page, admin)
      refute page.id in Enum.map(OpenToAgents.candidates(:page, admin), & &1.id)
    end

    test "a kind's record its package does not let the person open is refused, or one of another site",
         %{admin: admin, master: master, site: site} do
      register_plugin(MishkaCmsBuilder.Test.AgentKind.Plugin, "builder:kinds")
      register_plugin(KindDocuments, "builder:agent:documents")

      assert {:error, _refused} =
               AgentAccess.turn_on({:kind, "test.agent"}, %{id: "hidden-1", site_id: nil}, admin)

      assert {:error, _refused} =
               AgentAccess.turn_on(
                 {:kind, "test.agent"},
                 %{id: "flow-1", site_id: site.id},
                 master
               )

      refute AgentAccess.on({:kind, "test.agent"}, "hidden-1", site.id)
    end

    test "a pick of another site's document is refused before anything is saved", %{
      other_page: other_page,
      admin: admin
    } do
      params = %{"form" => %{"target" => "page", "document_id" => other_page.id}}

      assert {:halt, _sentence} = OpenToAgents.form_params(params, %{current_user: admin})
    end

    test "a master's pick is stored on the document's own site, a shared component's on none", %{
      other_page: other_page,
      shared: shared,
      master: master,
      other: other
    } do
      assert {:cont, %{"form" => page_fields}} =
               OpenToAgents.form_params(
                 %{"form" => %{"target" => "page", "document_id" => other_page.id}},
                 %{current_user: master}
               )

      assert page_fields == %{
               "section" => "page",
               "document_id" => other_page.id,
               "site_id" => other.id
             }

      assert {:cont, %{"form" => %{"site_id" => nil, "section" => "component"}}} =
               OpenToAgents.form_params(
                 %{"form" => %{"target" => "component", "document_id" => shared.id}},
                 %{current_user: master}
               )
    end
  end

  describe "the hub's section" do
    test "is added to the hub page for whom opens an editor, and to no other page", %{
      admin: admin
    } do
      parts =
        MishkaCmsCoreWeb.Live.Admin.PageParts.all("automation.hub", :panel, %{
          actor: admin,
          site_id: admin.site_id
        })

      assert Enum.any?(parts, &(&1.key == "builder.open_to_agents"))

      refute HubOpenToAgents.shown?(%{
               actor: create_admin("x#{System.unique_integer()}@e.com", nil, [])
             })

      assert [] ==
               MishkaCmsCoreWeb.Live.Admin.PageParts.all("automation.workflow", :panel, %{
                 actor: admin,
                 site_id: admin.site_id
               })
               |> Enum.filter(&(&1.key == "builder.open_to_agents"))
    end

    test "Open to agents… opens the form and pressing it again closes it, in the browser", %{
      admin: admin
    } do
      view = list(admin)

      assert has_element?(view, ~s(#open-to-agents-new[aria-expanded="false"]))
      assert has_element?(view, "#open-to-agents-form-box[hidden]")

      assert [
               {"toggle_attr", %{"attr" => ["hidden", ""], "to" => "#open-to-agents-form-box"}},
               {"toggle_attr", %{"attr" => ["aria-expanded", "true", "false"]}}
             ] = click_ops(view, "#open-to-agents-new")
    end

    test "the form turns agents on for the document picked, and the list shows it", %{
      page: page,
      admin: admin
    } do
      view = list(admin)
      :ok = Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, AgentAccess.topic(page.id))

      view
      |> element("#open-to-agents-form-form")
      |> render_change(%{"form" => %{"target" => "page"}})

      settled(view)

      assert [{_label, id}] =
               MishkaCmsBuilder.OpenToAgents.candidate_options(%{
                 current_user: admin,
                 form: %Phoenix.HTML.Form{params: %{"target" => "page"}}
               })
               |> Enum.filter(&match?({_label, id} when id == page.id, &1))

      assert id == page.id
      assert [] == MishkaCmsBuilder.OpenToAgents.candidate_options(%{current_user: admin})

      view
      |> element("#open-to-agents-form-form")
      |> render_submit(%{"form" => %{"target" => "page", "document_id" => page.id}})

      assert_receive %Phoenix.Socket.Broadcast{topic: "builder_agent_access:" <> _id}
      assert %AgentAccess{turned_on_by_id: by} = AgentAccess.on(:page, page.id, page.site_id)
      assert by == admin.id

      settled(view)
      assert has_element?(view, "#open-to-agents-table", page.name)
    end

    test "a kind's record is named by the kind's package, with its editor's address", %{
      master: master
    } do
      register_plugin(MishkaCmsBuilder.Test.AgentKind.Plugin, "builder:kinds")
      register_plugin(KindDocuments, "builder:agent:documents")
      id = "flow-#{System.unique_integer([:positive])}"

      on!({:kind, "test.agent"}, %{id: id, site_id: nil}, master)

      [row] =
        AgentAccess
        |> Ash.Query.for_read(:listed, %{}, actor: master)
        |> Ash.Query.filter(document_id == ^id)
        |> Ash.Query.load(:document)
        |> Ash.read!(actor: master)

      assert %{name: "Flow " <> ^id, path: "/flows/" <> _rest, noun: "Flow"} = row.document
      assert MishkaCmsBuilderWeb.Live.OpenToAgents.editor_path(row) == "/flows/#{id}/edit"
      assert {{:kind, "test.agent"}, "Flow"} in OpenToAgents.targets(master)

      gone = %AgentAccess{section: :kind, kind: "test.agent", document_id: "hidden-gone"}
      assert [%{name: nil, noun: "Flow", path: nil}] = OpenToAgents.name_all([gone], master)
      refute MishkaCmsBuilderWeb.Live.OpenToAgents.editor_path(%{gone | document: nil})
    end
  end

  describe "a page's title beside its short name" do
    setup %{site: site} do
      n = System.unique_integer([:positive])

      %{
        titled:
          create_page!(
            site_id: site.id,
            name: "spring-#{n}",
            title: "Everything for the garden #{n}"
          )
      }
    end

    test "the list shows both and its search finds the page by either", %{
      titled: titled,
      page: page,
      admin: admin
    } do
      on!(:page, titled, admin)
      on!(:page, page, admin)
      view = list(admin)

      assert has_element?(view, "#open-to-agents-table", titled.title)
      assert has_element?(view, "#open-to-agents-table", titled.name)

      for words <- [String.upcase(titled.title), titled.name] do
        search(view, words)
        assert has_element?(view, "#open-to-agents-table", titled.title)
        refute has_element?(view, "#open-to-agents-table", page.name)
      end
    end

    test "the picker names a page by both, so what is typed there finds either", %{
      titled: titled,
      admin: admin
    } do
      options =
        OpenToAgents.candidate_options(%{
          current_user: admin,
          form: %Phoenix.HTML.Form{params: %{"target" => "page"}}
        })

      assert {"#{titled.title} · #{titled.name}", titled.id} in options
    end
  end

  describe "an empty list says why" do
    test "nothing is open, or nothing open matches, with a button that clears the search", %{
      page: page,
      admin: admin
    } do
      view = list(admin)
      assert has_element?(view, "#open-to-agents-table", "No document is open to agents")

      on!(:page, page, admin)
      view = list(admin)
      search(view, "no such words")

      assert has_element?(view, "#open-to-agents-table", "No document open to agents matches")
      refute has_element?(view, "#open-to-agents-table", "No document is open to agents")

      assert has_element?(view, "#open-to-agents-table button[type=reset]", "Clear filters")

      search(view, "")
      assert has_element?(view, "#open-to-agents-table", page.name)
    end

    test "the picker asks for a kind, then says that nothing matches or that none is left", %{
      page: page,
      admin: admin
    } do
      view = list(admin)
      assert has_element?(view, "#open-to-agents-form-box", "Pick a kind first")

      pick_kind(view, "page")
      refute has_element?(view, "#open-to-agents-form-box", "Pick a kind first")
      search_picker(view, "page", "no such words")
      assert has_element?(view, "#open-to-agents-form-box", "No document matches")

      for %{id: id} <- OpenToAgents.candidates(:page, admin),
          do: on!(:page, %{id: id, site_id: page.site_id}, admin)

      view = list(admin)
      pick_kind(view, "page")
      open_picker(view)

      assert has_element?(
               view,
               "#open-to-agents-form-box",
               "No document of this kind is left to open"
             )

      refute has_element?(view, "#open-to-agents-form-box", "No document matches")
    end
  end

  describe "an archived document, and one deleted for good" do
    test "an archived page keeps its name with a mark, is found by it, and is not offered again",
         %{
           page: page,
           admin: admin
         } do
      on!(:page, page, admin)
      Ash.destroy!(page, action: :destroy, actor: admin, tenant: page.site_id)

      view = list(admin)
      assert has_element?(view, "#open-to-agents-table", page.name)
      assert has_element?(view, "#open-to-agents-table span", ~r/^\s*Archived\s*$/)
      refute has_element?(view, "#open-to-agents-table", "Open in its editor")

      assert page.id in OpenToAgents.matching(page.name, admin)

      :ok = AgentAccess.turn_off(:page, page, admin)
      refute page.id in Enum.map(OpenToAgents.candidates(:page, admin), & &1.id)
    end

    test "a kind's archived record is marked as its package says" do
      register_plugin(KindDocuments, "builder:agent:documents")
      old = %AgentAccess{section: :kind, kind: "test.agent", document_id: "old-1"}
      live = %{old | document_id: "new-1"}

      assert [%{name: "Flow old-1", archived: true}, %{archived: false}] =
               OpenToAgents.name_all([old, live], nil)
    end

    test "a page or a component deleted for good leaves the list, on every site it was open on",
         %{
           page: page,
           shared: shared,
           admin: admin,
           master: master
         } do
      on!(:page, page, admin)
      on!(:component, shared, master)
      view = list(master)
      assert has_element?(view, "#open-to-agents-table", page.name)

      :ok = Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, AgentAccess.topic(page.id))
      Ash.destroy!(page, action: :permanent_destroy, actor: admin, tenant: page.site_id)
      Ash.destroy!(shared, action: :master_permanent_destroy, actor: master)

      assert_received %Phoenix.Socket.Broadcast{topic: "builder_agent_access:" <> _id}
      refute AgentAccess.on(:page, page.id, nil)
      refute AgentAccess.on(:component, shared.id, nil)

      settled(view)
      refute has_element?(view, "#open-to-agents-table", page.name)
      refute has_element?(view, "#open-to-agents-table", shared.name)
    end
  end

  describe "the list and an editor follow each other" do
    test "a switch turned on in the editor shows in the list at once", %{
      conn: conn,
      page: page,
      master: master
    } do
      view = list(master)
      refute has_element?(view, "#open-to-agents-table", page.name)

      :ok = Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, "builder_agent_access:created")
      {:ok, editor, _html} = open_builder(conn, page)
      render_click(editor, "set_right_tab", %{"tab" => "assistant"})
      editor |> element("#pb-agents-switch") |> render_click()

      assert_receive %Phoenix.Socket.Broadcast{topic: "builder_agent_access:created"}
      settled(view)
      assert has_element?(view, "#open-to-agents-table", page.name)
    end

    test "Turn off in the list turns the editor's switch off at once", %{
      conn: conn,
      page: page,
      admin: admin
    } do
      on!(:page, page, admin)
      {:ok, editor, _html} = open_builder(conn, page)
      render_click(editor, "set_right_tab", %{"tab" => "assistant"})
      assert has_element?(editor, ~s(#pb-agents-switch[aria-checked="true"]))

      view = list(admin)
      :ok = Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, AgentAccess.topic(page.id))

      view
      |> element(~s(#open-to-agents-table [phx-value-action="turn_off"]))
      |> render_click()

      assert_receive %Phoenix.Socket.Broadcast{topic: "builder_agent_access:" <> _id}
      refute AgentAccess.on(:page, page.id, page.site_id)

      render(editor)
      assert has_element?(editor, ~s(#pb-agents-switch[aria-checked="false"]))
    end
  end
end
