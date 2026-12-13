# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.PluralWordsTest do
  @moduledoc """
  The builder's words with a count are MessageFormat 2 `.match` messages: the reader's language
  picks the form for the count and writes the count as its numbers are written. Two of them, the
  sentences that stop a publish, are read for a count of 1 and of 3 in English and in Arabic, whose
  plural rules differ from English's.

  The labels History stores, a bulk delete's and a run of undos', are data rather than a page, so
  they are written with `MishkaCmsCore.Localized.plain/3`: no bidi isolates around their values.
  """
  use ExUnit.Case, async: true

  import MishkaCmsCore.Test.Text

  alias MishkaCmsBuilder.EditorSession
  alias MishkaCmsBuilderWeb.Live.KindPublish
  alias MishkaCmsCore.Runtime.Authoring.Tree
  alias MishkaCmsCore.Runtime.Languages

  @isolates ~r/[\x{2066}-\x{2069}]/u

  defp open(template) do
    {:ok, session} = EditorSession.open(%{section: "page", template: template})
    session
  end

  defp find_all(session, tag),
    do: for(%{tag: ^tag} = node <- Tree.walk(session.tree), do: node)

  defp bulk_delete_label(count) do
    paragraphs = Enum.map_join(1..count, &"<p>#{&1}</p>")
    session = open(~s(<div id="root">#{paragraphs}</div>))
    [first | rest] = find_all(session, "p")

    {:ok, _session} = EditorSession.select(session.token, first.id)
    Enum.each(rest, &EditorSession.mark(session.token, &1.id))

    {:ok, deleted} = EditorSession.bulk(session.token, "delete")
    hd(deleted.past).label
  end

  defp removed_detail(name) do
    session = open(~s(<div id="root"><p #{name}="x">hello</p></div>))
    [paragraph] = find_all(session, "p")

    {:ok, removed} =
      EditorSession.apply_op(session.token, %{
        kind: :delete_attr,
        node_id: paragraph.id,
        name: name
      })

    hd(removed.past).detail
  end

  defp undo_run_label(count) do
    session = open(~s(<div id="root"><p>hello</p></div>))
    [paragraph] = find_all(session, "p")

    for value <- 1..count do
      {:ok, _session} =
        EditorSession.apply_op(session.token, %{
          kind: :set_attr,
          node_id: paragraph.id,
          name: "data-step-#{value}",
          value: "on"
        })
    end

    last =
      Enum.reduce(1..count, nil, fn _tap, _last -> elem(EditorSession.undo(session.token), 1) end)

    last.step_run.label
  end

  describe "the sentences that stop a publish" do
    test "say one thing or the count of them in English" do
      :ok = Languages.speak("en")

      assert unmarked(KindPublish.fix(1, nil)) == "Fix 1 thing first."
      assert unmarked(KindPublish.fix(3, nil)) == "Fix 3 things first."

      assert unmarked(KindPublish.fix(1, "URL is required")) ==
               "Fix 1 thing first: URL is required."

      assert unmarked(KindPublish.fix(3, "URL is required")) ==
               "Fix 3 things first: URL is required, and 2 more."
    end

    test "pick the form Arabic's plural rules give 1 and 3" do
      :ok = Languages.speak("ar")

      assert unmarked(KindPublish.fix(1, nil)) == "[ar] Fix 1 thing first."
      assert unmarked(KindPublish.fix(3, nil)) == "[ar] Fix 3 things first."

      assert unmarked(KindPublish.fix(3, "URL is required")) ==
               "[ar] Fix 3 things first: URL is required, and 2 more."
    end
  end

  describe "the labels History stores" do
    test "a bulk delete says one element, or the count of them" do
      :ok = Languages.speak("en")

      assert bulk_delete_label(1) == "delete 1 element"
      assert bulk_delete_label(3) == "delete 3 elements"
    end

    test "a run of undos says one change, or the count of them" do
      :ok = Languages.speak("en")

      assert undo_run_label(1) == "Stepped back 1 change"
      assert undo_run_label(3) == "Stepped back 3 changes"
    end

    test "carry no bidi isolates in a right-to-left language" do
      :ok = Languages.speak("ar")

      assert removed_detail("title") == "[ar] title removed"
      refute removed_detail("title") =~ @isolates
    end
  end
end
