# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindLibraryTest do
  @moduledoc """
  An editor kind's Library, the MishkaGervaz table over `MishkaCmsBuilder.LibraryEntry`, on
  `MishkaCmsBuilder.Test.LibraryKind` (a Steps tab and a Triggers tab): its entries are in the
  first render, its tabs and its search are the table's filters and keep each other, the tab and
  the words stay when another left tab is opened and closed, each entry carries what `PbGraph`'s
  drag reads and pushes the host's own events, and none of it reads the database.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.LibraryEntry
  alias MishkaCmsBuilder.Test.LibraryKind

  @path "/admin/dashboard/runtime/builder/test.library/demo"
  @query [:mishka_cms_builder, :repo, :query]

  setup do
    plugin = LibraryKind.Plugin

    {:ok, _} =
      Event.write(%{
        name: plugin,
        event: "builder:kinds",
        extension: :mishka_installer,
        status: :started
      })

    :ok = EventHandler.do_compile("builder:kinds", :start, false)
    on_exit(fn -> Event.unregister(:name, plugin, false) end)

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    :ok
  end

  defp entries(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#pb-kind-library-body [data-testid=kind-entry]")
    |> LazyHTML.attribute("data-graph-entry")
  end

  defp search(view, words),
    do: view |> element("#pb-kind-library-search") |> render_change(%{"search" => words})

  defp tab_on?(view, name),
    do: has_element?(view, ~s|#pb-kind-library-tab-#{name}[class~="bg-(--pb-float)"]|)

  test "the entries are drawn in the first render, before and after the socket connects", %{
    conn: conn
  } do
    dead = conn |> get(@path) |> html_response(200)
    assert dead =~ ~s(id="pb-kind-entry-steps-http")
    refute dead =~ "data-gervaz-loading"

    {:ok, view, html} = live(conn, @path)

    refute html =~ "data-gervaz-loading"
    assert entries(view) == ~w(steps:http steps:record steps:email steps:log steps:delay)
    assert tab_on?(view, "steps")
    refute tab_on?(view, "triggers")
  end

  test "a tab shows its own entries, and the search keeps narrowing them", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    search(view, "FORM")
    assert entries(view) == []
    assert has_element?(view, "#pb-kind-library-body p", "Nothing in the library matches.")

    view |> element("#pb-kind-library-tab-triggers") |> render_click()
    assert tab_on?(view, "triggers")
    assert entries(view) == ["triggers:form"]
    assert view |> element("#pb-kind-library-search input") |> render() =~ ~s(value="FORM")

    search(view, "")
    assert entries(view) == ~w(triggers:form triggers:timer triggers:urgent)
  end

  test "an entry is found by its hint and by the other words people know it by", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    view |> element("#pb-kind-library-tab-triggers") |> render_click()

    for words <- ["cron", "TIMER"] do
      search(view, words)
      assert entries(view) == ["triggers:timer"]
    end
  end

  test "the tab and the words stay while another left tab is open", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    view |> element("#pb-kind-library-tab-triggers") |> render_click()
    search(view, "on a")

    view |> element("#pb-lefttab-inspector") |> render_click()
    refute has_element?(view, "#pb-kind-library-body")

    view |> element("#pb-lefttab-library") |> render_click()
    assert tab_on?(view, "triggers")
    assert entries(view) == ["triggers:timer"]
    assert view |> element("#pb-kind-library-search input") |> render() =~ ~s(value="on a")
  end

  test "each entry carries what the drag reads and pushes the host's events", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    view |> element("#pb-kind-library-tab-triggers") |> render_click()

    assert has_element?(
             view,
             ~s(#pb-kind-entry-triggers-form[data-graph-entry="triggers:form"][draggable=true])
           )

    assert has_element?(
             view,
             ~s(#pb-kind-entry-triggers-urgent[draggable=false][data-drag-tip="Press it."])
           )

    view |> element("#pb-kind-entry-triggers-form") |> render_click()
    assert has_element?(view, "#pb-kind-entry-triggers-form[aria-pressed=true]")
    assert has_element?(view, "#pb-kind-library-picked")

    view |> element("#pb-kind-library-picked") |> render_keydown(%{"key" => "Escape"})
    refute has_element?(view, "#pb-kind-library-picked")
    assert has_element?(view, "#pb-kind-entry-triggers-form[aria-pressed=false]")

    nodes = count_nodes(view)
    view |> element("#pb-kind-entry-triggers-urgent") |> render_click()
    assert count_nodes(view) == nodes + 1
    refute has_element?(view, "#pb-kind-library-picked")
  end

  test "an entry's badge stands after its label, and only on the entry that has one", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, @path)
    view |> element("#pb-kind-library-tab-triggers") |> render_click()
    badge = "[data-testid=kind-entry-badge]"
    assert has_element?(view, "#pb-kind-entry-triggers-timer #{badge}", "Later")
    refute has_element?(view, "#pb-kind-entry-triggers-form #{badge}")
  end

  test "searching and changing tab read nothing from the database", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    render_async(view)
    ref = :telemetry_test.attach_event_handlers(self(), [@query])

    search(view, "e")
    view |> element("#pb-kind-library-tab-triggers") |> render_click()
    search(view, "")

    assert entries(view) == ~w(triggers:form triggers:timer triggers:urgent)
    refute_received {@query, ^ref, _measurements, _meta}
  end

  test "a tab with a render draws its own body on the open session, one undo step a change", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, @path)
    refute has_element?(view, "#library-kind-notes")

    view |> element("#pb-kind-library-tab-notes") |> render_click()

    assert tab_on?(view, "notes")
    assert has_element?(view, "#pb-kind-library-drawn #library-kind-notes p", "nil")
    refute has_element?(view, "#pb-kind-library-search")
    assert entries(view) == []

    render_hook(view, "select", %{"type" => "node", "id" => "fetch"})
    view |> element("#pb-lefttab-library") |> render_click()
    assert has_element?(view, "#library-kind-notes p", ~s({:node, "fetch"}))

    view |> element("#library-kind-notes button") |> render_click()
    assert has_element?(view, "#pb-graph-node-fetch[data-label=Noted]")

    render_hook(view, "undo", %{})
    refute has_element?(view, "#pb-graph-node-fetch[data-label=Noted]")

    view |> element("#pb-kind-library-tab-steps") |> render_click()
    refute has_element?(view, "#library-kind-notes")
    assert has_element?(view, "#pb-kind-library-search")
  end

  test "a tab that draws its own body shares the Library's one search with the other tabs",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)

    for _round <- 1..2 do
      view |> element("#pb-kind-library-tab-notes") |> render_click()

      view
      |> element("#library-kind-notes-search")
      |> render_change(%{"search" => "note"})

      assert has_element?(view, "#library-kind-notes output", "note")
      assert has_element?(view, "#library-kind-notes-search input[value=note]")

      # The table draws its own box before the page takes the tab's body away.
      view |> element("#pb-kind-library-tab-steps") |> render_click()
      refute has_element?(view, "#library-kind-notes-search")
      assert has_element?(view, "#pb-kind-library-search input[value=note]")
      assert entries(view) == []
      search(view, "http")
      assert entries(view) == ["steps:http"]

      view |> element("#pb-kind-library-tab-notes") |> render_click()
      assert has_element?(view, "#library-kind-notes output", "http")
    end
  end

  test "a tab's module says what the Inspector's head shows of the chosen part, under its name",
       %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    view |> element("#pb-lefttab-inspector") |> render_click()
    assert has_element?(view, "#pb-kind-inspector-head", "Workflow")
    refute has_element?(view, "#pb-kind-inspector-line")

    render_hook(view, "select", %{"type" => "node", "id" => "fetch"})
    assert has_element?(view, "#pb-kind-inspector-line", "Fetches · fetch")
    assert has_element?(view, ~s(#pb-kind-inspector-head path[d="M4 12h16"]))
    assert has_element?(view, "#pb-kind-inspector-name[data-rename-id=fetch]")
    refute has_element?(view, "#pb-kind-inspector-head", "Step")
  end

  describe "the read" do
    test "hands the data layer the tab's entries, the first tab's when it names none" do
      palette = MishkaCmsBuilderWeb.Live.KindParts.palette(LibraryKind, %{actor: nil})

      read = fn args ->
        LibraryEntry
        |> Ash.Query.for_read(:read, args)
        |> Ash.read!(page: false)
        |> Enum.map(& &1.id)
      end

      assert read.(%{palette: palette, tab: "triggers"}) ==
               ~w(triggers:form triggers:timer triggers:urgent)

      assert read.(%{palette: palette}) == read.(%{palette: palette, tab: "gone"})
      assert hd(read.(%{palette: palette})) == "steps:http"
      assert read.(%{}) == []
    end
  end

  defp count_nodes(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("[data-testid=graph-node]")
    |> Enum.count()
  end
end
