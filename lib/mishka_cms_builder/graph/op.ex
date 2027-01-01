# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Op do
  @moduledoc """
  One validated change to a `MishkaCmsBuilder.Graph`, the only thing that reaches one.

  The graph's twin of `MishkaCmsCore.Runtime.Authoring.Op`: one struct with a `kind`, built from raw
  event params with `build/1`, so a tampered payload is refused before the graph is touched and a
  `builder:node:before_<kind>` plugin gets a typed struct to read or rewrite.

  | Kind | Needs | Does |
  |---|---|---|
  | `:add_container` | `item` | adds a container; an `item` without an `id` gets one |
  | `:add_node` | `item` | adds a node to `container` (none in a graph without containers), at `index` among what it holds or last |
  | `:move_node` | `id`, `container` | moves a node to `index` among what another (or its own) container holds |
  | `:place` | `id`, `x`, `y` | puts a container's top left corner at `x`, `y`, counted from the stage's zero point: negative is left of it or above it |
  | `:nest` | `id` | puts a container inside `container`, at `index` among what it holds or last, or back on the stage when `container` is empty; never inside itself or one of its own |
  | `:rename` | `id`, `label` | renames a container, a node or an edge |
  | `:set_data` | `id`, `path` | puts `value` at `path` in an item's `data`; `nil` takes the key out |
  | `:remove_node` | `id` | removes a node and the edges that join it |
  | `:remove_container` | `id` | removes a container, its nodes and every edge that joins any of them |
  | `:add_edge` | `item` | adds an edge between two items that are there |
  | `:set_edge` | `id`, `item` | changes an edge's `from`, `to`, `on`, `label`, `tone` or `max_visits` |
  | `:move_edge` | `id`, `index` | moves an edge to `index` among the edges that leave its `from`, in their order; an `index` past the last is refused |
  | `:remove_edge` | `id` | removes an edge |
  | `:replace` | `graph` | puts a whole graph in place: a tidy, a restore, an assistant's change |

  An `index` counts what the container holds as the canvas draws it, its nodes and the containers
  inside it (`MishkaCmsBuilder.Graph.members/2`), without the item being moved: `0` is the top, and
  one past the last is the bottom. The containers inside it take the places that keep them where
  they were drawn (`MishkaCmsBuilder.Graph.seat/3`), so a node dropped under an inner container
  lands under it. A node with no `index` goes after the container's last node, and the inner
  containers keep their places; a container with none goes last.

  A `:set_data` `value` goes into `data` as it was given: a map or a list keeps its string keys at
  every depth, as `item` and `graph` do (all three are guarded_struct `dynamic_field`s), so a
  plugin that writes `%{"max_attempts" => 2}` reads `"max_attempts"` back, never `:max_attempts`.

  `apply_to/2` gives back a graph `MishkaCmsBuilder.Graph.builder/1` would accept, or a sentence
  an admin can read. Whether the KIND allows the change (a node only in a container, a loop with a
  cap) is not asked here: the session asks the kind's `check/3` first.
  """
  use GuardedStruct
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsCore.Localized

  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Container
  alias MishkaCmsBuilder.Graph.Edge
  alias MishkaCmsBuilder.Graph.Layout
  alias MishkaCmsBuilder.Graph.Node
  alias MishkaCmsCore.Builder.Kind.Info

  @words [
    node: "node",
    nodes: "nodes",
    container: "container",
    containers: "containers",
    edge: "connection",
    edges: "connections"
  ]

  @kinds [
    :add_container,
    :add_node,
    :move_node,
    :place,
    :nest,
    :rename,
    :set_data,
    :remove_node,
    :remove_container,
    :add_edge,
    :set_edge,
    :move_edge,
    :remove_edge,
    :replace
  ]

  @required %{
    add_container: [],
    add_node: [],
    move_node: [:id, :container],
    place: [:id, :x, :y],
    nest: [:id],
    rename: [:id, :label],
    set_data: [:id, :path],
    remove_node: [:id],
    remove_container: [:id],
    add_edge: [:item],
    set_edge: [:id, :item],
    move_edge: [:id, :index],
    remove_edge: [:id],
    replace: [:graph]
  }

  @edge_fields ~w(from to on label tone max_visits)

  guardedstruct do
    field(:kind, atom(),
      enforce: true,
      derives:
        "validate(enum=Atom[add_container::add_node::move_node::place::nest::rename::set_data::remove_node::remove_container::add_edge::set_edge::move_edge::remove_edge::replace])"
    )

    field(:id, String.t(), derives: "sanitize(trim) validate(string, not_empty, max_len=80)")
    field(:container, String.t(), derives: "sanitize(trim) validate(string, max_len=80)")
    field(:index, integer(), derives: "validate(integer, min_len=0)")
    field(:x, integer(), derives: "validate(integer)")
    field(:y, integer(), derives: "validate(integer)")
    field(:label, String.t(), derives: "sanitize(trim) validate(string, max_len=200)")
    field(:path, list(), default: [], derives: "validate(list, max_len=16, each=[string])")
    dynamic_field(:value, type: any(), default: nil, derives: "")
    dynamic_field(:item)
    dynamic_field(:graph)
  end

  @doc "Every kind of change a graph takes."
  @spec kinds() :: [atom()]
  def kinds, do: @kinds

  @doc "Every kind of change a graph takes, with the fields `build/1` refuses it without."
  @spec needs() :: [%{kind: atom(), needs: [atom()]}]
  def needs, do: Enum.map(@kinds, &%{kind: &1, needs: Map.fetch!(@required, &1)})

  @doc """
  Builds an op from raw event params, with string or atom keys. Numbers that arrive as text are
  read, and the fields the op's kind needs must be there: a `:place` without `x`, or a
  `:set_data` without a `path`, is refused here.
  """
  @spec build(map()) :: {:ok, t()} | {:error, term()}
  def build(params) when is_map(params) do
    with {:ok, normalized} <- normalize(params),
         {:ok, op} <- builder(normalized) do
      validate_required(op)
    end
  end

  defp normalize(params) do
    params = Map.new(params, fn {key, value} -> {to_string(key), value} end)

    with {:ok, kind} <- kind(params["kind"]) do
      normalized =
        %{
          kind: kind,
          id: params["id"],
          container: params["container"],
          index: integer(params["index"]),
          x: integer(params["x"]),
          y: integer(params["y"]),
          label: params["label"],
          path: path(params["path"]),
          value: params["value"],
          item: params["item"],
          graph: params["graph"]
        }
        |> Enum.reject(fn {_key, value} -> is_nil(value) end)
        |> Map.new()

      {:ok, normalized}
    end
  end

  defp kind(kind) when is_atom(kind) and kind in @kinds, do: {:ok, kind}

  defp kind(kind) when is_binary(kind) do
    case Enum.find(@kinds, &(Atom.to_string(&1) == kind)) do
      nil -> refused(:kind, gettext("unknown kind"))
      known -> {:ok, known}
    end
  end

  defp kind(_kind), do: refused(:kind, gettext("kind is required"))

  defp integer(value) when is_integer(value), do: value

  defp integer(value) when is_binary(value) do
    case Integer.parse(value) do
      {number, ""} -> number
      _not_a_number -> value
    end
  end

  defp integer(value) when is_float(value), do: round(value)
  defp integer(value), do: value

  defp path(path) when is_binary(path), do: String.split(path, ".", trim: true)
  defp path(path), do: path

  defp validate_required(%{kind: kind} = op) do
    case Enum.reject(Map.fetch!(@required, kind), &present?(Map.get(op, &1))) do
      [] ->
        {:ok, op}

      [missing | _rest] ->
        refused(missing, gettext("{$field} is required for {$kind}", field: missing, kind: kind))
    end
  end

  defp present?(nil), do: false
  defp present?(""), do: false
  defp present?([]), do: false
  defp present?(map) when map == %{}, do: false
  defp present?(_value), do: true

  defp refused(field, message), do: {:error, [%{field: field, message: message}]}

  @doc """
  Applies a validated op to a graph.

  Returns `{:ok, graph}`, `{:ok, graph, id}` for the ops that make an item the editor selects
  next, or `{:error, sentence}`.
  """
  @spec apply_to(t(), Graph.t()) ::
          {:ok, Graph.t()} | {:ok, Graph.t(), String.t()} | {:error, String.t()}
  def apply_to(%{kind: :add_container, item: item}, graph) do
    with {:ok, container} <- built(Container, minted(item, "c")),
         :ok <- free(graph, container.id) do
      {:ok, %{graph | containers: graph.containers ++ [container]}, container.id}
    end
  end

  def apply_to(%{kind: :add_node} = op, graph) do
    attrs = op.item |> minted("n") |> Map.put("container", op.container)

    with {:ok, node} <- built(Node, attrs),
         :ok <- free(graph, node.id),
         :ok <- boxed(graph, op.container) do
      {:ok, slotted(graph, node, op.index), node.id}
    end
  end

  def apply_to(%{kind: :move_node} = op, graph) do
    with {:ok, node} <- fetch(graph.nodes, op.id),
         {:ok, _container} <- fetch(graph.containers, op.container) do
      moved = graph |> lifted(node) |> slotted(%{node | container: op.container}, op.index)
      {:ok, moved}
    end
  end

  def apply_to(%{kind: :place} = op, graph) do
    with {:ok, _container} <- fetch(graph.containers, op.id) do
      {x, y} = Layout.clamp(op.x, op.y)
      {:ok, %{graph | containers: changed(graph.containers, op.id, &%{&1 | x: x, y: y})}}
    end
  end

  def apply_to(%{kind: :nest} = op, graph) do
    into = if op.container in [nil, ""], do: nil, else: op.container

    with {:ok, _container} <- fetch(graph.containers, op.id),
         :ok <- nestable(graph, op.id, into) do
      {:ok, nested(graph, op.id, into, op.index)}
    end
  end

  def apply_to(%{kind: :rename} = op, graph) do
    with {:ok, collection} <- holding(graph, op.id) do
      {:ok,
       Map.update!(
         graph,
         collection,
         &changed(&1, op.id, fn item -> %{item | label: op.label} end)
       )}
    end
  end

  def apply_to(%{kind: :set_data} = op, graph) do
    with {:ok, collection} <- holding(graph, op.id) do
      put = &%{&1 | data: data_at(&1.data || %{}, op.path, op.value)}
      {:ok, Map.update!(graph, collection, &changed(&1, op.id, put))}
    end
  end

  def apply_to(%{kind: :remove_node} = op, graph) do
    with {:ok, node} <- fetch(graph.nodes, op.id) do
      left = graph |> lifted(node) |> without(MapSet.new([op.id]))
      {:ok, left}
    end
  end

  def apply_to(%{kind: :remove_container} = op, graph) do
    with {:ok, _container} <- fetch(graph.containers, op.id) do
      inside = for node <- Graph.nodes_of(graph, op.id), do: node.id
      {:ok, without(graph, MapSet.new([op.id | inside]))}
    end
  end

  def apply_to(%{kind: :add_edge, item: item}, graph) do
    with {:ok, edge} <- built(Edge, minted(item, "e")),
         :ok <- free(graph, edge.id),
         :ok <- joins(graph, edge) do
      {:ok, %{graph | edges: graph.edges ++ [edge]}, edge.id}
    end
  end

  def apply_to(%{kind: :set_edge} = op, graph) do
    with {:ok, edge} <- fetch(graph.edges, op.id),
         {:ok, next} <- built(Edge, Map.merge(Map.from_struct(edge), edge_changes(op.item))),
         :ok <- joins(graph, next) do
      {:ok, %{graph | edges: changed(graph.edges, op.id, fn _edge -> next end)}}
    end
  end

  def apply_to(%{kind: :move_edge, index: index} = op, graph) do
    with {:ok, edge} <- fetch(graph.edges, op.id) do
      siblings = Enum.filter(graph.edges, &(&1.from == edge.from))

      case index < length(siblings) do
        true -> {:ok, %{graph | edges: reordered(graph.edges, siblings, edge, index)}}
        false -> {:error, gettext("There is no such place among the lines that leave it.")}
      end
    end
  end

  def apply_to(%{kind: :remove_edge} = op, graph) do
    with {:ok, _edge} <- fetch(graph.edges, op.id) do
      {:ok, %{graph | edges: Enum.reject(graph.edges, &(&1.id == op.id))}}
    end
  end

  def apply_to(%{kind: :replace, graph: whole}, _graph) do
    case Graph.builder(whole) do
      {:ok, graph} -> {:ok, graph}
      {:error, errors} -> {:error, sentence(errors)}
    end
  end

  defp built(module, attrs) do
    case module.builder(attrs) do
      {:ok, item} -> {:ok, item}
      {:error, errors} -> {:error, sentence(errors)}
    end
  end

  defp sentence([%{message: message} | _rest]) when is_binary(message), do: message
  defp sentence(_errors), do: gettext("That change does not fit the graph.")

  defp minted(item, prefix) do
    item = Map.new(item || %{}, fn {key, value} -> {to_string(key), value} end)

    case item["id"] do
      id when is_binary(id) and id != "" -> item
      _none -> Map.put(item, "id", new_id(prefix))
    end
  end

  defp free(graph, id) do
    case Graph.get(graph, id) do
      nil -> :ok
      _taken -> {:error, gettext("Something on the canvas already has the id {$id}.", id: id)}
    end
  end

  defp fetch(items, id) do
    case Enum.find(items, &(&1.id == id)) do
      nil -> {:error, gone()}
      item -> {:ok, item}
    end
  end

  defp boxed(_graph, nil), do: :ok

  defp boxed(graph, id) do
    with {:ok, _container} <- fetch(graph.containers, id), do: :ok
  end

  defp gone, do: gettext("That is no longer on the canvas.")

  defp nestable(_graph, _id, nil), do: :ok
  defp nestable(_graph, id, id), do: {:error, gettext("A container cannot sit inside itself.")}

  defp nestable(graph, id, into) do
    case Graph.get(graph, into) do
      %Container{} = container ->
        case inside?(graph, container, id) do
          true -> {:error, gettext("A container cannot sit inside one of its own.")}
          false -> :ok
        end

      _other ->
        {:error, gone()}
    end
  end

  # Whether `container` sits, at any depth, inside the container `id`.
  defp inside?(_graph, %Container{parent: nil}, _id), do: false
  defp inside?(_graph, %Container{parent: id}, id), do: true

  defp inside?(graph, %Container{parent: parent}, id),
    do: inside?(graph, Graph.get(graph, parent), id)

  defp inside?(_graph, _gone, _id), do: false

  defp holding(graph, id) do
    Enum.find_value([:containers, :nodes, :edges], {:error, gone()}, fn collection ->
      Enum.any?(Map.fetch!(graph, collection), &(&1.id == id)) && {:ok, collection}
    end)
  end

  defp changed(items, id, change),
    do: Enum.map(items, &if(&1.id == id, do: change.(&1), else: &1))

  # The edges with `edge` at `index` among its siblings (the edges that share its `from`): the
  # siblings take their places in the list in their new order, every other edge stays put.
  defp reordered(edges, siblings, edge, index) do
    order = siblings |> List.delete(edge) |> List.insert_at(index, edge)

    edges
    |> Enum.map_reduce(order, fn
      %Edge{from: from}, [next | rest] when from == edge.from -> {next, rest}
      other, rest -> {other, rest}
    end)
    |> elem(0)
  end

  defp joins(graph, %Edge{from: from, to: to}) do
    case Enum.reject([from, to], &ending?(graph, &1)) do
      [] -> :ok
      [missing | _rest] -> {:error, gettext("{$id} is not on the canvas.", id: missing)}
    end
  end

  defp ending?(graph, id),
    do: Enum.any?(graph.containers, &(&1.id == id)) or Enum.any?(graph.nodes, &(&1.id == id))

  defp edge_changes(item) do
    for {key, value} <- item, (name = to_string(key)) in @edge_fields, into: %{} do
      {String.to_existing_atom(name), value}
    end
  end

  # A node in a container goes to the slot `index` among what the container holds; one with no
  # index after the container's last node, the inner containers keeping their places (a paste
  # adds a container's nodes so); one in a graph without containers to `index` among the other
  # loose nodes.
  defp slotted(graph, %Node{container: home} = node, index)
       when is_binary(home) and is_integer(index) do
    members = Graph.members(graph, home)
    at = slot(index, members)
    before = members |> Enum.take(at) |> Enum.count(&match?(%Node{}, &1))
    added = %{graph | nodes: placed(graph.nodes, node, before)}
    Graph.seat(added, home, List.insert_at(members, at, node))
  end

  defp slotted(graph, node, index), do: %{graph | nodes: placed(graph.nodes, node, index)}

  # The graph without the node, the containers inside its container kept where they were drawn.
  defp lifted(graph, %Node{id: id, container: home}) do
    rest = %{graph | nodes: Enum.reject(graph.nodes, &(&1.id == id))}

    case home do
      nil -> rest
      home -> Graph.seat(rest, home, Enum.reject(Graph.members(graph, home), &(&1.id == id)))
    end
  end

  defp nested(graph, id, nil, _index),
    do: %{graph | containers: changed(graph.containers, id, &%{&1 | parent: nil, place: nil})}

  defp nested(graph, id, into, index) do
    members = graph |> Graph.members(into) |> Enum.reject(&(&1.id == id))
    moved = %{graph | containers: changed(graph.containers, id, &%{&1 | parent: into})}
    Graph.seat(moved, into, List.insert_at(members, slot(index, members), Graph.get(moved, id)))
  end

  defp slot(index, members) when is_integer(index), do: min(index, length(members))
  defp slot(_index, members), do: length(members)

  # `index` counts the container's own nodes; the node goes before the one now at that place, or
  # after the container's last node when there is none, or at the end of the list.
  defp placed(nodes, node, index) do
    siblings = Enum.filter(nodes, &(&1.container == node.container))

    case {is_integer(index) && Enum.at(siblings, index), List.last(siblings)} do
      {%Node{id: before}, _last} -> insert_at(nodes, node, before, 0)
      {_none, %Node{id: last}} -> insert_at(nodes, node, last, 1)
      {_none, nil} -> nodes ++ [node]
    end
  end

  defp insert_at(nodes, node, anchor, shift) do
    at = Enum.find_index(nodes, &(&1.id == anchor)) + shift
    List.insert_at(nodes, at, node)
  end

  defp without(graph, ids) do
    %{
      graph
      | containers: Enum.reject(graph.containers, &MapSet.member?(ids, &1.id)),
        nodes: Enum.reject(graph.nodes, &MapSet.member?(ids, &1.id)),
        edges:
          Enum.reject(graph.edges, &(MapSet.member?(ids, &1.from) or MapSet.member?(ids, &1.to)))
    }
  end

  defp data_at(data, [key], nil), do: Map.delete(data, key)
  defp data_at(data, [key], value), do: Map.put(data, key, value)

  defp data_at(data, [key | rest], value) do
    inner =
      case Map.get(data, key) do
        %{} = map -> map
        _other -> %{}
      end

    Map.put(data, key, data_at(inner, rest, value))
  end

  @doc """
  A new id for an item the builder adds: `prefix`, `_`, then eight lower-case letters and digits
  (`c_k3j9x0aa`). Short and plain on purpose, so a kind whose own keys are narrower than the
  builder's (a workflow's group key: lower case, at most 24) takes it as it is, and every op that
  names the item afterwards in the same undo step still finds it.
  """
  @spec new_id(String.t()) :: String.t()
  def new_id(prefix) do
    suffix =
      for _ <- 1..8, into: "", do: <<Enum.random(~c"abcdefghijklmnopqrstuvwxyz0123456789")>>

    prefix <> "_" <> suffix
  end

  @doc """
  What `kind` calls a node, a container and an edge, one and more than one, translated: its
  `graph words` (`MishkaCmsCore.Builder.Kind`), the builder's own words for a kind that says none
  or for no kind (`nil`).
  """
  @spec words(module() | nil) :: %{atom() => String.t()}
  def words(nil), do: translated(@words)

  def words(kind) when is_atom(kind),
    do: kind |> Info.graph_words!() |> Keyword.take(Keyword.keys(@words)) |> translated()

  defp translated(words),
    do: Map.new(words, fn {key, word} -> {key, Gettext.gettext(MishkaCmsCore.Gettext, word)} end)

  @doc "A short line for the undo history and the plugin payload, in the kind's `words/1`."
  @spec label(t() | map(), %{atom() => String.t()}) :: String.t()
  def label(op, words \\ words(nil))

  def label(%{kind: :add_container}, w),
    do: Localized.plain("default", gettext_noop("Added a {$container}"), container: w.container)

  def label(%{kind: :add_node}, w),
    do: Localized.plain("default", gettext_noop("Added a {$node}"), node: w.node)

  def label(%{kind: :move_node}, w),
    do: Localized.plain("default", gettext_noop("Moved a {$node}"), node: w.node)

  def label(%{kind: :place}, w),
    do: Localized.plain("default", gettext_noop("Moved a {$container}"), container: w.container)

  def label(%{kind: :nest, container: into}, w) when into in [nil, ""],
    do:
      Localized.plain("default", gettext_noop("Took a {$container} out"), container: w.container)

  def label(%{kind: :nest}, w),
    do:
      Localized.plain("default", gettext_noop("Put a {$container} inside another"),
        container: w.container
      )

  def label(%{kind: :rename, label: label}, _w),
    do: Localized.plain("default", gettext_noop("Renamed to {$label}"), label: label)

  def label(%{kind: :set_data, path: path}, _w),
    do: Localized.plain("default", gettext_noop("Set {$path}"), path: Enum.join(path, "."))

  def label(%{kind: :remove_node}, w),
    do: Localized.plain("default", gettext_noop("Removed a {$node}"), node: w.node)

  def label(%{kind: :remove_container}, w),
    do: Localized.plain("default", gettext_noop("Removed a {$container}"), container: w.container)

  def label(%{kind: :add_edge}, w),
    do: Localized.plain("default", gettext_noop("Added a {$edge}"), edge: w.edge)

  def label(%{kind: :set_edge}, w),
    do: Localized.plain("default", gettext_noop("Changed a {$edge}"), edge: w.edge)

  def label(%{kind: :move_edge}, w),
    do: Localized.plain("default", gettext_noop("Moved a {$edge} in its order"), edge: w.edge)

  def label(%{kind: :remove_edge}, w),
    do: Localized.plain("default", gettext_noop("Removed a {$edge}"), edge: w.edge)

  def label(%{kind: :replace}, _w), do: gettext("Replaced the whole graph")
end
