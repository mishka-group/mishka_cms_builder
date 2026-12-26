# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.OpenToAgents do
  @moduledoc """
  The documents whose agent switch is on (`MishkaCmsBuilder.AgentAccess`), named and found for a
  list of them away from the editor: the "Open to agents" section the builder adds to the MCP hub
  (`MishkaCmsBuilderWeb.Live.OpenToAgents`). It names the documents of a page of rows, offers the
  documents a person may turn agents on for, and finds the switches a search names.

  A page, a layout, an error page and a component are the builder's own and read here. A record of
  an editor kind (`MishkaCmsCore.Builder.Kind`, such as a workflow) belongs to the package that
  brings the kind, so it is asked on `"builder:agent:documents"`.

  ## `"builder:agent:documents"`

  A transform event, asked once per kind for a page of rows, a search or a picker. The payload:

      %{kind: "automation.workflow", actor: user, site_id: nil | site_id, ids: nil | [id],
        search: nil | String.t(), noun: nil, documents: []}

  The kind's package answers for its own `kind` only: `noun`, the word for one record ("Workflow",
  marked with `gettext_noop/1`), and in `documents` the records `actor` may open, each
  `%{id: String.t(), name: String.t(), site_id: String.t() | nil, path: String.t()}`, `path` the
  record's editor. An archived record is named too, with `archived: true`: the list marks it, and the
  picker leaves it out. `ids` names the records wanted (`[]` asks for the noun alone, with no read);
  `nil` asks for every record `actor` may open whose name holds `search`, for the picker and the
  search. `site_id` is the reader's site, `nil` for a master, who reaches every site's.

      defmodule MyExtension.Plugins.AgentDocuments do
        use MishkaInstaller.Event.Hook, event: "builder:agent:documents"

        def call(%{kind: "my_extension.flow", documents: documents} = payload) do
          flows = MyExtension.Flows.named(payload.actor, payload.ids, payload.search)
          {:reply, %{payload | noun: "Flow", documents: documents ++ flows}}
        end

        def call(payload), do: {:reply, payload}
      end

  A package that deletes a record for good turns agents off for it with
  `MishkaCmsBuilder.AgentAccess.forget/2`.

  A document of another shape is dropped. A kind no package answers for has no noun: its records
  are listed by their id and are not offered in the picker.

  ## Queries

  Naming a page of rows reads once per section on the page (pages, layouts, error pages,
  components), once more for a section with an archived one among them, and asks once per kind, whatever
  the number of rows. Searching reads each section the person may open twice, the archived ones too, and
  asks once per kind; the picker reads one section.
  """

  use Gettext, backend: MishkaCmsCore.Gettext

  require Ash.Query

  alias MishkaCmsBuilder.{AgentAccess, BuilderAccess}
  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.EveryPage
  alias MishkaCmsCore.Runtime.Authoring.Section

  @event "builder:agent:documents"
  @sections [:page, :layout, :error_page, :component]

  @typedoc """
  A document as the list names it. A page carries its `title` beside its short `name`; the other
  sections have none. A kind's record also carries its kind's `noun`.
  """
  @type document :: %{
          required(:id) => String.t(),
          required(:name) => String.t(),
          required(:site_id) => String.t() | nil,
          required(:path) => String.t() | nil,
          required(:archived) => boolean(),
          optional(:title) => String.t() | nil,
          optional(:noun) => String.t() | nil
        }

  @typedoc "What a person picks to turn agents on for: a builder section, or `{:kind, key}`."
  @type target :: atom() | {:kind, String.t()}

  @doc "The event a kind's package answers with its records' names (see the moduledoc)."
  @spec event() :: String.t()
  def event, do: @event

  @doc """
  What `actor` may turn agents on for, in the editor's order: the builder sections whose editor
  they may open, then the kinds whose package answers `"builder:agent:documents"`. Each is
  `{target, label}`, the label translated.
  """
  @spec targets(map() | nil) :: [{target(), String.t()}]
  def targets(nil), do: []

  def targets(actor) do
    sections =
      for section <- @sections,
          section in BuilderAccess.sections(actor, %{}),
          do: {section, Section.label(Section.normalize(section))}

    kinds =
      for key <- BuilderAccess.kinds(actor, %{}),
          %{noun: noun} when is_binary(noun) <- [ask(key, actor, [], nil)],
          do: {{:kind, key}, translate(noun)}

    sections ++ kinds
  end

  @doc ~s(The value a picker carries for `target`, and back: `"page"`, `"kind:automation.workflow"`.)
  @spec target_value(target()) :: String.t()
  def target_value({:kind, key}), do: "kind:" <> key
  def target_value(section) when section in @sections, do: Atom.to_string(section)

  @doc "The target a picker's value names, or `nil` for one it does not."
  @spec target(String.t() | nil) :: target() | nil
  def target("kind:" <> key) when key != "", do: {:kind, key}

  def target(value) when is_binary(value) do
    Enum.find(@sections, &(Atom.to_string(&1) == value))
  end

  def target(_value), do: nil

  @doc """
  The names of the documents of `switches` (rows of `MishkaCmsBuilder.AgentAccess`), as the
  `:document` calculation hands them: one `t:document/0` or `nil` per row, in order, `nil` for a
  document that is gone; an archived one says so (`archived`). A kind's record that is gone keeps the kind's `noun`, with a
  `nil` name and path. Read as the system: the rows were read as `actor`, and only
  their documents are named.
  """
  @spec name_all([struct()], map() | nil) :: [document() | nil]
  def name_all(switches, actor) do
    named =
      switches
      |> Enum.group_by(&group/1, & &1.document_id)
      |> Enum.reduce(%{}, fn {group, ids}, acc -> Map.merge(acc, named(group, ids, actor)) end)

    Enum.map(switches, &Map.get(named, {group(&1), &1.document_id}))
  end

  defp group(%{section: :kind, kind: key}), do: {:kind, key}
  defp group(%{section: section}), do: section

  defp named({:kind, key} = group, ids, actor) do
    %{noun: noun, documents: documents} = ask(key, actor, ids, nil)

    gone =
      Map.new(
        ids,
        &{{group, &1}, %{id: &1, name: nil, site_id: nil, path: nil, archived: false, noun: noun}}
      )

    documents
    |> Map.new(&{{group, &1.id}, Map.put(&1, :noun, noun)})
    |> then(&Map.merge(gone, &1))
  end

  defp named(section, ids, _actor) do
    ids = uuids(ids)
    live = of_ids(section, :read_any, ids)

    archived =
      case ids -- Enum.map(live, & &1.id) do
        [] -> []
        missing -> of_ids(section, :master_archived, missing)
      end

    Map.new(live ++ archived, &{{section, &1.id}, &1})
  end

  defp of_ids(section, action, ids) do
    section
    |> builder_query(action)
    |> Ash.Query.filter(id in ^ids)
    |> read()
  end

  @doc """
  The record `id` of the kind `key` as `actor` may open it, asked on `"builder:agent:documents"`:
  its `t:document/0`, `nil` when `actor` may not open it or it is gone, or `:unknown` when no
  package answers for the kind. One answer, whatever the kind's package reads.
  """
  @spec record({:kind, String.t()}, String.t() | nil, map() | nil) :: document() | nil | :unknown
  def record({:kind, key}, id, actor) when is_binary(key) and is_binary(id) do
    case ask(key, actor, [id], nil) do
      %{noun: nil} -> :unknown
      %{documents: documents} -> Enum.find(documents, &(&1.id == id))
    end
  end

  def record(_kind, _id, _actor), do: nil

  @doc """
  The documents of `target` that `actor` may turn agents on for and has not yet: a site user's own
  site's (a shared component is not one a site user edits), every site's and the shared ones for a
  master. Each is `t:document/0`, sorted by what it is read by, its title or its name. One read of the target, one of its switches.
  """
  @spec candidates(target() | nil, map() | nil) :: [document()]
  def candidates(nil, _actor), do: []
  def candidates(_target, nil), do: []

  def candidates(target, actor) do
    case target in Enum.map(targets(actor), &elem(&1, 0)) do
      true ->
        on = switched_on(target, actor)

        target
        |> listed(actor, nil)
        |> Enum.reject(&(&1.archived or MapSet.member?(on, &1.id)))
        |> Enum.sort_by(&String.downcase(&1[:title] || &1.name))

      false ->
        []
    end
  end

  @doc """
  The ids of the documents `actor` may open whose name, or a page's title, holds `search`, any case,
  across every section and kind `actor` may open, the archived ones too: what the list's search keeps.
  """
  @spec matching(String.t(), map() | nil) :: [String.t()]
  def matching(search, actor) when is_binary(search) do
    for {target, _label} <- targets(actor),
        document <- searched_in(target, actor, String.trim(search)),
        do: document.id
  end

  def matching(_search, _actor), do: []

  defp searched_in({:kind, _key} = kind, actor, search), do: listed(kind, actor, search)

  defp searched_in(section, actor, search),
    do: listed(section, actor, search) ++ listed(section, actor, search, :master_archived)

  defp listed(target, actor, search, action \\ :read_any)

  defp listed({:kind, key}, actor, search, _action), do: ask(key, actor, nil, search).documents

  defp listed(section, actor, search, action) do
    section
    |> builder_query(action)
    |> reach(actor)
    |> named_like(search, section)
    |> read()
  end

  # `:read_any` leaves the archived ones out; `:master_archived` reads them alone.
  defp builder_query(section, action) do
    section
    |> Section.normalize()
    |> Section.resource()
    |> Ash.Query.for_read(action, %{}, authorize?: false)
    |> Ash.Query.select([:id, :name, :site_id, :archived_at] ++ title(section))
  end

  # A page alone has a title beside its name.
  defp title(:page), do: [:title]
  defp title(_section), do: []

  defp reach(query, %{site_id: nil}), do: query
  defp reach(query, %{site_id: site_id}), do: Ash.Query.filter(query, site_id == ^site_id)

  defp named_like(query, search, _section) when search in [nil, ""], do: query

  defp named_like(query, search, :page) do
    words = String.downcase(search)

    Ash.Query.filter(
      query,
      contains(string_downcase(name), ^words) or contains(string_downcase(title), ^words)
    )
  end

  defp named_like(query, search, _section),
    do: Ash.Query.filter(query, contains(string_downcase(name), ^String.downcase(search)))

  defp read(query) do
    case EveryPage.read(query, authorize?: false) do
      {:ok, records} ->
        Enum.map(
          records,
          &%{
            id: &1.id,
            name: &1.name || &1.id,
            title: titled(&1),
            site_id: &1.site_id,
            path: nil,
            archived: not is_nil(&1.archived_at)
          }
        )

      {:error, _reason} ->
        []
    end
  end

  defp titled(%{title: title, name: name}) when is_binary(title) and title not in ["", name],
    do: title

  defp titled(_record), do: nil

  defp switched_on(target, actor) do
    AgentAccess
    |> Ash.Query.for_read(:listed, %{}, actor: actor)
    |> of_target(target)
    |> Ash.Query.select([:document_id])
    |> EveryPage.read(actor: actor)
    |> case do
      {:ok, rows} -> MapSet.new(rows, & &1.document_id)
      {:error, _reason} -> MapSet.new()
    end
  end

  @doc """
  `query` of `MishkaCmsBuilder.AgentAccess` kept to the switches of `target`, or of the target a
  picker's value names (the table's Kind filter); a value that names none keeps no row.
  """
  @spec of_target(Ash.Query.t(), target() | String.t()) :: Ash.Query.t()
  def of_target(query, {:kind, key}),
    do: Ash.Query.filter(query, section == :kind and kind == ^key)

  def of_target(query, section) when section in @sections,
    do: Ash.Query.filter(query, section == ^section)

  def of_target(query, value) do
    case target(value) do
      nil -> Ash.Query.filter(query, false)
      target -> of_target(query, target)
    end
  end

  @doc "The table's search: `query` kept to the switches whose document's name or title holds `value`."
  @spec searched(Ash.Query.t(), String.t(), map()) :: Ash.Query.t()
  def searched(query, value, context) do
    ids = matching(value, context[:current_user])
    Ash.Query.filter(query, document_id in ^ids)
  end

  @doc "What `actor` may turn agents on for, as `{label, value}` options of a picker."
  @spec target_options(map() | nil) :: [{String.t(), String.t()}]
  def target_options(actor),
    do: Enum.map(targets(actor), fn {target, label} -> {label, target_value(target)} end)

  @doc """
  The form's document picker: the `candidates/2` of the kind picked in it (the form's own params, so
  the list follows a new pick), as `{label, id}`, the label a page's title with its short name after
  it, so a search in the picker finds either, a master's under the name of each document's site
  (Shared for a shared one). None before a kind is picked.
  """
  @spec candidate_options(map()) :: list()
  def candidate_options(%{current_user: actor} = state) do
    state
    |> picked_target()
    |> candidates(actor)
    |> options(actor)
  end

  @doc "Whether the form names a kind yet: its document picker opens only then."
  @spec kind_picked?(map()) :: boolean()
  def kind_picked?(state), do: not is_nil(picked_target(state))

  @doc "The line under the form's document picker: to pick a kind while none is picked, else nil."
  @spec pick_help(map()) :: String.t() | nil
  def pick_help(state) do
    case kind_picked?(state) do
      true -> nil
      false -> gettext("Pick a kind first.")
    end
  end

  defp picked_target(state), do: state |> picked(:target) |> target()

  defp options(documents, %{site_id: nil}) do
    names = site_names(documents)

    documents
    |> Enum.group_by(&Map.get(names, &1.site_id))
    |> Enum.sort_by(fn {site, _documents} -> {not is_nil(site), site} end)
    |> Enum.map(fn {site, documents} ->
      {site || gettext("Shared"), Enum.map(documents, &option/1)}
    end)
  end

  defp options(documents, _site_user), do: Enum.map(documents, &option/1)

  defp option(%{title: title} = document) when is_binary(title),
    do: {"#{title} · #{document.name}", document.id}

  defp option(document), do: {document.name, document.id}

  defp site_names(documents) do
    ids = documents |> Enum.map(& &1.site_id) |> Enum.reject(&is_nil/1) |> Enum.uniq()

    MishkaCmsCore.Runtime.Site
    |> Ash.Query.for_read(:read_any, %{}, authorize?: false)
    |> Ash.Query.filter(id in ^ids)
    |> Ash.Query.select([:id, :name])
    |> EveryPage.read(authorize?: false)
    |> case do
      {:ok, sites} -> Map.new(sites, &{&1.id, &1.name})
      {:error, _reason} -> %{}
    end
  end

  defp picked(%{form: %Phoenix.HTML.Form{params: params}}, field) when is_map(params),
    do: Map.get(params, Atom.to_string(field))

  defp picked(_state, _field), do: nil

  @doc """
  The form's params as the action takes them: the picked kind becomes the switch's `section` (and
  `kind` for a kind's record), and a master's is stored on the document's own site. A pick that
  names nothing `actor` may turn on is refused with a sentence, and nothing is saved.
  """
  @spec form_params(map(), map()) :: map() | {:halt, String.t()}
  def form_params(%{"form" => fields} = params, %{current_user: actor}) when is_map(fields) do
    with target when not is_nil(target) <- target(fields["target"]),
         %{} = document <- Enum.find(candidates(target, actor), &(&1.id == fields["document_id"])) do
      {:cont, Map.put(params, "form", switch_fields(target, document, actor))}
    else
      _nothing -> {:halt, gettext("Pick a document you may open first.")}
    end
  end

  def form_params(_params, _state), do: {:halt, gettext("Pick a document you may open first.")}

  defp switch_fields(target, document, actor) do
    target
    |> fields(document.id)
    |> put_site(document, actor)
  end

  defp fields({:kind, key}, id), do: %{"section" => "kind", "kind" => key, "document_id" => id}
  defp fields(section, id), do: %{"section" => Atom.to_string(section), "document_id" => id}

  defp put_site(fields, document, %{site_id: nil}),
    do: Map.put(fields, "site_id", document.site_id)

  defp put_site(fields, _document, _site_user), do: fields

  @doc """
  Whether `actor` may turn the switch `access` off from the list: a master any, a site user one
  of its own site (a master's switch on a shared component is the master's).
  """
  @spec switchable?(struct(), map() | nil) :: boolean()
  def switchable?(_access, %{site_id: nil}), do: true
  def switchable?(%{site_id: site_id}, %{site_id: site_id}) when is_binary(site_id), do: true
  def switchable?(_access, _actor), do: false

  defp ask(key, actor, ids, search) do
    payload = %{
      kind: key,
      actor: actor,
      site_id: actor && actor.site_id,
      ids: ids,
      search: search,
      noun: nil,
      documents: []
    }

    answer = Events.transform(@event, payload)
    kept = answer |> Map.get(:documents, []) |> Enum.flat_map(&document/1)

    %{noun: noun(answer), documents: kept}
  end

  defp noun(%{noun: noun}) when is_binary(noun), do: noun
  defp noun(_answer), do: nil

  defp document(%{id: id, name: name} = document) when is_binary(id) and is_binary(name),
    do: [
      %{
        id: id,
        name: name,
        site_id: Map.get(document, :site_id),
        path: path(Map.get(document, :path)),
        archived: Map.get(document, :archived) == true
      }
    ]

  defp document(_document), do: []

  defp path("/" <> _rest = path), do: path
  defp path(_path), do: nil

  defp uuids(ids), do: Enum.flat_map(ids, &uuid/1)

  defp uuid(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> [uuid]
      :error -> []
    end
  end

  defp translate(text), do: Gettext.gettext(MishkaCmsCore.Gettext, text)
end
