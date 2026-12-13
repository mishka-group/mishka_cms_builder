# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.AgentHeexTest do
  @moduledoc """
  An agent never gets Elixir of its own into a page, a template or a snippet
  (`MishkaCmsBuilder.AgentHeex`): through `builder:snippet:create`, `builder:template:create`
  and `builder:document:apply` (its dry run too), each of six ways to run code is refused in both
  HEEx forms, with a sentence that names it, and nothing is written. What the runtime offers every
  template still works, an expression a person wrote may be moved, a person's own snippet follows
  the page rules, and with page code off a person's snippet is held as an agent's.

  `async: false` — the `:page_code` switch is the application's environment.
  """
  use MishkaCmsCore.DataCase, async: false

  import MishkaCmsCore.Test.Factory

  alias MishkaCmsBuilder.{AgentAccess, AgentDocument, AgentHeex, EditorSession, HistoryEvent}
  alias MishkaCmsBuilder.Snippet
  alias MishkaCmsCore.Runtime.Authoring.Drafts

  require Ash.Query

  @moduletag :capture_log

  @agent %{shared: %{hub: %{client_name: "Claude Code"}}}

  @calls [
    {~S|System.cmd("id", [])|, "System.cmd/2"},
    {~S|File.read!("/etc/passwd")|, "File.read!/1"},
    {~S|:os.cmd(~c"id")|, ":os.cmd/1"},
    {~S|Code.eval_string("1 + 1")|, "Code.eval_string/1"},
    {~S|apply(System, :cmd, ["id", []])|, "apply/3"},
    {~S|Kernel.send(self(), :hi)|, "Kernel.send/2"}
  ]

  @attacks for {code, call} <- @calls,
               {form, heex} <- [
                 eex: "<p><%= #{code} %></p>",
                 braces: "<p>{#{code}}</p>"
               ],
               do: %{code: code, call: call, form: form, heex: heex}

  setup do
    site = create_site!()

    page =
      create_page!(
        site_id: site.id,
        template: ~S|<div id="root"><h1>Contact Us</h1><p>{String.upcase("hi")}</p></div>|
      )

    admin = create_user_with_permissions!(["admin:dashboard:runtime:page"], site_id: site.id)
    {:ok, _on} = AgentAccess.turn_on(:page, page, admin)

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          do: EditorSession.close(token)
    end)

    %{site: site, page: page, admin: admin}
  end

  defp call(action, args, actor, tenant) do
    AgentDocument
    |> Ash.ActionInput.for_action(action, args, actor: actor, tenant: tenant, context: @agent)
    |> Ash.run_action()
  end

  defp snippet(input, actor, site, context) do
    Snippet
    |> Ash.Changeset.for_create(
      :create,
      Map.merge(%{name: "Hero", section: :page}, input),
      actor: actor,
      tenant: site.id,
      context: context
    )
    |> Ash.create()
  end

  defp root_id(page, admin, site) do
    {:ok, document} = call(:read_document, %{source: "page", id: page.id}, admin, site.id)
    [_, id] = Regex.run(~r/<div[^>]* data-node-id="(n[a-z0-9]{8})"/, document.heex)
    id
  end

  defp insert(page, admin, site, heex, more \\ %{}) do
    ops = [%{"kind" => "insert", "template" => heex, "parent_id" => root_id(page, admin, site)}]

    call(
      :apply_ops,
      Map.merge(%{source: "page", id: page.id, label: "Agent section", ops: ops}, more),
      admin,
      site.id
    )
  end

  defp history_rows(site, page) do
    HistoryEvent
    |> Ash.Query.filter(source_id == ^page.id)
    |> Ash.read!(authorize?: false, tenant: site.id)
  end

  defp names?(error, call), do: Exception.message(error) =~ call

  defp snippet_names(site),
    do: Snippet |> Ash.read!(authorize?: false, tenant: site.id) |> Enum.map(& &1.name)

  defp page_code(value) do
    previous = Application.get_env(:mishka_cms_core, :page_code)
    Application.put_env(:mishka_cms_core, :page_code, value)

    on_exit(fn ->
      case previous do
        nil -> Application.delete_env(:mishka_cms_core, :page_code)
        previous -> Application.put_env(:mishka_cms_core, :page_code, previous)
      end
    end)
  end

  describe "what a template may hold" do
    test "assigns, :if and :for, strings, the runtime's helpers and JS" do
      for heex <- [
            ~S|<h1>{@title}</h1>|,
            ~S|<ul><li :for={item <- @items} :if={@show}>{item.name} {@form[:email]}</li></ul>|,
            ~S|<p class={"note #{@tone}"}>{t("Hello")} {length(@items) + 1}</p>|,
            ~S|<a href={site_path("/:lang/about", @lang)}>{@a && @b}</a>|,
            ~S|<button phx-click={JS.push("go")}>Go</button>|,
            ~S|<%= if @signed_in do %><b>Hi</b><% else %><i>Sign in</i><% end %>|
          ] do
        assert AgentHeex.check(heex) == :ok, heex
      end
    end

    test "every call outside them is refused with the expression and what it calls" do
      for %{code: code, call: call, heex: heex} <- @attacks do
        assert {:error, sentence} = AgentHeex.check(heex)
        assert sentence =~ code
        assert sentence =~ call
      end
    end

    test "a remote component, a module as a value, @socket and a cond arm are refused" do
      for heex <- [
            ~S|<System.halt />|,
            ~S|<p :for={m <- [:erlang]}>{m.halt}</p>|,
            ~S|<p>{@socket.endpoint}</p>|,
            ~S|<p>{@run.()}</p>|,
            ~S|<p>{Enum.map(@items, &System.cmd(&1, []))}</p>|,
            ~S|<%= cond do %><% System.halt() -> %>x<% end %>|
          ] do
        assert {:error, _sentence} = AgentHeex.check(heex), heex
      end
    end

    test "an expression the document already held is not asked again" do
      before = ~S|<div><p>{String.upcase("hi")}</p></div>|

      assert AgentHeex.check(
               ~S|<div><p>{String.upcase("hi")}</p><b>{String.upcase("hi")}</b></div>|,
               before
             ) ==
               :ok

      assert {:error, _sentence} =
               AgentHeex.check(
                 ~S|<div><p>{String.upcase("hi")}</p>{String.downcase("x")}</div>|,
                 before
               )
    end
  end

  describe "builder:snippet:create by an agent" do
    test "refuses each call in both forms, names it, and saves nothing", %{
      admin: admin,
      site: site
    } do
      for %{call: call, heex: heex} <- @attacks do
        assert {:error, %Ash.Error.Invalid{} = error} =
                 snippet(%{source: heex}, admin, site, @agent)

        assert names?(error, call)
      end

      assert snippet_names(site) == []
    end

    test "saves what the runtime offers every template", %{admin: admin, site: site} do
      assert {:ok, _snippet} =
               snippet(%{source: ~S|<h2 :if={@show}>{t("Hi")}</h2>|}, admin, site, @agent)
    end
  end

  describe "builder:template:create" do
    test "refuses each call in both forms, names it, and saves nothing", %{
      admin: admin,
      site: site
    } do
      for %{call: call, heex: heex} <- @attacks do
        assert {:error, %Ash.Error.Invalid{} = error} =
                 call(
                   :create_template,
                   %{name: "Hero", heex: heex, section: "page"},
                   admin,
                   site.id
                 )

        assert names?(error, call)
      end

      assert snippet_names(site) == []
    end

    test "with no hub context it is still an agent's", %{admin: admin, site: site} do
      assert {:error, %Ash.Error.Invalid{}} =
               AgentDocument
               |> Ash.ActionInput.for_action(
                 :create_template,
                 %{name: "Hero", heex: ~S|<p>{System.cmd("id", [])}</p>|, section: "page"},
                 actor: admin,
                 tenant: site.id
               )
               |> Ash.run_action()
    end
  end

  describe "builder:document:apply" do
    test "refuses each call in both forms, in a dry run and for real, and writes nothing", %{
      page: page,
      admin: admin,
      site: site
    } do
      for %{call: call, heex: heex} <- @attacks, dry_run <- [true, false] do
        assert {:error, error} = insert(page, admin, site, heex, %{dry_run: dry_run})
        assert names?(error, call)
      end

      assert Drafts.list("page", page, admin) == []
      assert history_rows(site, page) == []
    end

    test "a refused run leaves the session as it was", %{page: page, admin: admin, site: site} do
      {:ok, before} = call(:read_document, %{source: "page", id: page.id}, admin, site.id)

      assert {:error, _refused} = insert(page, admin, site, ~S|<p>{System.cmd("id", [])}</p>|)

      assert {:ok, %{heex: heex}} =
               call(:read_document, %{source: "page", id: page.id}, admin, site.id)

      assert heex == before.heex
    end

    test "inserts what the runtime offers, and copies what a person wrote", %{
      page: page,
      admin: admin,
      site: site
    } do
      assert {:ok, %{draft_id: draft_id}} =
               insert(
                 page,
                 admin,
                 site,
                 ~S|<section><h2>{t("Welcome")}</h2><b>{String.upcase("hi")}</b></section>|
               )

      assert {:ok, draft} = Drafts.get("page", draft_id, admin)
      assert draft.template =~ ~S|t("Welcome")|

      assert {:error, error} = insert(page, admin, site, ~S|<b>{String.downcase("hi")}</b>|)
      assert names?(error, "String.downcase/1")
    end
  end

  describe "a person" do
    test "saves a snippet with any code that compiles while page code is on", %{
      admin: admin,
      site: site
    } do
      assert {:ok, _snippet} =
               snippet(%{source: ~S|<p>{System.cmd("id", [])}</p>|}, admin, site, %{})
    end

    test "with page code off, is held as an agent is, and the Save box says why", %{
      admin: admin,
      site: site
    } do
      page_code(:off)

      assert {:error, error} =
               snippet(%{source: ~S|<p>{System.cmd("id", [])}</p>|}, admin, site, %{})

      assert names?(error, "System.cmd/2")

      assert Snippet.refuse(%{"name" => "Hero", "source" => ~S|<p>{File.read!("/x")}</p>|}) =~
               "File.read!/1"

      assert {:ok, _snippet} = snippet(%{source: ~S|<h2>{@title}</h2>|}, admin, site, %{})
    end
  end
end
