# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindResumeTest do
  @moduledoc """
  A session an admin left open is found again on their return (`DocumentSession.resume/3`), and
  catches up with the record when someone saved it after the session's last save: the kind's
  `load/1` says when (`saved_at`), on `MishkaCmsBuilder.Test.KeptKind`.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.EditorSession.Keeper
  alias MishkaCmsBuilder.Test.KeptKind

  @kept "/admin/dashboard/runtime/builder/test.kept/aba"

  setup do
    {:ok, _} =
      Event.write(%{
        name: KeptKind.Plugin,
        event: "builder:kinds",
        extension: :mishka_installer,
        status: :started
      })

    :ok = EventHandler.do_compile("builder:kinds", :start, false)
    on_exit(fn -> Event.unregister(:name, KeptKind.Plugin, false) end)
    on_exit(fn -> KeptKind.Document.forget("aba") end)

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)

    Process.register(self(), KeptKind.Document.waiter())
    :ok
  end

  defp renamed(view, token, label) do
    {:ok, _session} =
      DocumentSession.apply_op(token, %{"kind" => "rename", "id" => "fetch", "label" => label},
        actor: live_assigns(view).current_user
      )

    render_async(view)
    assert_receive {:saved, "aba", _document}
  end

  defp kept_tokens do
    for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
        match?({:ok, %{section: "test.kept"}}, DocumentSession.fetch(token)),
        do: token
  end

  defp stored(token), do: elem(DocumentSession.fetch(token), 1)

  defp leave(view) do
    ref = Process.monitor(view.pid)
    GenServer.stop(view.pid)
    assert_receive {:DOWN, ^ref, :process, _pid, _reason}
  end

  defp shows?(view, label), do: has_element?(view, "#pb-graph-node-fetch", label)

  test "takes the draft another admin saved after it (A, then B, then A again)", %{
    conn: conn,
    site: site
  } do
    {:ok, a, _html} = live(conn, @kept)
    [token] = kept_tokens()
    renamed(a, token, "From A")
    leave(a)

    other = narrow_conn(site, ["admin:dashboard:runtime:page"])
    {:ok, b, _html} = live(other, @kept)
    assert shows?(b, "From A")
    [b_token] = kept_tokens() -- [token]
    renamed(b, b_token, "From B")
    leave(b)

    {:ok, back, _html} = live(conn, @kept)
    assert Enum.sort(kept_tokens()) == Enum.sort([token, b_token])
    assert shows?(back, "From B")
    refute stored(token).dirty?
    refute_receive {:saved, "aba", _document}
  end

  test "a session with unsaved changes takes the newer draft as one undo step", %{
    conn: conn,
    site: site
  } do
    {:ok, a, _html} = live(conn, @kept)
    [token] = kept_tokens()
    leave(a)

    {:ok, _session} =
      DocumentSession.apply_op(token, %{
        "kind" => "rename",
        "id" => "fetch",
        "label" => "Unsaved A"
      })

    other = narrow_conn(site, ["admin:dashboard:runtime:page"])
    {:ok, b, _html} = live(other, @kept)
    [b_token] = kept_tokens() -- [token]
    renamed(b, b_token, "From B")
    leave(b)

    {:ok, back, _html} = live(conn, @kept)
    assert shows?(back, "From B")

    render_hook(back, "undo", %{})
    assert shows?(back, "Unsaved A")
  end

  test "an older session's save is refused, keeps its edits, and the record keeps the newer draft",
       %{conn: conn, site: site} do
    {:ok, a, _html} = live(conn, @kept)
    [token] = kept_tokens()

    other = narrow_conn(site, ["admin:dashboard:runtime:page"])
    {:ok, b, _html} = live(other, @kept)
    [b_token] = kept_tokens() -- [token]
    renamed(b, b_token, "From B")

    {:ok, _session} =
      DocumentSession.apply_op(token, %{"kind" => "rename", "id" => "fetch", "label" => "From A"})

    render_async(a)
    assert_receive {:refused, "aba", _document}

    assert has_text?(
             a,
             "#pb-kind-saved",
             "Not saved: Someone saved a newer draft; reload to see it."
           )

    assert stored(token).dirty?
    assert shows?(a, "From A")
    assert label(KeptKind.Document.load(%{id: "aba"})) == "From B"

    leave(a)
    {:ok, back, _html} = live(conn, @kept)
    assert shows?(back, "From B")
    renamed(back, token, "From A again")
    assert label(KeptKind.Document.load(%{id: "aba"})) == "From A again"

    render_hook(back, "undo", %{})
    render_hook(back, "undo", %{})
    assert shows?(back, "From A")
  end

  defp dirty(token, label) do
    {:ok, _session} =
      DocumentSession.apply_op(token, %{"kind" => "rename", "id" => "fetch", "label" => label})
  end

  test "a writer's unsaved session takes another writer's saved script with its own actor, and saves after",
       %{conn: conn, site: site} do
    {:ok, a, _html} = live(conn, @kept)
    [token] = kept_tokens()
    boss_id = live_assigns(a).current_user.id
    leave(a)
    dirty(token, "Unsaved A")

    writer = narrow_conn(site, ["admin:dashboard:runtime:page", "admin:dashboard:runtime:script"])
    {:ok, b, _html} = live(writer, @kept)
    [b_token] = kept_tokens() -- [token]
    renamed(b, b_token, "Lua from B")
    leave(b)

    {:ok, back, _html} = live(conn, @kept)
    assert_receive {:checked, :replace, %{actor: %{id: ^boss_id}, catch_up: true}}
    assert shows?(back, "Lua from B")

    renamed(back, token, "Saved A")
    assert label(KeptKind.Document.load(%{id: "aba"})) == "Saved A"
  end

  test "an unsaved session of someone who may not write scripts still takes a saved script, and saves after",
       %{conn: conn, site: site} do
    reader = narrow_conn(site, ["admin:dashboard:runtime:page"])
    {:ok, a, _html} = live(reader, @kept)
    [token] = kept_tokens()
    leave(a)
    dirty(token, "Unsaved A")

    {:ok, b, _html} = live(conn, @kept)
    [b_token] = kept_tokens() -- [token]
    renamed(b, b_token, "Lua from B")
    leave(b)

    {:ok, back, _html} = live(reader, @kept)
    assert shows?(back, "Lua from B")
    assert flashes(back) == ""

    renamed(back, token, "Saved A")
    assert label(KeptKind.Document.load(%{id: "aba"})) == "Saved A"

    render_hook(back, "undo", %{})
    render_hook(back, "undo", %{})
    assert shows?(back, "Unsaved A")
  end

  test "a catch-up the kind refuses says why on the page and leaves the unsaved edits", %{
    conn: conn
  } do
    {:ok, a, _html} = live(conn, @kept)
    [token] = kept_tokens()
    leave(a)
    dirty(token, "Unsaved A")

    {:ok, %{document: document}} = KeptKind.Document.load(%{id: "aba"})
    never = %{document | nodes: Enum.map(document.nodes, &rename(&1, "fetch", "Never"))}
    :persistent_term.put({KeptKind.Document, "aba"}, {never, DateTime.utc_now(), 7})

    {:ok, back, _html} = live(conn, @kept)
    assert shows?(back, "Unsaved A")
    assert flashes(back) =~ "could not be brought in beside your unsaved changes"
    assert flashes(back) =~ "No step is ever named Never."
    assert stored(token).dirty?
  end

  defp rename(%{id: id} = node, id, label), do: %{node | label: label}
  defp rename(node, _id, _label), do: node

  test "a record written by something other than a draft save leaves the session's edits alone",
       %{conn: conn} do
    {:ok, a, _html} = live(conn, @kept)
    [token] = kept_tokens()
    renamed(a, token, "From A")
    leave(a)

    {:ok, _session} =
      DocumentSession.apply_op(token, %{
        "kind" => "rename",
        "id" => "fetch",
        "label" => "Unsaved A"
      })

    {document, _saved_at, stamp} = :persistent_term.get({KeptKind.Document, "aba"})
    later = DateTime.add(DateTime.utc_now(), 60)
    :persistent_term.put({KeptKind.Document, "aba"}, {document, later, stamp})

    {:ok, back, _html} = live(conn, @kept)
    assert shows?(back, "Unsaved A")
    renamed(back, token, "Saved A")
    assert label(KeptKind.Document.load(%{id: "aba"})) == "Saved A"
  end

  defp label({:ok, %{document: document}}),
    do: Enum.find_value(document.nodes, &(&1.id == "fetch" && &1.label))

  test "a change whose save ends while the page opens again is kept, on the page and in the record",
       %{conn: conn} do
    {:ok, a, _html} = live(conn, @kept)
    [token] = kept_tokens()
    renamed(a, token, "From A")
    leave(a)
    page = get(conn, @kept)

    KeptKind.Document.after_next_load("aba", fn ->
      dirty(token, "Saved while it opens")
      {:ok, _saved, _session} = Keeper.keep(token, &save/1, :infinity, DocumentSession)
    end)

    {:ok, back, _html} = live(page)
    assert shows?(back, "Saved while it opens")
    assert [_step | _older] = stored(token).past
    assert label(KeptKind.Document.load(%{id: "aba"})) == "Saved while it opens"

    renamed(back, token, "And the next")
    assert label(KeptKind.Document.load(%{id: "aba"})) == "And the next"
  end

  defp save(session), do: DocumentSession.save(session, %{id: session.resource_id, actor: nil})

  test "a session no one wrote after goes on with its history", %{conn: conn} do
    {:ok, a, _html} = live(conn, @kept)
    [token] = kept_tokens()
    renamed(a, token, "From A")
    leave(a)

    {:ok, back, _html} = live(conn, @kept)
    assert shows?(back, "From A")
    assert [_step] = stored(token).past
  end
end
