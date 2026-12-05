# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BuilderLive.RoadmapNoticeTest do
  @moduledoc """
  Neither the Assistant nor the Audit tab carries a roadmap notice or sample content. With no AI
  backend the Assistant says no assistant is connected; the Audit lists only what is true of the
  page and offers only fixes that can be made.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Test.AiBackendStub

  @unlabelled_link ~s(<div id="root"><h1>T</h1><a href="/x"></a></div>)

  @bare_form ~s(<div id="root"><.form :let={f} id="contact-form" as={:contact} for={assigns[:contact_form]} phx-change="contact_validate" phx-submit="contact_submit"><input name={f[:email].name} /></.form></div>)

  defp demo_data(enabled?) do
    Application.put_env(:mishka_cms_builder, :demo_data, enabled?)
    on_exit(fn -> Application.delete_env(:mishka_cms_builder, :demo_data) end)
  end

  defp real_backend do
    Application.put_env(:mishka_cms_builder, :ai_backend, AiBackendStub)
    AiBackendStub.answer([])

    on_exit(fn ->
      Application.delete_env(:mishka_cms_builder, :ai_backend)
      Application.delete_env(:mishka_cms_core, :test_ai_answer)
    end)
  end

  defp open_assistant(conn, page) do
    {:ok, view, _html} = open_builder(conn, page)
    view |> element("#pb-rail-assistant") |> render_click()
    view
  end

  describe "the Assistant tab" do
    test "with no backend it says no assistant is connected: no chat, no input, no notice", %{
      conn: conn,
      page: page
    } do
      demo_data(true)
      view = open_assistant(conn, page)

      assert has_element?(view, "#pb-kind-assistant", "No assistant is connected")
      refute has_element?(view, "#pb-ai-form")
      refute has_element?(view, "#pb-ai-roadmap")
      refute has_element?(view, "#pb-ai-msg-0")
      refute render(view) =~ "on our roadmap"
    end

    test "with a backend it is the conversation, with no sample and no notice", %{
      conn: conn,
      page: page
    } do
      demo_data(true)
      real_backend()
      view = open_assistant(conn, page)

      refute has_element?(view, "#pb-kind-assistant")
      refute has_element?(view, "#pb-ai-roadmap")
      refute has_element?(view, "#pb-ai-msg-0")

      view |> form("#pb-ai-form", %{"prompt" => "tighten the spacing"}) |> render_submit()

      assert has_element?(view, "#pb-ai-msg-0")
    end

    test "the sample entries themselves are untouched", %{conn: conn, page: page} do
      demo_data(true)
      _view = open_assistant(conn, page)

      assert Enum.all?(MishkaCmsBuilder.Demo.messages(), & &1.demo?)
    end
  end

  describe "the Audit tab" do
    test "carries no roadmap notice and draws no sample finding", %{conn: conn, page: page} do
      demo_data(true)
      {:ok, view, _html} = open_builder(conn, page)
      open_audit(view)

      refute has_element?(view, "#pb-audit-roadmap")
      refute has_element?(view, "[data-role=pb-sample-badge]")
      refute render(view) =~ "on our roadmap"
      refute render(view) =~ "Low contrast on muted text"
    end

    test "with no backend a finding the assistant would mend offers Show me, never a disabled Fix",
         %{conn: conn, site: site} do
      demo_data(false)
      page = create_page!(site_id: site.id, template: @unlabelled_link)
      {:ok, view, _html} = open_builder(conn, page)
      open_audit(view)

      assert render(view) =~ "Link has no visible text"
      refute has_element?(view, ~s|button[data-rule="link-text"]|)
      refute has_element?(view, "#pb-audit button[disabled]")
      assert has_element?(view, "#pb-audit [id$=-show]", "Show me")
    end

    test "with a backend the same finding offers Ask the assistant, which hands it over", %{
      conn: conn,
      site: site
    } do
      demo_data(false)
      real_backend()
      page = create_page!(site_id: site.id, template: @unlabelled_link)
      {:ok, view, _html} = open_builder(conn, page)
      open_audit(view)

      fix = ~s|button[data-rule="link-text"]|

      assert has_element?(view, "#{fix}[phx-click=audit_fix]", "Ask the assistant")

      view |> element(fix) |> render_click()

      assert has_element?(view, "#pb-ai-form")
      assert_receive {:asked, _prompt, _opts}
    end

    test "a Forms finding is mended by the editor itself, so its Fix needs no backend", %{
      conn: conn,
      site: site
    } do
      demo_data(false)
      page = create_page!(site_id: site.id, template: @bare_form)
      {:ok, view, _html} = open_builder(conn, page)
      open_audit(view)

      fix = ~s|button[data-rule="form-no-submit"]|

      assert has_element?(view, "#{fix}[phx-click=audit_fix]:not([disabled])")
      refute node_with_tag(view, "button")

      view |> element(fix) |> render_click()

      assert node_with_tag(view, "button")
      refute has_element?(view, "#pb-ai-form")
    end
  end
end
