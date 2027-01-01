# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BuilderLive.DraftAddressTest do
  @moduledoc """
  The draft in the editor's address: an address with `draft_id` opens that draft, the address follows
  the draft on the canvas, and Preview's menu shares the same one.

  Work is never lost on the way: the draft being left is written first, and where it cannot be, the
  bar above the canvas asks and nothing has moved.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilderWeb.Live.BuilderLive
  alias MishkaCmsBuilderWeb.Paths
  alias MishkaCmsCore.Runtime.PageDraft

  require Ecto.Query

  @query [:mishka_cms_builder, :repo, :query]

  setup do
    Process.flag(:trap_exit, true)
    :ok
  end

  defp builder(section, record), do: Paths.builder_path(section, record.id)

  defp at(conn, address) do
    {:ok, view, _html} = live(conn, address)
    settled(view)
  end

  defp on_draft(conn, page, id), do: at(conn, "page" |> builder(page) |> Paths.on_draft(id))

  defp leave(view) do
    ref = Process.monitor(view.pid)
    Process.exit(view.pid, :kill)
    assert_receive {:DOWN, ^ref, :process, _pid, :killed}
    view
  end

  defp saved_as(view, label) do
    render_click(view, "save_as_draft", %{"label" => label})
    view |> settled() |> editor() |> Map.fetch!(:draft_id)
  end

  defp remove(view, tag) do
    render_click(view, "op", %{"kind" => "delete", "node_id" => node_with_tag(view, tag).id})
    settled(view)
  end

  # The draft "Without a title" has no h1, the newer one, "Without a text", has neither h1 nor p.
  defp two_drafts(conn, page) do
    view = at(conn, builder("page", page))
    older = saved_as(view, "Without a title")
    remove(view, "h1")
    newer = saved_as(view, "Without a text")
    remove(view, "p")
    EditorSession.close(token(view))
    leave(view)

    {older, newer}
  end

  # An edit the page has not heard of, so no write carried it: it is in the session alone.
  defp unwritten(view, tag) do
    {token, node} = {token(view), node_with_tag(view, tag)}
    :sys.suspend(view.pid)
    {:ok, _session} = EditorSession.apply_op(token, %{"kind" => "delete", "node_id" => node.id})
    leave(view)
    token
  end

  defp address(view), do: view |> settled() |> live_assigns() |> Map.fetch!(:address)
  defp draft_in_address(view), do: view |> address() |> Paths.draft_in()

  defp shared_link(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#pb-preview-tab")
    |> LazyHTML.attribute("href")
    |> List.first()
  end

  defp row(section, id, actor) do
    {:ok, draft} = Drafts.get(section, id, actor)
    draft
  end

  # How many rows each read of the drafts table answered.
  defp draft_reads(ref, reads \\ []) do
    receive do
      {@query, ^ref, _measurements, %{source: "page_drafts", query: "SELECT" <> _} = read} ->
        {:ok, %{num_rows: rows}} = read.result
        draft_reads(ref, [rows | reads])

      {@query, ^ref, _measurements, _other} ->
        draft_reads(ref, reads)
    after
      0 -> reads
    end
  end

  describe "an address that names a draft" do
    test "opens the one it names, the older of two, with no question", %{conn: conn, page: page} do
      {older, newer} = two_drafts(conn, page)
      view = on_draft(conn, page, older)

      assert editor(view).draft_id == older
      refute node_with_tag(view, "h1")
      assert node_with_tag(view, "p"), "the newer draft was opened"
      refute has_element?(view, "#pb-inherited-bar")
      refute has_element?(view, "#pb-resume-bar")

      assert shared_link(view) ==
               "/_preview/page/#{row("page", older, actor(view)).preview_token}"

      assert conn |> on_draft(page, newer) |> editor() |> Map.fetch!(:draft_id) == newer
    end

    test "opens a layout's and an error page's draft the same way", %{conn: conn, site: site} do
      layout =
        create_layout!(
          name: "shell",
          site_id: site.id,
          template: ~s(<div id="shell">{@inner_content}</div>)
        )

      error_page =
        create_error_page!(
          site_id: site.id,
          error_pages: [%{"status" => 404, "template" => ~s(<h1>Gone</h1>), "layout" => %{}}]
        )

      for {section, segment, record} <- [
            {"layout", "layout", layout},
            {"error-page", "error_page", error_page}
          ] do
        first = at(conn, builder(section, record))
        older = saved_as(first, "The older one")
        _newer = saved_as(first, "The newer one")
        EditorSession.close(token(first))
        leave(first)

        view = at(conn, section |> builder(record) |> Paths.on_draft(older))

        assert editor(view).draft_id == older
        refute has_element?(view, "#pb-inherited-bar")

        assert shared_link(view) =~
                 "/_preview/#{segment}/#{row(section, older, actor(view)).preview_token}"
      end
    end

    test "is there again after a refresh and after the session has gone", %{
      conn: conn,
      page: page
    } do
      {older, _newer} = two_drafts(conn, page)
      first = on_draft(conn, page, older)
      {link, token} = {shared_link(first), token(first)}
      leave(first)

      again = on_draft(conn, page, older)
      assert token(again) == token, "a refresh left the session it was in"
      assert editor(again).draft_id == older
      refute has_element?(again, "#pb-inherited-bar")
      assert shared_link(again) == link

      EditorSession.close(token(again))
      leave(again)

      tomorrow = on_draft(conn, page, older)
      assert editor(tomorrow).draft_id == older
      assert shared_link(tomorrow) == link
    end

    test "brings back an edit its draft has not got yet", %{conn: conn, page: page} do
      {older, _newer} = two_drafts(conn, page)
      conn |> on_draft(page, older) |> unwritten("p")

      view = on_draft(conn, page, older)

      refute node_with_tag(view, "p")
      refute row("page", older, actor(view)).template =~ "<p"
      refute editor(view).dirty?
    end

    test "shows what was written to the draft since", %{conn: conn, page: page} do
      {older, _newer} = two_drafts(conn, page)
      first = on_draft(conn, page, older)
      recorded = actor(first)
      leave(first)

      {:ok, _written} =
        Drafts.autosave("page", page, "<h2>From elsewhere</h2>", recorded, older, nil, nil)

      assert conn |> on_draft(page, older) |> node_with_tag("h2")
    end

    test "reads that draft alone, once", %{conn: conn, page: page} do
      {older, _newer} = two_drafts(conn, page)
      ref = :telemetry_test.attach_event_handlers(self(), [@query])

      first = on_draft(conn, page, older)
      assert draft_reads(ref) == [1]

      leave(first)
      on_draft(conn, page, older)
      assert draft_reads(ref) == [1]
    end
  end

  describe "the work of the draft being left" do
    test "is written into its own draft before the other opens", %{conn: conn, page: page} do
      {older, newer} = two_drafts(conn, page)
      conn |> on_draft(page, older) |> unwritten("p")

      view = on_draft(conn, page, newer)

      assert editor(view).draft_id == newer
      refute has_element?(view, "#pb-inherited-bar")
      refute row("page", older, actor(view)).template =~ "<p"
    end

    test "gets a draft when it had none", %{conn: conn, page: page} do
      {older, newer} = two_drafts(conn, page)
      conn |> at(builder("page", page)) |> unwritten("h1")

      view = on_draft(conn, page, older)
      assert editor(view).draft_id == older

      assert [kept] =
               "page"
               |> Drafts.list(page, actor(view))
               |> Enum.reject(&(&1.id in [older, newer]))

      refute kept.template =~ "<h1"
      assert kept.template =~ "<p"
    end

    test "is written when another draft is opened from the list", %{conn: conn, page: page} do
      {older, newer} = two_drafts(conn, page)
      view = on_draft(conn, page, older)
      node = node_with_tag(view, "p")

      pause_draft_writes()
      render_click(view, "op", %{"kind" => "delete", "node_id" => node.id})
      assert_receive {:draft_write_paused, writing}
      send(writing, :release)
      render_click(view, "open_draft", %{"id" => newer})
      settled(view)

      assert editor(view).draft_id == newer
      refute row("page", older, actor(view)).template =~ "<p"
      assert draft_in_address(view) == newer
    end

    test "stays on screen in the tab that is on it", %{conn: conn, page: page} do
      {older, newer} = two_drafts(conn, page)
      one = on_draft(conn, page, older)
      two = on_draft(conn, page, newer)

      assert token(one) != token(two)
      assert editor(one).draft_id == older
      assert draft_in_address(one) == older
      assert draft_in_address(two) == newer
    end
  end

  describe "work that cannot be written" do
    # The page of the address with the bar up, over the session `token` as it was.
    defp asked(conn, page, token, newer, sentence) do
      {:ok, before} = EditorSession.fetch(token)
      view = on_draft(conn, page, newer)
      {:ok, now} = EditorSession.fetch(token)

      assert has_text?(view, "#pb-inherited-bar", sentence)
      assert token(view) == token

      assert {now.tree, now.draft_id, now.stage, now.dirty?} ==
               {before.tree, before.draft_id, before.stage, before.dirty?}

      view
    end

    test "because the write fails is asked about", %{conn: conn, page: page} do
      {older, newer} = two_drafts(conn, page)
      token = conn |> on_draft(page, older) |> unwritten("p")
      refuse_draft_writes()

      view = asked(conn, page, token, newer, "Your last changes could not be saved")
      assert draft_in_address(view) == older
      assert row("page", older, actor(view)).template =~ "<p"

      view |> element("#pb-inherited-continue") |> render_click()
      assert editor(view).draft_id == newer
      assert draft_in_address(view) == newer
      refute has_element?(view, "#pb-inherited-bar")
    end

    test "because it was made in Publish mode is asked about", %{conn: conn, page: page} do
      {older, newer} = two_drafts(conn, page)
      first = on_draft(conn, page, older)
      render_click(first, "set_stage", %{"stage" => "published"})
      remove(first, "p")
      token = token(first)
      leave(first)

      view = asked(conn, page, token, newer, "Changes you made in Publish mode")
      assert live_assigns(view).stage == :published
      assert row("page", older, actor(view)).template =~ "<p"

      view |> element("#pb-inherited-fresh") |> render_click()
      refute has_element?(view, "#pb-inherited-bar")
      refute node_with_tag(view, "p"), "staying took the work away"
      assert editor(view).draft_id == older
    end

    test "because somebody else works in it is asked about", %{conn: conn, page: page} do
      {older, newer} = two_drafts(conn, page)
      first = on_draft(conn, page, older)
      guest = at(colleague(conn), BuilderLive.share_url(live_assigns(first)))
      assert token(guest) == token(first)
      leave(first)

      view = asked(conn, page, token(guest), newer, "Somebody else is working here too")

      view |> element("#pb-inherited-continue") |> render_click()
      assert editor(guest).draft_id == newer
      assert draft_in_address(guest) == newer
    end

    test "is asked about from the list of drafts too", %{conn: conn, page: page} do
      {older, newer} = two_drafts(conn, page)
      view = on_draft(conn, page, older)
      render_click(view, "set_stage", %{"stage" => "published"})
      remove(view, "p")

      render_click(view, "open_draft", %{"id" => newer})

      assert has_text?(view, "#pb-inherited-bar", "Changes you made in Publish mode")
      assert editor(view).draft_id == older
      refute node_with_tag(view, "p")
    end
  end

  describe "a draft that is not this document's to open" do
    defp on_live_page(conn, page, id) do
      view = on_draft(conn, page, id)

      assert render(view) =~ "That draft could not be opened"
      assert editor(view).draft_id == nil
      assert node_with_tag(view, "h1")
      assert draft_in_address(view) == nil
      view
    end

    test "opens the live page and says so", %{conn: conn, page: page, site: site} do
      other = create_page!(site_id: site.id, path: "/other", template: "<h1>Other</h1>")
      elsewhere = at(conn, builder("page", other))
      others = saved_as(elsewhere, "Of the other page")

      for id <- [Ecto.UUID.generate(), "not-an-id", others], do: on_live_page(conn, page, id)
    end

    test "nor is a deleted or a published one, and its link is gone", %{conn: conn, page: page} do
      {older, newer} = two_drafts(conn, page)
      view = on_draft(conn, page, older)
      token = row("page", older, actor(view)).preview_token
      render_click(view, "delete_draft", %{"id" => older})

      assert draft_in_address(view) == nil
      refute has_element?(view, "#pb-preview-tab")
      assert has_element?(view, "#pb-preview-drafts"), "the other draft is still there"
      leave(view)
      on_live_page(conn, page, older)

      view = on_draft(conn, page, newer)
      shared = row("page", newer, actor(view)).preview_token
      publish!(view)

      assert draft_in_address(view) == nil
      assert has_text?(view, "#pb-preview-ways", "There is no draft to share yet")
      EditorSession.close(token(view))
      leave(view)

      assert render(on_draft(conn, page, newer)) =~ "That draft could not be opened"

      for gone <- [token, shared] do
        assert {:ok, nil} =
                 PageDraft
                 |> Ash.Query.for_read(:by_token, %{preview_token: gone}, authorize?: false)
                 |> Ash.read_one(authorize?: false)
      end
    end

    test "nor is one whose markup cannot be read", %{conn: conn, page: page} do
      {older, _newer} = two_drafts(conn, page)
      unreadable = ~s(<section><p>Not closed</section>)

      {1, _rows} =
        PageDraft
        |> Ecto.Query.where(id: ^older)
        |> MishkaCmsBuilder.Repo.update_all(set: [template: unreadable])

      view = on_live_page(conn, page, older)
      render_click(view, "open_draft", %{"id" => older})

      assert has_element?(view, "#flash-error", "That draft could not be opened.")
      assert node_with_tag(view, "h1")
    end

    test "is another site's, to somebody of this one", %{conn: conn, page: page} do
      theirs = create_site!(name: "neighbour", host: "neighbour.test", active: true)
      other = create_page!(site_id: theirs.id, path: "/theirs", template: "<h1>Theirs</h1>")
      id = conn |> at(builder("page", other)) |> saved_as("Of the other site")

      conn
      |> log_in(create_admin("tenant@example.com", page.site_id))
      |> on_live_page(page, id)
    end
  end

  describe "the address" do
    test "takes the draft the first change makes, and keeps the rest of its query", %{
      conn: conn,
      page: page
    } do
      view = at(conn, builder("page", page) <> "?site_id=#{page.site_id}")
      assert draft_in_address(view) == nil

      id = autosave!(view)

      assert draft_in_address(view) == id
      assert URI.decode_query(address(view).query)["site_id"] == page.site_id

      assert_patch(
        view,
        "page" |> builder(page) |> Kernel.<>("?site_id=#{page.site_id}") |> Paths.on_draft(id)
      )
    end

    test "follows the draft that is opened, saved as another, and left", %{conn: conn, page: page} do
      {older, newer} = two_drafts(conn, page)
      view = at(conn, builder("page", page))

      render_click(view, "open_draft", %{"id" => older})
      assert draft_in_address(view) == older

      render_click(view, "open_draft", %{"id" => newer})
      assert draft_in_address(view) == newer

      third = saved_as(view, "A third")
      assert draft_in_address(view) == third
      assert shared_link(view) =~ row("page", third, actor(view)).preview_token

      html = render_click(view, "start_fresh", %{})
      assert html =~ "Back on the live page"
      assert draft_in_address(view) == nil
      assert render(view) =~ "Back on the live page", "the address took the notice with it"
      assert has_element?(view, "#pb-preview-drafts")
    end

    test "follows the draft another tab of the session opens", %{conn: conn, page: page} do
      {older, newer} = two_drafts(conn, page)
      one = on_draft(conn, page, older)
      two = on_draft(conn, page, older)
      assert token(one) == token(two)

      render_click(two, "open_draft", %{"id" => newer})

      assert draft_in_address(one) == newer
      assert shared_link(one) == shared_link(two)
    end
  end

  describe "Preview's menu" do
    test "is there from the start and says there is no draft", %{conn: conn, page: page} do
      view = at(conn, builder("page", page))

      assert has_element?(view, "#pb-preview-menu")
      assert has_text?(view, "#pb-preview-ways", "There is no draft to share yet")
      refute has_element?(view, "#pb-preview-tab")
      refute has_element?(view, "#pb-preview-drafts")
    end

    test "leads to the drafts when there are some and none is open", %{conn: conn, page: page} do
      {_older, _newer} = two_drafts(conn, page)
      view = at(conn, builder("page", page))

      refute has_element?(view, "#pb-preview-tab")
      refute has_element?(view, "#pb-preview-none")
      view |> element("#pb-preview-drafts") |> render_click()
      assert live_assigns(view).history_tab == :drafts
    end
  end
end
