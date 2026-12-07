# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BuilderLive.RealtimeTablesTest do
  @moduledoc """
  The editor's gervaz tables follow writes made anywhere else, with no reload: the Studio's snippets
  and design tokens, the Review thread and the Record history. Each write is made outside the
  editor's process, the test waits on its broadcast, and then lets the editor take it in.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.{PageComment, Snippet, Tokens}
  alias MishkaCmsCore.Runtime.Stylesheet

  # The broadcast reaches the editor, whose forwarder hands it to the table, which reads the row in
  # the next message and draws it: one render for each hop, then any read still running.
  defp settle(view) do
    render(view)
    render(view)
    render(view)
    render_async(view)
  end

  defp heard!(topic) do
    :ok = Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, topic)
    topic
  end

  defp snippet!(site, page, name) do
    Snippet
    |> Ash.Changeset.for_create(
      :master_create,
      %{
        name: name,
        source: ~s(<section id="elsewhere">#{name}</section>),
        section: :page,
        scope: :page,
        document_id: page.id,
        site_id: site.id
      },
      authorize?: false
    )
    |> Ash.create!()
  end

  defp note!(site, page, body, parent \\ nil) do
    PageComment
    |> Ash.Changeset.for_create(
      :master_create,
      %{
        body: body,
        type: :information,
        section: :page,
        document_id: page.id,
        site_id: site.id,
        author_type: :system,
        parent_comment_id: parent && parent.id
      },
      authorize?: false
    )
    |> Ash.create!()
  end

  describe "the Studio's snippets" do
    test "a snippet saved or deleted elsewhere comes and goes", %{
      conn: conn,
      page: page,
      site: site
    } do
      view = open_studio(conn, page)
      view |> element("#pb-studio-snippets") |> render_click()
      _loaded = render_async(view)

      topic = heard!("snippet:created")
      snippet = snippet!(site, page, "Saved next door")
      assert_receive %Phoenix.Socket.Broadcast{topic: ^topic, payload: %{data: %{id: id}}}
      assert id == snippet.id

      settle(view)
      assert has_element?(view, "#pb-snippet-#{snippet.id}", "Saved next door")

      topic = heard!("snippet:destroyed")
      Ash.destroy!(snippet, action: :master_destroy, authorize?: false)
      assert_receive %Phoenix.Socket.Broadcast{topic: ^topic}

      settle(view)
      refute has_element?(view, "#pb-snippet-#{snippet.id}")
    end

    test "a snippet of another page stays out", %{conn: conn, page: page, site: site} do
      view = open_studio(conn, page)
      view |> element("#pb-studio-snippets") |> render_click()
      _loaded = render_async(view)

      topic = heard!("snippet:created")
      other = snippet!(site, create_page!(site_id: site.id), "Another page's")
      assert_receive %Phoenix.Socket.Broadcast{topic: ^topic}

      settle(view)
      refute has_element?(view, "#pb-snippet-#{other.id}")
    end
  end

  describe "the Review thread" do
    setup %{conn: conn, page: page} do
      {:ok, view, _html} = open_builder(conn, page)
      render_click(view, "open_sheet", %{"sheet" => "review"})
      _loaded = render_async(view)
      %{view: view}
    end

    test "a note, its reply and its deletion elsewhere reach the open thread", %{
      view: view,
      page: page,
      site: site
    } do
      topic = heard!("page_comment:created")
      note = note!(site, page, "Written elsewhere")
      assert_receive %Phoenix.Socket.Broadcast{topic: ^topic}

      settle(view)
      assert has_element?(view, "#pb-comment-#{note.id}", "Written elsewhere")

      reply = note!(site, page, "Answered elsewhere", note)
      assert_receive %Phoenix.Socket.Broadcast{topic: ^topic}

      settle(view)
      assert has_element?(view, "#pb-comment-#{note.id} #pb-comment-#{reply.id}")

      topic = heard!("page_comment:destroyed")
      Ash.destroy!(note, action: :master_destroy, authorize?: false)
      assert_receive %Phoenix.Socket.Broadcast{topic: ^topic}

      settle(view)
      refute has_element?(view, "#pb-comment-#{note.id}")
    end

    test "a note about another page stays out and leaves the composer alone", %{
      view: view,
      site: site
    } do
      composer = live_assigns(view).review_revision
      topic = heard!("page_comment:created")
      other = note!(site, create_page!(site_id: site.id), "About another page")
      assert_receive %Phoenix.Socket.Broadcast{topic: ^topic}

      settle(view)
      refute has_element?(view, "#pb-comment-#{other.id}")
      assert live_assigns(view).review_revision == composer
    end
  end

  describe "the Record history" do
    setup %{conn: conn, page: page} do
      {:ok, view, _html} = open_builder(conn, page)
      render_click(view, "open_sheet", %{"sheet" => "history"})
      _loaded = render_async(view)
      %{view: view, colleague: create_admin("history.colleague@example.com")}
    end

    test "a change recorded by another editor appears at once", %{
      view: view,
      page: page,
      colleague: colleague
    } do
      topic = heard!("history_event:created")
      row = record_change(page, colleague, "Changed next door")
      assert_receive %Phoenix.Socket.Broadcast{topic: ^topic, payload: %{data: %{id: id}}}
      assert id == row.id

      settle(view)
      assert render(view) =~ "Changed next door"
    end

    test "a change to another page stays out", %{view: view, site: site, colleague: colleague} do
      topic = heard!("history_event:created")
      record_change(create_page!(site_id: site.id), colleague, "Changed on another page")
      assert_receive %Phoenix.Socket.Broadcast{topic: ^topic}

      settle(view)
      refute render(view) =~ "Changed on another page"
    end
  end

  describe "the Studio's design tokens" do
    setup do
      Application.put_env(:mishka_cms_builder, :marketplace, MishkaCmsBuilder.Marketplace.Mock)
      on_exit(fn -> Application.delete_env(:mishka_cms_builder, :marketplace) end)

      Stylesheet
      |> Ash.Changeset.for_create(
        :master_create,
        %{
          name: "realtime-theme-#{System.unique_integer([:positive])}",
          kind: :theme,
          content: ":root {\n  --tide: #5b57d6;\n}\n",
          site_id: nil,
          active: true
        },
        authorize?: false
      )
      |> Ash.create!()

      :ok
    end

    test "a token set elsewhere shows its new value", %{conn: conn, page: page, site: site} do
      view = open_studio(conn, page)
      assert view |> element("#pb-token-tide") |> render() =~ "#5b57d6"

      topic = heard!("stylesheet:created")
      assert {:ok, _token} = Tokens.put(actor(view), site.id, "--tide", "#123456")
      assert_receive %Phoenix.Socket.Broadcast{topic: ^topic}

      settle(view)
      assert view |> element("#pb-token-tide") |> render() =~ "#123456"
    end
  end
end
