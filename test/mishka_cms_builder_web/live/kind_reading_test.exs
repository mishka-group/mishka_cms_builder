# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindReadingTest do
  @moduledoc """
  A document its own kind cannot read (`MishkaCmsBuilder.KindReading`): Apply in the Code view and
  an agent's whole document are refused with a sentence and leave the session as it was, and a
  session that holds one all the same opens, says so in the Audit and is mended there.
  """
  use MishkaCmsBuilder.LiveCase

  import ExUnit.CaptureLog

  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.States.EditorSessionState
  alias MishkaCmsBuilder.Test.StrictKind

  @path "/admin/dashboard/runtime/builder/test.strict/s1"
  @broken %{"kind" => "rename", "id" => "fetch", "label" => "7"}

  setup do
    {:ok, _written} =
      Event.write(%{
        name: StrictKind.Plugin,
        event: "builder:kinds",
        extension: :mishka_installer,
        status: :started
      })

    :ok = EventHandler.do_compile("builder:kinds", :start, false)

    on_exit(fn ->
      Event.unregister(:name, StrictKind.Plugin, false)

      for token <- EditorSessionState.tokens(),
          match?({:ok, _session}, DocumentSession.fetch(token)),
          do: DocumentSession.close(token)
    end)
  end

  defp session do
    [session] =
      for token <- EditorSessionState.tokens(),
          {:ok, %{kind: StrictKind} = session} <- [DocumentSession.fetch(token)],
          do: session

    session
  end

  defp broken(session) do
    data = session.document_module.dump(session.document)

    %{
      data
      | nodes: Enum.map(data.nodes, &if(&1.id == "fetch", do: %{&1 | label: "7"}, else: &1))
    }
  end

  defp label(session), do: Enum.find(session.document.nodes, &(&1.id == "fetch")).label

  test "Apply refuses it with a sentence, and the session and every next page stay", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path <> "?view=code")
    before = session()

    log =
      capture_log(fn ->
        html = render_hook(view, "code_apply", %{"text" => Jason.encode!(broken(before))})
        assert html =~ "This cannot be read"
      end)

    assert log =~ "StrictKind"
    refute log =~ "Save the order"
    assert session().document == before.document
    assert session().past == before.past

    assert {:ok, again, _html} = live(conn, @path)
    refute render(again) =~ "cannot be checked"
  end

  test "an agent's whole document is refused the same way, on a dry run too", %{conn: conn} do
    {:ok, _view, _html} = live(conn, @path)
    before = session()
    replace = [%{"kind" => "replace", "graph" => broken(before)}]

    capture_log(fn ->
      assert {:error, "This cannot be read" <> _said} =
               DocumentSession.dry_run(before.token, replace, agent: "Claude Code")

      assert {:error, "This cannot be read" <> _said} =
               DocumentSession.apply_ops(before.token, replace, "Draft", agent: "Claude Code")
    end)

    assert session().document == before.document
  end

  test "a session that holds one opens, says it, and takes the last saved draft", %{conn: conn} do
    {:ok, view, _html} = live(conn, @path)
    saved = label(session())

    ref =
      :telemetry_test.attach_event_handlers(self(), [[:mishka_cms, :builder, :kind, :unreadable]])

    capture_log(fn ->
      assert {:ok, _held} = DocumentSession.apply_op(session().token, @broken)
      assert render(view)
      assert {:ok, again, _html} = live(conn, @path)
      assert_received {_event, ^ref, %{count: 1}, %{kind: StrictKind, callback: :problems}}

      again |> element("#pb-rail-audit") |> render_click()
      audit_read(again)
      assert has_element?(again, "#pb-kind-checks", "This draft cannot be checked")

      render_hook(again, "audit_fix", %{"rule" => "unreadable", "fix" => "saved", "targets" => ""})

      assert label(session()) == saved
      audit_read(again)
      refute has_element?(again, "#pb-kind-checks", "This draft cannot be checked")
    end)
  end

  test "an undo mends it as well", %{conn: conn} do
    {:ok, _view, _html} = live(conn, @path)
    saved = label(session())

    capture_log(fn ->
      assert {:ok, _held} = DocumentSession.apply_op(session().token, @broken)
      {:ok, again, _html} = live(conn, @path)
      render_hook(again, "undo", %{})
      assert label(session()) == saved
    end)
  end
end
