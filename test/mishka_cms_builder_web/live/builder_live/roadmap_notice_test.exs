# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.BuilderLive.RoadmapNoticeTest do
  @moduledoc """
  The Assistant tab says, in a roadmap notice, when what it shows is sample content or when the
  part behind it is not connected yet. The Audit tab never does: it lists only what is true of the
  page, and offers only fixes that can be made.
  """
  use MishkaCmsBuilder.LiveCase

  alias MishkaCmsBuilder.Test.AiBackendStub

  @assistant_title "The AI Assistant is not available yet"
  @assistant_sample "The conversation below is a sample of how it will work."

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

  defp notice_text(view, id), do: view |> element("##{id}") |> render() |> text_of()

  defp text_of(html), do: html |> LazyHTML.from_fragment() |> LazyHTML.text()

  describe "the Assistant tab" do
    test "sample messages bring the notice, with the sentence about the sample", %{
      conn: conn,
      page: page
    } do
      demo_data(true)
      view = open_assistant(conn, page)

      assert has_element?(view, "#pb-ai-roadmap[role=note]")
      assert has_element?(view, "#pb-ai-roadmap", @assistant_title)
      assert notice_text(view, "pb-ai-roadmap") =~ "This part of the editor is on our roadmap."
      assert notice_text(view, "pb-ai-roadmap") =~ @assistant_sample
    end

    test "the sample thread names Shahryar Tavakkoli, with ST on the avatar", %{
      conn: conn,
      page: page
    } do
      demo_data(true)
      view = open_assistant(conn, page)

      assert has_element?(view, "#pb-ai-msg-1", "Shahryar Tavakkoli")
      assert has_element?(view, "#pb-ai-msg-3", "Shahryar Tavakkoli")
      assert view |> element("#pb-ai-msg-1 > span") |> render() |> text_of() =~ "ST"

      refute render(view) =~ "Sara"
      refute render(view) =~ "Hadid"
    end

    test "the Echo stub with no sample brings the notice, ending after the roadmap sentence", %{
      conn: conn,
      page: page
    } do
      demo_data(false)
      view = open_assistant(conn, page)

      assert has_element?(view, "#pb-ai-roadmap", @assistant_title)
      assert notice_text(view, "pb-ai-roadmap") =~ "This part of the editor is on our roadmap."
      refute notice_text(view, "pb-ai-roadmap") =~ "sample"
      refute has_element?(view, "#pb-ai-msg-0")
    end

    test "a real backend and no sample leave no notice", %{conn: conn, page: page} do
      demo_data(false)
      real_backend()
      view = open_assistant(conn, page)

      refute has_element?(view, "#pb-ai-roadmap")
      refute render(view) =~ @assistant_title
    end

    test "a real backend still shows the notice while the sample thread does", %{
      conn: conn,
      page: page
    } do
      demo_data(true)
      real_backend()
      view = open_assistant(conn, page)

      assert notice_text(view, "pb-ai-roadmap") =~ @assistant_sample
    end

    test "a real conversation takes the sample and its sentence away, and the notice goes with a real backend",
         %{conn: conn, page: page} do
      demo_data(true)
      real_backend()
      view = open_assistant(conn, page)
      assert has_element?(view, "#pb-ai-roadmap")

      view |> form("#pb-ai-form", %{"prompt" => "tighten the spacing"}) |> render_submit()

      refute has_element?(view, "#pb-ai-roadmap")
    end

    test "a real conversation on the Echo stub keeps the notice, without the sample sentence", %{
      conn: conn,
      page: page
    } do
      demo_data(true)
      view = open_assistant(conn, page)
      assert notice_text(view, "pb-ai-roadmap") =~ @assistant_sample

      view |> form("#pb-ai-form", %{"prompt" => "tighten the spacing"}) |> render_submit()

      assert has_element?(view, "#pb-ai-roadmap", @assistant_title)
      refute notice_text(view, "pb-ai-roadmap") =~ "sample"
    end

    test "the sample is still there: the flag and the entries are untouched", %{
      conn: conn,
      page: page
    } do
      demo_data(true)
      view = open_assistant(conn, page)

      assert has_element?(view, "#pb-ai-msg-0")
      assert has_element?(view, "#pb-ai-msg-4")
      assert render(view) =~ "Make the header sticky and reduce its height a bit"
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
