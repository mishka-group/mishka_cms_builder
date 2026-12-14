# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Resources.SnippetTest do
  @moduledoc """
  What a snippet must be before it is stored, whoever saves it: the editor's Save box, an agent's
  `builder:template:create` or a direct create. A name of plain text, HEEx that reads, compiles and
  nests as the editor allows, and a `:page` snippet that names its document.

  `async: false` — a snippet every site can insert is visible to every site.
  """
  use MishkaCmsCore.DataCase, async: false

  import MishkaCmsCore.Test.Factory

  alias MishkaCmsBuilder.Snippet

  @moduletag :capture_log

  setup do
    site = create_site!()
    admin = create_user_with_permissions!(["admin:dashboard:runtime:page"], site_id: site.id)
    %{site: site, admin: admin, page: create_page!(site_id: site.id)}
  end

  defp save(attrs, admin, site) do
    Snippet
    |> Ash.Changeset.for_create(
      :create,
      Map.merge(%{name: "Hero", source: "<section><h2>Hi</h2></section>", section: :page}, attrs),
      actor: admin,
      tenant: site.id
    )
    |> Ash.create()
  end

  defp refused_on(result, field) do
    assert {:error, %Ash.Error.Invalid{errors: errors}} = result
    assert Enum.any?(errors, &(Map.get(&1, :field) == field)), inspect(errors)
  end

  describe "markup/2" do
    test "takes an element, plain text, a component call and a slot entry" do
      for heex <- [
            "<section><h2>Hi</h2></section>",
            "Just words",
            "<.button>Go</.button>",
            "<:item>One</:item>",
            "<li>One</li>"
          ],
          do: assert({:ok, :source, ^heex} = Snippet.markup(:source, heex), heex)
    end

    test "refuses each mistake with a sentence that says what is wrong" do
      for heex <- [
            "   ",
            "<div><span></div>",
            "<div>{@title + }</div>",
            "<p><div>a block</div></p>",
            String.duplicate("a", Snippet.source_limit() + 1)
          ] do
        assert {:error, :source, message} = Snippet.markup(:source, heex)
        assert is_binary(message) and message != ""
      end
    end

    test "leaves a value that is not a string to the field's own check" do
      assert {:ok, :source, nil} = Snippet.markup(:source, nil)
    end
  end

  describe "a create" do
    test "stores the name as plain text with its spaces squeezed", %{admin: admin, site: site} do
      assert {:ok, snippet} = save(%{name: "  <b>Hero</b>    card "}, admin, site)
      assert snippet.name == "Hero card"
    end

    test "refuses HEEx that does not compile or nests wrongly", %{admin: admin, site: site} do
      for source <- ["<div>{@title + }</div>", "<p><div>a block</div></p>", "<div><span></div>"],
          do: refused_on(save(%{source: source}, admin, site), :source)
    end

    test "refuses a name of tags alone", %{admin: admin, site: site} do
      refused_on(save(%{name: "<b></b>"}, admin, site), :name)
    end

    test "a :page snippet names its document", %{admin: admin, site: site, page: page} do
      refused_on(save(%{scope: :page}, admin, site), :document_id)

      assert {:ok, snippet} = save(%{scope: :page, document_id: page.id}, admin, site)
      assert snippet.document_id == page.id
    end

    test "a rename keeps the name rules and leaves the markup as it is", %{
      admin: admin,
      site: site
    } do
      {:ok, snippet} = save(%{}, admin, site)

      assert {:ok, renamed} =
               snippet
               |> Ash.Changeset.for_update(:update, %{name: " New   name "},
                 actor: admin,
                 tenant: site.id
               )
               |> Ash.update()

      assert renamed.name == "New name"
      assert renamed.source == snippet.source
    end
  end

  describe "the Save box" do
    test "says the same sentence the resource refuses with" do
      source = "<p><div>a block</div></p>"
      {:error, :source, message} = Snippet.markup(:source, source)

      assert Snippet.refuse(%{"form" => %{"name" => "Hero", "source" => source}}) == message
      assert Snippet.refuse(%{"form" => %{"name" => "Hero", "source" => "<b>ok</b>"}}) == nil
    end
  end
end
