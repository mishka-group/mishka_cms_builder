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

  defp renamed(view, label) do
    {:ok, _session} =
      DocumentSession.apply_op(held_session(view).token, %{
        "kind" => "rename",
        "id" => "fetch",
        "label" => label
      })

    render_async(view)
    assert_receive {:saved, "aba", _document}
  end

  defp held_session(view), do: :sys.get_state(view.pid).socket.assigns.session

  defp leave(view) do
    ref = Process.monitor(view.pid)
    GenServer.stop(view.pid)
    assert_receive {:DOWN, ^ref, :process, _pid, _reason}
  end

  defp fetch_label(view),
    do: MishkaCmsBuilder.Graph.get(held_session(view).document, "fetch").label

  test "takes the draft another admin saved after it (A, then B, then A again)", %{
    conn: conn,
    site: site
  } do
    {:ok, a, _html} = live(conn, @kept)
    renamed(a, "From A")
    token = held_session(a).token
    leave(a)

    other = narrow_conn(site, ["admin:dashboard:runtime:page"])
    {:ok, b, _html} = live(other, @kept)
    assert fetch_label(b) == "From A"
    renamed(b, "From B")
    leave(b)

    {:ok, back, _html} = live(conn, @kept)
    assert held_session(back).token == token
    assert fetch_label(back) == "From B"
    refute held_session(back).dirty?
    refute_receive {:saved, "aba", _document}
  end

  test "a session with unsaved changes takes the newer draft as one undo step", %{
    conn: conn,
    site: site
  } do
    {:ok, a, _html} = live(conn, @kept)
    token = held_session(a).token
    leave(a)

    {:ok, _session} =
      DocumentSession.apply_op(token, %{
        "kind" => "rename",
        "id" => "fetch",
        "label" => "Unsaved A"
      })

    other = narrow_conn(site, ["admin:dashboard:runtime:page"])
    {:ok, b, _html} = live(other, @kept)
    renamed(b, "From B")
    leave(b)

    {:ok, back, _html} = live(conn, @kept)
    assert fetch_label(back) == "From B"

    render_hook(back, "undo", %{})
    assert fetch_label(back) == "Unsaved A"
  end

  test "a session no one wrote after goes on with its history", %{conn: conn} do
    {:ok, a, _html} = live(conn, @kept)
    renamed(a, "From A")
    leave(a)

    {:ok, back, _html} = live(conn, @kept)
    assert fetch_label(back) == "From A"
    assert [_step] = held_session(back).past
  end
end
