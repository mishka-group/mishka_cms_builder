# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Paths do
  @moduledoc """
  The visual editor's addresses, spelled in one place.

  The editor owns how its own routes are written; the rest of the admin asks for them through
  `runtime:document:editor_url` (`MishkaCmsCore.Runtime.Authoring.Section.editor_url/3`), which
  `MishkaCmsBuilder.Plugins.EditorUrl` answers from `builder_path/3`. Inside the
  editor — the error page's status strip, a component's own editor opened from a page, the share
  link, a mention's notification — the same function writes every address, and `back_path/2`
  honours only what it writes.
  """

  alias MishkaCmsCore.Runtime.ErrorStatus
  alias MishkaCmsCore.Runtime.Authoring.Section

  @builder "/admin/dashboard/runtime/builder/"

  @doc """
  The builder's address for one document, or for making a new one when `id` is `nil`.

  `status` names the error-page entry being edited. Without it an error page reopens on its 404
  entry, which is not the one the author left.

  THE ONE SPELLING. `back_path/2` honours an address by this prefix, so an address written out by
  hand somewhere else is one the two could disagree about.
  """
  @spec builder_path(String.t() | atom(), String.t() | nil, ErrorStatus.t() | nil) :: String.t()
  def builder_path(section, id \\ nil, status \\ nil)

  def builder_path(section, nil, _status), do: @builder <> Section.normalize(section)

  def builder_path(section, id, nil), do: builder_path(section) <> "/" <> id

  def builder_path(section, id, status),
    do: builder_path(section, id) <> "?" <> URI.encode_query(%{"status" => status})

  @doc """
  `address`, a builder's, opening on the draft `draft_id`; `nil` names none, which is the live
  document. The rest of its query stays as it is. Takes a path or a `URI`, and answers the same.

  The editor opens the draft its address names, and keeps its own address on the draft that is open.
  """
  @spec on_draft(address, String.t() | nil) :: address when address: String.t() | URI.t()
  def on_draft(address, draft_id) when is_binary(address),
    do: address |> URI.parse() |> on_draft(draft_id) |> URI.to_string()

  def on_draft(%URI{} = address, draft_id) do
    (address.query || "")
    |> URI.query_decoder()
    |> Enum.reject(&match?({"draft_id", _id}, &1))
    |> Enum.concat(for(id when is_binary(id) <- [draft_id], do: {"draft_id", id}))
    |> URI.encode_query()
    |> then(&%{address | query: if(&1 != "", do: &1)})
  end

  @doc "The draft a builder's address opens on, or `nil` when it names none."
  @spec draft_in(URI.t()) :: String.t() | nil
  def draft_in(%URI{query: query}), do: URI.decode_query(query || "")["draft_id"]

  @doc """
  The builder's address for one document, opened at one of its review notes.

  The editor reads `?note=` on its connected mount: the Review sheet opens, the element the note is
  about is selected and the note is marked. A note that is gone by the time the address is followed
  opens the document as `builder_path/2` would.
  """
  @spec note_path(String.t() | atom(), String.t(), String.t()) :: String.t()
  def note_path(section, id, note_id),
    do: builder_path(section, id) <> "?" <> URI.encode_query(%{"note" => note_id})

  @doc """
  Where the builder's back link goes: `return_to` when it names another builder, the section's list
  otherwise.

  THE ADDRESS IS SOMETHING A URL SUPPLIED, so it is matched on the builder's own prefix rather than
  trusted. That prefix starts with a single `/`, which is what rules out `//elsewhere.example` and
  `https://elsewhere.example` — a back link that could be pointed off-site is an open redirect with
  the admin's session behind it.
  """
  @spec back_path(String.t(), String.t() | nil) :: String.t()
  def back_path(_section, @builder <> _document = return_to), do: return_to
  def back_path(section, _return_to), do: Section.list_path(section)
end
