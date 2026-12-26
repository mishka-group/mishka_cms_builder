# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.AgentDocumentTest do
  @moduledoc """
  The editor's tools for an agent (`MishkaCmsBuilder.AgentDocument`): an agent reads a page,
  layout or component as HEEx with node ids, edits a draft through the editor's own funnel, goes
  back to one of its own changes, and saves a template. Every call is the editor page's: the same
  permission, the same site, and a draft only, never what visitors see; and only on a document a
  person turned agents on for (`MishkaCmsBuilder.AgentAccess`).
  """
  use MishkaCmsCore.DataCase
  use ExUnit.Case, async: false

  import MishkaCmsCore.Test.Factory
  import MishkaCmsCore.Test.Installer, only: [register!: 2]

  alias MishkaCmsBuilder.{
    AgentAccess,
    AgentDocument,
    EditorSession,
    History,
    HistoryEvent,
    Snippet
  }

  alias MishkaCmsBuilder.Test.Plugins.BuilderDraftPausePlugin
  alias MishkaCmsCore.Agent.{Operation, Receipts}
  alias MishkaCmsCore.Runtime.Authoring.{Drafts, Tree}
  alias MishkaCmsCore.Runtime.Authoring.Tree.Serializer
  alias MishkaCmsCore.Runtime.Page

  require Ash.Query

  @moduletag :capture_log

  @agent %{shared: %{hub: %{client_name: "Claude Code"}}}

  setup do
    {:ok, tree} = Tree.parse(~s(<div id="root"><h1>Contact Us</h1><p>Say hello</p></div>))
    {:ok, template} = Serializer.to_heex(tree)

    site = create_site!()
    page = create_page!(site_id: site.id, template: template)
    admin = create_user_with_permissions!(["admin:dashboard:runtime:page"], site_id: site.id)
    master = create_user_with_permissions!(["*"])
    {:ok, _on} = AgentAccess.turn_on(:page, page, admin)

    on_exit(fn ->
      for token <- MishkaCmsBuilder.States.EditorSessionState.tokens(),
          do: EditorSession.close(token)
    end)

    %{site: site, page: page, admin: admin, master: master}
  end

  defp call(action, args, actor, tenant) do
    AgentDocument
    |> Ash.ActionInput.for_action(action, args, actor: actor, tenant: tenant, context: @agent)
    |> Ash.run_action()
  end

  defp read!(page, actor, tenant, more \\ %{}) do
    {:ok, document} =
      call(:read_document, Map.merge(%{source: "page", id: page.id}, more), actor, tenant)

    document
  end

  defp text_id(document, text),
    do: Enum.find_value(document.texts, &(String.trim(&1.text) == text && &1.node_id))

  defp title_id(document) do
    [_, h1_id] = Regex.run(~r/<h1 data-node-id="(n[a-z0-9]{8})">/, document.heex)
    Enum.find_value(document.texts, &(&1.parent_id == h1_id && &1.node_id))
  end

  defp heading(document, page, actor, tenant, words, more \\ %{}) do
    call(
      :apply_ops,
      Map.merge(
        %{
          source: "page",
          id: page.id,
          label: "Hero title",
          ops: [
            %{"kind" => "set_text", "node_id" => title_id(document), "text" => words}
          ]
        },
        more
      ),
      actor,
      tenant
    )
  end

  defp draft_template(draft_id, actor),
    do: Drafts.get("page", draft_id, actor) |> elem(1) |> Map.fetch!(:template)

  defp live(page), do: Ash.get!(Page, page.id, action: :master_get, authorize?: false)

  defp editor_on(page, actor) do
    MishkaCmsBuilder.States.EditorSessionState.on_draft("page", page.id, nil, actor.id)
  end

  defp history_rows(site, page) do
    HistoryEvent
    |> Ash.Query.filter(source_id == ^page.id)
    |> Ash.read!(authorize?: false, tenant: site.id)
  end

  describe "the declarations" do
    test "the four tools are on the core's agent:operations, each one action of the resource" do
      for {name, action} <- [
            {"builder:document:read", :read_document},
            {"builder:document:apply", :apply_ops},
            {"builder:document:undo", :undo},
            {"builder:template:create", :create_template}
          ] do
        assert %Operation{resource: AgentDocument, action: ^action} = Operation.lookup(name)
        assert Ash.Resource.Info.action(AgentDocument, action).type == :action
      end
    end
  end

  describe "the receipts" do
    setup do
      Receipts.switch(true)
      on_exit(fn -> Receipts.switch(false) end)
    end

    test "an applied change is verified by the agent's history row it wrote", %{
      page: page,
      admin: admin,
      site: site
    } do
      document = read!(page, admin, site.id)

      {{:ok, _answer}, receipt} =
        Receipts.track("builder:document:apply", [actor: admin, site_id: site.id], fn _id ->
          heading(document, page, admin, site.id, "Verified")
        end)

      assert receipt.status == :verified
      assert %{status: :verified, layer: :db} = stage(receipt, :history_row)
    end

    test "a saved template is verified by its row", %{admin: admin, site: site} do
      args = %{name: "Hero", heex: "<section><h2>Hi</h2></section>", section: :page}

      {{:ok, _answer}, receipt} =
        Receipts.track("builder:template:create", [actor: admin, site_id: site.id], fn _id ->
          call(:create_template, args, admin, site.id)
        end)

      assert receipt.status == :verified
      assert %{status: :verified, layer: :db} = stage(receipt, :template_row)
    end
  end

  defp stage(receipt, name), do: Enum.find(receipt.stages, &(&1.name == name))

  describe "builder:document:read" do
    test "answers the document as HEEx with a node id on each element, and its texts", %{
      page: page,
      admin: admin,
      site: site
    } do
      document = read!(page, admin, site.id)

      assert document.heex =~ ~r/<h1 data-node-id="n[a-z0-9]{8}">/
      assert "n" <> _ = text = text_id(document, "Contact Us")
      assert text == title_id(document)
      assert document.draft_id == nil
    end

    test "one part of it, by a node id", %{page: page, admin: admin, site: site} do
      document = read!(page, admin, site.id)
      [_, h1_id] = Regex.run(~r/<h1 data-node-id="(n[a-z0-9]{8})">/, document.heex)

      part = read!(page, admin, site.id, %{node_id: h1_id})

      assert part.heex =~ "Contact Us"
      refute part.heex =~ "Say hello"
    end
  end

  describe "builder:document:apply" do
    test "changes a draft through the editor's funnel, never the live page, and names the agent",
         %{page: page, admin: admin, site: site} do
      document = read!(page, admin, site.id)

      assert {:ok, %{history_id: history_id, draft_id: draft_id}} =
               heading(document, page, admin, site.id, "Welcome")

      assert draft_template(draft_id, admin) =~ "Welcome"
      assert live(page).template == page.template

      row = Ash.get!(HistoryEvent, history_id, authorize?: false, tenant: site.id)

      assert row.author_type == :agent
      assert row.backend == "Claude Code"
      assert row.author_id == admin.id
      assert row.draft_id == draft_id
      assert row.label == "Hero title"
    end

    test "an editor open on the same draft hears the change", %{
      page: page,
      admin: admin,
      site: site
    } do
      {:ok, draft} =
        Drafts.autosave("page", page, page.template, admin, nil, "Mine", nil)

      {:ok, editor} =
        EditorSession.open(%{
          section: "page",
          resource_id: page.id,
          site_id: site.id,
          actor_id: admin.id,
          draft_id: draft.id,
          template: draft.template
        })

      :ok = EditorSession.subscribe(editor.token)
      document = read!(page, admin, site.id, %{draft_id: draft.id})

      assert {:ok, %{draft_id: draft_id}} =
               heading(document, page, admin, site.id, "Hello from an agent", %{
                 draft_id: draft.id
               })

      assert draft_id == draft.id
      assert_receive {:builder_session, token, {:op_applied, :run}}
      assert token == editor.token

      {:ok, seen} = EditorSession.fetch(editor.token)
      assert Serializer.serialize(seen.tree) =~ "Hello from an agent"
    end

    test "a tampered op is refused by Op.build/1, and nothing is written", %{
      page: page,
      admin: admin,
      site: site
    } do
      assert {:error, _refused} =
               call(
                 :apply_ops,
                 %{
                   source: "page",
                   id: page.id,
                   label: "Bad",
                   ops: [%{"kind" => "set_text", "node_id" => "../../etc", "text" => "x"}]
                 },
                 admin,
                 site.id
               )

      assert Drafts.list("page", page, admin) == []
    end

    test "a component is read here, and with nobody in its editor its change is refused", %{
      site: site,
      master: master
    } do
      component = create_component!(site_id: site.id, template: "<b>card</b>")
      {:ok, _on} = AgentAccess.turn_on(:component, component, master)

      assert {:ok, %{heex: heex}} =
               call(:read_document, %{source: "component", id: component.id}, master, site.id)

      assert heex =~ "card"

      assert {:error, _nobody_open} =
               call(
                 :apply_ops,
                 %{source: "component", id: component.id, label: "x", ops: []},
                 master,
                 site.id
               )
    end
  end

  describe "a set_text that names an element" do
    setup %{site: site, admin: admin} do
      page =
        create_page!(
          site_id: site.id,
          template:
            ~s(<div><h1>Contact Us</h1> <a href="/x"><span>Read on</span></a> <p>Say <b>hello</b></p> <hr class="mt-2" /></div>)
        )

      {:ok, _on} = AgentAccess.turn_on(:page, page, admin)
      %{page: page}
    end

    defp element_id(document, tag) do
      [_, id] = Regex.run(~r/<#{tag} data-node-id="(n[a-z0-9]{8})"/, document.heex)
      id
    end

    defp edit(ops, ctx, dry_run) do
      args = %{source: "page", id: ctx.page.id, label: "Edited", ops: ops, dry_run: dry_run}
      call(:apply_ops, args, ctx.admin, ctx.site.id)
    end

    test "changes its one text, however deep, tried and made", ctx do
      document = read!(ctx.page, ctx.admin, ctx.site.id)

      ops =
        for {tag, words} <- [{"h1", "Write to us"}, {"a", "More"}],
            do: %{"kind" => "set_text", "node_id" => element_id(document, tag), "text" => words}

      assert {:ok, %{heex: tried, touched: %{changed: [_h1, _a]}}} = edit(ops, ctx, true)
      assert tried =~ "<h1>Write to us</h1>"

      assert {:ok, %{history_id: "" <> _id, draft_id: draft_id}} = edit(ops, ctx, false)
      made = draft_template(draft_id, ctx.admin)
      assert made =~ "<h1>Write to us</h1>"
      assert made =~ "<span>More</span>"
    end

    test "is refused with the ids to use when it holds several texts, or none", ctx do
      document = read!(ctx.page, ctx.admin, ctx.site.id)
      {p, hr} = {element_id(document, "p"), element_id(document, "hr")}

      for dry_run <- [true, false] do
        assert {:error, several} =
                 edit([%{"kind" => "set_text", "node_id" => p, "text" => "x"}], ctx, dry_run)

        said = Exception.message(several)
        assert said =~ "Edit 1 of 1 (set_text): the element #{p} holds 2 texts."

        assert said =~
                 ~s(#{text_id(document, "Say")} "Say", #{text_id(document, "hello")} "hello")

        assert {:error, none} =
                 edit([%{"kind" => "set_text", "node_id" => hr, "text" => "x"}], ctx, dry_run)

        assert Exception.message(none) =~ "the element #{hr} holds no words to change"
      end

      assert Drafts.list("page", ctx.page, ctx.admin) == []
      assert history_rows(ctx.site, ctx.page) == []
    end

    test "or any other edit that changes nothing is refused by its place, and writes no row",
         ctx do
      document = read!(ctx.page, ctx.admin, ctx.site.id)
      [h1, hr, a] = Enum.map(["h1", "hr", "a"], &element_id(document, &1))
      fits = %{"kind" => "set_text", "node_id" => h1, "text" => "Hi"}

      for op <- [
            %{"kind" => "set_text", "node_id" => h1, "text" => "Hi"},
            %{"kind" => "delete_attr", "node_id" => h1, "name" => "title"},
            %{"kind" => "set_attr", "node_id" => a, "name" => "href", "value" => "/x"},
            %{"kind" => "reset_styles", "node_id" => h1, "bucket" => "base"},
            %{"kind" => "move", "node_id" => hr, "after" => element_id(document, "p")},
            %{"kind" => "move", "node_id" => a, "before" => element_id(document, "p")}
          ],
          dry_run <- [true, false] do
        assert {:error, refused} = edit([fits, op], ctx, dry_run)
        assert Exception.message(refused) =~ "Edit 2 of 2 (#{op["kind"]}): it changes nothing"
      end

      back = %{"kind" => "set_text", "node_id" => h1, "text" => "Contact Us"}

      for ops <- [[], [fits, back]], dry_run <- [true, false] do
        assert {:error, refused} = edit(ops, ctx, dry_run)
        assert Exception.message(refused) =~ "leave the document as it was"
      end

      assert Drafts.list("page", ctx.page, ctx.admin) == []
      assert history_rows(ctx.site, ctx.page) == []
    end
  end

  # An agent reads an answer as plain text: the bidi isolates a page puts around a value in a
  # right-to-left language are characters to it. Arabic is where they are written.
  describe "a refusal an agent reads" do
    setup do
      :ok = MishkaCmsCore.Runtime.Languages.speak("ar")
    end

    test "a component nobody has open is refused with no bidi isolates", %{
      site: site,
      master: master
    } do
      component = create_component!(site_id: site.id, template: "<b>card</b>")
      {:ok, _on} = AgentAccess.turn_on(:component, component, master)

      assert {:error, refused} =
               call(
                 :apply_ops,
                 %{source: "component", id: component.id, label: "x", ops: []},
                 master,
                 site.id
               )

      assert Exception.message(refused) =~ "Nobody has this component open"
      refute Exception.message(refused) =~ ~r/[\x{2066}-\x{2069}]/u
    end

    test "an edit the editor's rules refuse is said with no bidi isolates", %{
      page: page,
      admin: admin,
      site: site
    } do
      document = read!(page, admin, site.id)
      [_, p_id] = Regex.run(~r/<p data-node-id="(n[a-z0-9]{8})">/, document.heex)

      assert {:error, refused} =
               call(
                 :apply_ops,
                 %{
                   source: "page",
                   id: page.id,
                   label: "Box in a paragraph",
                   ops: [%{"kind" => "insert", "template" => "<div>x</div>", "parent_id" => p_id}]
                 },
                 admin,
                 site.id
               )

      assert Exception.message(refused) =~ "[ar]"
      refute Exception.message(refused) =~ ~r/[\x{2066}-\x{2069}]/u
      assert Drafts.list("page", page, admin) == []
    end

    test "a refused edit is named by its place and kind, and says what the document has not", %{
      page: page,
      admin: admin,
      site: site
    } do
      document = read!(page, admin, site.id)
      [_, h1_id] = Regex.run(~r/<h1 data-node-id="(n[a-z0-9]{8})">/, document.heex)
      fits = %{"kind" => "set_text", "node_id" => title_id(document), "text" => "Hi"}
      gone = "n00000000"

      for {op, words} <- [
            {%{"kind" => "delete", "node_id" => gone},
             "Edit 2 of 2 (delete): the document has no element #{gone}."},
            {%{"kind" => "insert", "template" => "<p>x</p>", "parent_id" => gone},
             "Edit 2 of 2 (insert): That drop target no longer exists."},
            {%{"kind" => "move", "node_id" => h1_id, "parent_id" => h1_id}, "Edit 2 of 2 (move)"},
            {%{"kind" => "insert", "template" => "<p", "parent_id" => "root"},
             "Edit 2 of 2 (insert)"},
            {%{"kind" => "set_style", "node_id" => h1_id}, "bucket is required for set_style."},
            {%{"kind" => %{}}, "Edit 2 of 2 (no kind)"}
          ],
          dry_run <- [true, false] do
        assert {:error, refused} =
                 call(
                   :apply_ops,
                   %{
                     source: "page",
                     id: page.id,
                     label: "Two edits",
                     ops: [fits, op],
                     dry_run: dry_run
                   },
                   admin,
                   site.id
                 )

        said = refused |> Exception.message() |> String.replace("[ar] ", "")
        assert said =~ words
        assert said =~ "None was made."
      end

      assert Drafts.list("page", page, admin) == []
    end

    test "a template about another site's page is refused with no bidi isolates", %{
      admin: admin,
      site: site
    } do
      elsewhere = create_page!(site_id: create_site!().id)

      assert {:error, refused} =
               call(
                 :create_template,
                 %{
                   name: "Hero",
                   heex: "<div>x</div>",
                   section: "page",
                   scope: :page,
                   document_id: elsewhere.id
                 },
                 admin,
                 site.id
               )

      assert Exception.message(refused) =~ "is not one this site can use"
      refute Exception.message(refused) =~ ~r/[\x{2066}-\x{2069}]/u
    end
  end

  describe "builder:document:undo" do
    test "goes back to before one of the caller's changes, byte for byte", %{
      page: page,
      admin: admin,
      site: site
    } do
      document = read!(page, admin, site.id)
      {:ok, first} = heading(document, page, admin, site.id, "First")
      after_first = draft_template(first.draft_id, admin)

      document = read!(page, admin, site.id, %{draft_id: first.draft_id})

      {:ok, second} =
        heading(document, page, admin, site.id, "Second", %{draft_id: first.draft_id})

      assert draft_template(first.draft_id, admin) =~ "Second"

      undo = %{source: "page", id: page.id, history_id: second.history_id}
      assert {:ok, %{draft_id: draft_id, history_id: undo_id}} = call(:undo, undo, admin, site.id)
      assert draft_id == first.draft_id
      assert draft_template(first.draft_id, admin) == after_first

      undo_row = Ash.get!(HistoryEvent, undo_id, authorize?: false, tenant: site.id)
      assert undo_row.author_type == :agent
      assert undo_row.backend == "Claude Code"

      undo = %{source: "page", id: page.id, history_id: first.history_id}
      assert {:ok, _} = call(:undo, undo, admin, site.id)
      assert draft_template(first.draft_id, admin) == page.template
      assert live(page).template == page.template
    end

    test "the first change on a document whose history an open editor wrote before the draft was made",
         %{page: page, admin: admin, site: site} do
      Process.register(self(), BuilderDraftPausePlugin.waiter())
      register!(BuilderDraftPausePlugin, "builder:draft:before_save")

      document = read!(page, admin, site.id)
      {:ok, editor} = editor_on(page, admin)
      change = Task.async(fn -> heading(document, page, admin, site.id, "First") end)

      assert_receive {:draft_write_paused, write}
      assert {:ok, 1} = History.flush(editor.token, admin)
      assert [%{draft_id: nil}] = history_rows(site, page)
      send(write, :release)

      {:ok, %{history_id: history_id, draft_id: draft_id}} = Task.await(change)
      Process.unregister(BuilderDraftPausePlugin.waiter())

      assert [%{id: ^history_id, draft_id: ^draft_id}] = history_rows(site, page)
      undo = %{source: "page", id: page.id, history_id: history_id}
      assert {:ok, %{draft_id: ^draft_id}} = call(:undo, undo, admin, site.id)
      assert draft_template(draft_id, admin) == page.template
    end

    test "another person's change is not the caller's to undo", %{
      page: page,
      admin: admin,
      site: site
    } do
      document = read!(page, admin, site.id)
      {:ok, change} = heading(document, page, admin, site.id, "Mine")

      colleague =
        create_user_with_permissions!(["admin:dashboard:runtime:page"], site_id: site.id)

      assert {:error, _not_found} =
               call(
                 :undo,
                 %{source: "page", id: page.id, history_id: change.history_id},
                 colleague,
                 site.id
               )
    end
  end

  describe "the page's Elixir" do
    setup %{site: site, admin: admin} do
      {:ok, tree} = Tree.parse(~S|<div id="root"><h1>Held</h1><p>{shout(@who)}</p></div>|)
      {:ok, template} = Serializer.to_heex(tree)

      page =
        Page
        |> Ash.Changeset.for_create(
          :create,
          %{
            name: "Coded",
            title: "Coded",
            path: "/coded-#{System.unique_integer([:positive])}",
            template: template,
            state: [%{name: "who", code: ~S|"world"|}],
            events: [%{name: "go", code: "{:noreply, socket}"}],
            helpers: [%{name: "shout", args: "text", code: "String.upcase(text)"}]
          },
          tenant: site.id,
          context: %{page_code: :package}
        )
        |> Ash.create!(authorize?: false)

      {:ok, _on} = AgentAccess.turn_on(:page, page, admin)
      %{coded: page}
    end

    test "every op is an edit of the tree, so none can name a code field" do
      assert Enum.sort(MishkaCmsCore.Runtime.Authoring.Op.kinds()) ==
               Enum.sort([
                 :insert,
                 :move,
                 :delete,
                 :duplicate,
                 :set_attr,
                 :delete_attr,
                 :set_text,
                 :set_style,
                 :reset_styles,
                 :wrap,
                 :wrap_many,
                 :unwrap
               ]),
             "a new op kind must be held to the core's rule on an agent's Elixir before it is listed here"
    end

    test "an applied change leaves the draft the page's own Elixir, nothing new", %{
      coded: page,
      admin: admin,
      site: site
    } do
      document = read!(page, admin, site.id)
      args = %{source: "page", id: page.id, label: "Hero title", dry_run: true}
      ops = [%{"kind" => "set_text", "node_id" => title_id(document), "text" => "Changed"}]

      assert {:ok, %{dry_run: true}} = call(:apply_ops, Map.put(args, :ops, ops), admin, site.id)
      assert Drafts.list("page", page, admin) == []

      assert {:ok, %{draft_id: draft_id}} =
               call(
                 :apply_ops,
                 args |> Map.delete(:dry_run) |> Map.put(:ops, ops),
                 admin,
                 site.id
               )

      {:ok, draft} = Drafts.get("page", draft_id, admin)

      for field <- [:state, :events, :helpers] do
        assert code(Map.fetch!(draft, field)) == code(Map.fetch!(page, field)), "#{field}"
      end
    end

    test "Elixir or a script in an inserted part is refused, in a dry run and an apply", %{
      coded: page,
      admin: admin,
      site: site
    } do
      document = read!(page, admin, site.id)
      [_, div_id] = Regex.run(~r/<div[^>]* data-node-id="(n[a-z0-9]{8})"/, document.heex)

      for part <- [
            ~S|<p>{System.cmd("id", [])}</p>|,
            ~S|<p>{shout(File.read!("/etc/passwd"))}</p>|,
            ~S|<button onclick="alert(1)">Go</button>|,
            ~S|<a href="javascript:alert(1)">Go</a>|
          ],
          dry_run <- [true, false] do
        ops = [%{"kind" => "insert", "template" => part, "parent_id" => div_id}]
        args = %{source: "page", id: page.id, label: "Part", ops: ops, dry_run: dry_run}

        assert {:error, _refused} = call(:apply_ops, args, admin, site.id), "#{dry_run} #{part}"
      end

      assert Drafts.list("page", page, admin) == []
    end
  end

  defp code(entries), do: Enum.map(entries, &code_of/1)

  defp code_of(%{code: code}), do: code
  defp code_of(%{"code" => code}), do: code

  describe "the place of an insert and a move" do
    setup ctx do
      # Blank text between the elements, as every saved page has it, and a page with none.
      parts = ~w(<h1>Bakery</h1> <p>Bread</p> <h2>Prices</h2>)

      pages =
        for {key, between} <- [spaced: "\n  ", tight: ""], into: %{} do
          inside = Enum.map_join(parts, &(between <> &1))
          page = create_page!(site_id: ctx.site.id, template: "<div>#{inside}#{between}</div>")
          {:ok, _on} = AgentAccess.turn_on(:page, page, ctx.admin)
          {key, page}
        end

      Map.merge(ctx, pages)
    end

    # The elements of the draft in order after `ops` were made, and the same said by a dry run.
    defp order!(ctx, page, ops) do
      args = %{source: "page", id: page.id, label: "Place", ops: ops}
      dry = Map.put(args, :dry_run, true)
      assert {:ok, %{heex: heex}} = call(:apply_ops, dry, ctx.admin, ctx.site.id)
      assert {:ok, %{draft_id: draft_id}} = call(:apply_ops, args, ctx.admin, ctx.site.id)
      assert draft_template(draft_id, ctx.admin) == heex
      ~r/<(h1|h2|p)[ >][^<]*?(\w+)\s*</ |> Regex.scan(heex) |> Enum.map(&List.last/1)
    end

    defp node_id(document, tag) do
      [_, id] = Regex.run(~r/<#{tag}[^>]* data-node-id="(n[a-z0-9]{8})"/, document.heex)
      id
    end

    defp line(place),
      do: Map.merge(%{"kind" => "insert", "template" => "<p>Free delivery</p>"}, place)

    test "an index counts what the read shows, with blank text between the elements or none",
         ctx do
      for page <- [ctx.spaced, ctx.tight] do
        root = page |> read!(ctx.admin, ctx.site.id) |> node_id("div")

        assert order!(ctx, page, [line(%{"parent_id" => root, "index" => 1})]) ==
                 ~w(Bakery delivery Bread Prices)
      end

      root = ctx.spaced |> read!(ctx.admin, ctx.site.id) |> node_id("div")

      ops = [
        line(%{"parent_id" => root, "index" => "0"}),
        line(%{"parent_id" => root, "index" => 99, "template" => "<p>Closed</p>"})
      ]

      assert order!(ctx, ctx.spaced, ops) ==
               ~w(delivery Bakery delivery Bread Prices Closed)
    end

    test "after and before name the neighbour, words too, and a later op sees an earlier one",
         ctx do
      document = read!(ctx.spaced, ctx.admin, ctx.site.id)
      [h1, h2, p] = Enum.map(~w(h1 h2 p), &node_id(document, &1))

      assert order!(ctx, ctx.spaced, [
               line(%{"after" => h1}),
               line(%{"before" => h1, "parent_id" => p, "template" => "<p>Hello</p>"}),
               %{"kind" => "move", "node_id" => h2, "after" => h1}
             ]) == ~w(Hello Bakery Prices delivery Bread)

      ops = [%{"kind" => "move", "node_id" => h1, "parent_id" => "root", "index" => 0}]
      page = %{source: "page", id: ctx.spaced.id, label: "Top", ops: ops, dry_run: true}
      assert {:ok, %{heex: "<h1>" <> _rest}} = call(:apply_ops, page, ctx.admin, ctx.site.id)
    end

    test "a neighbour that is not there, or the moved element itself, is refused by name", ctx do
      h1 = ctx.spaced |> read!(ctx.admin, ctx.site.id) |> node_id("h1")

      for {op, why} <- [
            {line(%{"after" => "nzzzzzzzz"}), "nzzzzzzzz"},
            {%{"kind" => "move", "node_id" => h1, "after" => h1}, "into itself"}
          ] do
        args = %{source: "page", id: ctx.spaced.id, label: "Place", ops: [op]}
        assert {:error, error} = call(:apply_ops, args, ctx.admin, ctx.site.id)
        assert Exception.message(error) =~ why
      end

      assert Drafts.list("page", ctx.spaced, ctx.admin) == []
    end

    test "an index the canvas sends counts every child, as before", ctx do
      {:ok, session} =
        EditorSession.open(%{
          section: "page",
          resource_id: ctx.spaced.id,
          site_id: ctx.site.id,
          actor_id: ctx.admin.id,
          template: ctx.spaced.template
        })

      [root] = Enum.filter(session.tree.roots, &(Tree.get(session.tree, &1).tag == "div"))
      ops = [line(%{"parent_id" => root, "index" => 1})]
      {:ok, session} = EditorSession.apply_ops(session.token, ops, "Dropped")

      assert ["p", "h1" | _rest] =
               for(%{kind: :tag, tag: tag} <- Tree.children(session.tree, root), do: tag)
    end
  end

  describe "a dry run" do
    test "writes no draft, no history row and tells nobody; its HEEx is what a real apply stores",
         %{page: page, admin: admin, site: site} do
      document = read!(page, admin, site.id)
      {:ok, editor} = editor_on(page, admin)
      :ok = EditorSession.subscribe(editor.token)
      title = title_id(document)

      ops = [%{"kind" => "set_text", "node_id" => title, "text" => "Tried first"}]
      args = %{source: "page", id: page.id, label: "Try", ops: ops}

      assert {:ok, %{dry_run: true} = tried} =
               call(:apply_ops, Map.put(args, :dry_run, true), admin, site.id)

      assert tried.heex =~ "Tried first"
      assert tried.touched.changed == [title]
      assert tried.touched.added == [] and tried.touched.removed == []
      assert tried.findings |> Enum.map(& &1.rule) |> Enum.sort() == ["og-image", "title-length"]

      assert Drafts.list("page", page, admin) == []
      assert history_rows(site, page) == []
      refute_received {:builder_session, _token, _message}

      assert {:ok, %{draft_id: draft_id, preview_url: "http" <> _url}} =
               call(:apply_ops, args, admin, site.id)

      assert draft_template(draft_id, admin) == tried.heex
    end

    test "answers the page audit's findings on the result", %{
      page: page,
      admin: admin,
      site: site
    } do
      document = read!(page, admin, site.id)
      [_, div_id] = Regex.run(~r/<div[^>]* data-node-id="(n[a-z0-9]{8})"/, document.heex)

      ops = [%{"kind" => "insert", "template" => ~s(<img src="/a.png" />), "parent_id" => div_id}]

      assert {:ok, %{findings: findings, touched: %{added: [_img]}}} =
               call(
                 :apply_ops,
                 %{source: "page", id: page.id, label: "Image", ops: ops, dry_run: true},
                 admin,
                 site.id
               )

      assert Enum.any?(findings, &(&1.severity != :ok and is_binary(&1.message)))
    end

    test "an op the editor refuses is refused in a dry run too, and nothing is written", %{
      page: page,
      admin: admin,
      site: site
    } do
      _document = read!(page, admin, site.id)

      assert {:error, _refused} =
               call(
                 :apply_ops,
                 %{
                   source: "page",
                   id: page.id,
                   label: "Bad",
                   dry_run: true,
                   ops: [%{"kind" => "delete", "node_id" => "nzzzzzzzz"}]
                 },
                 admin,
                 site.id
               )

      assert Drafts.list("page", page, admin) == []
    end
  end

  describe "an error page" do
    test "is read, changed and kept as a draft, one status at a time", %{
      site: site,
      master: master
    } do
      error_page =
        create_error_page!(
          site_id: site.id,
          error_pages: [
            %{"status" => 404, "template" => "<div><h1>Lost</h1></div>", "layout" => %{}},
            %{"status" => 500, "template" => "<div><h1>Broken</h1></div>", "layout" => %{}}
          ]
        )

      {:ok, _on} = AgentAccess.turn_on(:error_page, error_page, master)
      args = %{source: :error_page, id: error_page.id, status: 500}

      assert {:ok, %{status: 500} = document} = call(:read_document, args, master, site.id)
      assert document.heex =~ "Broken"
      refute document.heex =~ "Lost"

      ops = [%{"kind" => "set_text", "node_id" => title_id(document), "text" => "Back soon"}]

      assert {:ok, %{draft_id: draft_id}} =
               call(:apply_ops, Map.merge(args, %{label: "Down", ops: ops}), master, site.id)

      {:ok, draft} = Drafts.get("error-page", draft_id, master)
      templates = Map.new(draft.error_pages, &{&1.status, &1.template})
      assert templates[500] =~ "Back soon"
      assert templates[404] =~ "Lost"
    end
  end

  describe "the switch" do
    @off "Agents are off for this page. A person turns them on in the editor's Assistant tab."

    test "off by default: read, apply and undo are refused with the sentence that says so", %{
      site: site,
      admin: admin
    } do
      page = create_page!(site_id: site.id, template: "<div><h1>Off</h1></div>")

      for {action, args} <- [
            {:read_document, %{source: "page", id: page.id}},
            {:apply_ops, %{source: "page", id: page.id, label: "x", ops: []}},
            {:undo, %{source: "page", id: page.id, history_id: Ecto.UUID.generate()}}
          ] do
        assert {:error, %Ash.Error.Forbidden{} = refused} = call(action, args, admin, site.id)
        assert Exception.message(refused) =~ @off
      end

      assert Drafts.list("page", page, admin) == []
    end

    test "turned off mid-way, the agent's next call is refused", %{
      page: page,
      admin: admin,
      site: site
    } do
      document = read!(page, admin, site.id)
      assert {:ok, %{draft_id: draft_id}} = heading(document, page, admin, site.id, "While on")

      :ok = AgentAccess.turn_off(:page, page, admin)

      assert {:error, refused} =
               heading(document, page, admin, site.id, "After off", %{draft_id: draft_id})

      assert Exception.message(refused) =~ @off
      refute draft_template(draft_id, admin) =~ "After off"
    end

    test "says who turned it on, and is published on the document's topic", %{
      site: site,
      admin: admin
    } do
      page = create_page!(site_id: site.id)
      :ok = Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, AgentAccess.topic(page.id))

      assert {:ok, %AgentAccess{} = on} = AgentAccess.turn_on(:page, page, admin)
      assert on.turned_on_by_id == admin.id
      assert on.site_id == site.id
      assert_receive %Phoenix.Socket.Broadcast{event: "turn_on"}

      assert AgentAccess.on(:page, page.id, site.id).id == on.id

      :ok = AgentAccess.turn_off(:page, page, admin)
      assert_receive %Phoenix.Socket.Broadcast{event: "turn_off"}
      assert AgentAccess.on(:page, page.id, site.id) == nil
    end

    test "a site user cannot turn it on for another site's page; a master can on any site", %{
      master: master
    } do
      other = create_site!()
      elsewhere = create_page!(site_id: other.id)

      outsider =
        create_user_with_permissions!(["admin:dashboard:runtime:page"],
          site_id: create_site!().id
        )

      assert {:error, _refused} = AgentAccess.turn_on(:page, elsewhere, outsider)
      assert AgentAccess.on(:page, elsewhere.id, nil) == nil

      assert {:ok, on} = AgentAccess.turn_on(:page, elsewhere, master)
      assert on.site_id == other.id

      assert {:ok, _read} =
               call(:read_document, %{source: "page", id: elsewhere.id}, master, other.id)
    end

    test "without the editor's permission it cannot be turned on", %{page: page, site: site} do
      outsider = create_user_with_permissions!(["admin:dashboard:blog:post"], site_id: site.id)
      assert {:error, %Ash.Error.Forbidden{}} = AgentAccess.turn_on(:page, page, outsider)
    end
  end

  describe "who may" do
    test "someone without the editor's permission is refused every tool", %{
      page: page,
      site: site
    } do
      outsider = create_user_with_permissions!(["admin:dashboard:blog:post"], site_id: site.id)

      for {action, args} <- [
            {:read_document, %{source: "page", id: page.id}},
            {:apply_ops, %{source: "page", id: page.id, label: "x", ops: []}},
            {:undo, %{source: "page", id: page.id, history_id: Ecto.UUID.generate()}},
            {:create_template, %{name: "Hero", heex: "<div>x</div>", section: "page"}}
          ] do
        assert {:error, %Ash.Error.Forbidden{}} = call(action, args, outsider, site.id)
      end
    end

    # The switch is the page's own site's, so on another site the page is off, as any id is: the
    # answer says nothing about whether it exists. Nor can a switch for that other site be stored.
    test "another site's page is refused, for its admin and for a master on another site", %{
      page: page,
      master: master
    } do
      other = create_site!()

      stranger =
        create_user_with_permissions!(["admin:dashboard:runtime:page"], site_id: other.id)

      assert {:error, %Ash.Error.Forbidden{}} =
               call(:read_document, %{source: "page", id: page.id}, stranger, other.id)

      assert {:error, %Ash.Error.Forbidden{}} =
               call(:read_document, %{source: "page", id: page.id}, master, other.id)

      assert {:error, %Ash.Error.Invalid{}} =
               AgentAccess.turn_on(:page, %{id: page.id, site_id: other.id}, master)
    end

    test "a master works on any site's page, with the site or without", %{
      page: page,
      master: master,
      site: site
    } do
      document = read!(page, master, site.id)

      assert {:ok, %{draft_id: draft_id}} =
               heading(document, page, master, site.id, "By a master")

      assert draft_template(draft_id, master) =~ "By a master"

      assert {:ok, %{heex: heex}} =
               call(:read_document, %{source: "page", id: page.id}, master, nil)

      assert heex =~ "Contact Us"
    end
  end

  describe "builder:template:create" do
    test "saves a template parsed by the editor's parser, on the caller's site", %{
      admin: admin,
      site: site
    } do
      assert {:ok, %{id: id}} =
               call(
                 :create_template,
                 %{name: "Hero", heex: ~s(<section><h2>Hi</h2></section>), section: "page"},
                 admin,
                 site.id
               )

      snippet = Ash.get!(Snippet, id, authorize?: false, tenant: site.id)
      assert snippet.site_id == site.id
      assert snippet.section == :page
      assert snippet.source =~ "<h2>Hi</h2>"
    end

    test "refuses markup the parser cannot read", %{admin: admin, site: site} do
      assert {:error, %Ash.Error.Invalid{}} =
               call(
                 :create_template,
                 %{name: "Broken", heex: "<div><span></div>", section: "page"},
                 admin,
                 site.id
               )
    end

    test "refuses HEEx that does not compile or nests wrongly, and a :page one with no document",
         %{admin: admin, site: site} do
      for args <- [
            %{heex: "<div>{@title + }</div>"},
            %{heex: "<p><div>a block</div></p>"},
            %{heex: "<div>x</div>", scope: "page"}
          ] do
        assert {:error, %Ash.Error.Invalid{} = error} =
                 call(
                   :create_template,
                   Map.merge(%{name: "Broken", section: "page"}, args),
                   admin,
                   site.id
                 )

        refute Exception.message(error) =~ ~r/[\x{2066}-\x{2069}]/u
      end

      refute Ash.read!(Snippet, authorize?: false, tenant: site.id)
             |> Enum.any?(&(&1.name == "Broken"))
    end

    test "a master saves one for a site", %{master: master, site: site} do
      assert {:ok, %{id: id}} =
               call(
                 :create_template,
                 %{name: "Footer", heex: "<footer>f</footer>", section: "page"},
                 master,
                 site.id
               )

      assert Ash.get!(Snippet, id, authorize?: false, tenant: site.id).site_id == site.id
    end
  end
end
