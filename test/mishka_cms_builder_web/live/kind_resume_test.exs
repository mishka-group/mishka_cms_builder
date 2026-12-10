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
      DocumentSession.apply_op(token, %{"kind" => "rename", "id" => "fetch", "label" => label})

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

    assert a
           |> has_element?(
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
