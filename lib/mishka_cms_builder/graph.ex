# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Container do
  @moduledoc """
  A box on a graph canvas that holds nodes: a workflow's group. `x` and `y` are where its top left
  corner sits on the stage, in stage pixels. `parent` is the container it sits inside, or `nil` for
  one placed on the stage. `place` is where it sits among its parent's nodes: after that many of
  them, or after all of them when `nil` (`MishkaCmsBuilder.Graph.members/2`); the canvas draws it
  there (`MishkaCmsBuilder.Graph.Layout`). `data` is the kind's own map, which the builder never
  reads inside.
  """
  use GuardedStruct

  guardedstruct do
    field(:id, String.t(),
      enforce: true,
      derives: "sanitize(trim) validate(string, not_empty, max_len=80)"
    )

    field(:label, String.t(), default: "", derives: "validate(string, max_len=200)")
    field(:badge, String.t(), derives: "validate(string, max_len=80)")
    field(:note, String.t(), derives: "validate(string, max_len=2000)")
    field(:x, integer(), default: 8, derives: "validate(integer)")
    field(:y, integer(), default: 8, derives: "validate(integer)")
    field(:parent, String.t(), derives: "validate(string, max_len=80)")
    field(:place, integer(), derives: "validate(integer, min_len=0)")
    dynamic_field(:data)
  end
end

defmodule MishkaCmsBuilder.Graph.Node do
  @moduledoc """
  One node of a graph: a workflow's step. `container` is the id of the container it sits in (`nil`
  in a graph without containers), and its place among that container's nodes is its order in
  `MishkaCmsBuilder.Graph`'s `nodes`; the containers inside the same container sit between them by
  their `place`. `type` is the kind's own type name; `line` is the second line
  drawn under the label; `tone` and `icon` are names the kind's node component reads. `data` is the
  kind's own map.
  """
  use GuardedStruct

  guardedstruct do
    field(:id, String.t(),
      enforce: true,
      derives: "sanitize(trim) validate(string, not_empty, max_len=80)"
    )

    field(:container, String.t(), derives: "validate(string, max_len=80)")
    field(:type, String.t(), derives: "validate(string, max_len=120)")
    field(:label, String.t(), default: "", derives: "validate(string, max_len=200)")
    field(:line, String.t(), derives: "validate(string, max_len=200)")
    field(:tone, String.t(), derives: "validate(string, max_len=40)")
    field(:icon, String.t(), derives: "validate(string, max_len=80)")
    dynamic_field(:data)
  end
end

defmodule MishkaCmsBuilder.Graph.Edge do
  @moduledoc """
  A connection from one container (or node) to another: a workflow's pipe. `from` and `to` are ids.
  `on` is the kind's name for when it is taken (a condition's answer), `label` is drawn on it,
  `tone` colours it (`:plain`, `:ok`, `:no` or `:loop`, a tone the kind's document adds with
  `edge_colours/0`, kept as its string name, such as `"on_timeout"`, or any colour as a
  `"#rrggbb"` hex value, kept in lower case), and `max_visits` caps a loop.
  `data` is the kind's own map.
  """
  use GuardedStruct
  use Gettext, backend: MishkaCmsCore.Gettext

  @tones [:plain, :ok, :no, :loop]
  @tone_name ~r/^[a-z][a-z0-9_]{0,39}$/
  @hex ~r/\A#[0-9a-f]{6}\z/

  guardedstruct do
    field(:id, String.t(),
      enforce: true,
      derives: "sanitize(trim) validate(string, not_empty, max_len=80)"
    )

    field(:from, String.t(),
      enforce: true,
      derives: "sanitize(trim) validate(string, not_empty, max_len=80)"
    )

    field(:to, String.t(),
      enforce: true,
      derives: "sanitize(trim) validate(string, not_empty, max_len=80)"
    )

    field(:on, String.t(), derives: "validate(string, max_len=80)")
    field(:label, String.t(), derives: "validate(string, max_len=200)")
    field(:tone, atom() | String.t(), default: :plain, validator: {__MODULE__, :tone})
    field(:max_visits, integer(), derives: "validate(integer, min_len=1)")
    dynamic_field(:data)
  end

  @doc "The builder's own tones an edge is drawn in; a kind's document may add more by name."
  @spec tones() :: [atom()]
  def tones, do: @tones

  @doc false
  @spec tone(atom(), term()) :: {:ok, atom(), atom() | String.t()} | {:error, atom(), String.t()}
  def tone(field, tone) when tone in @tones, do: {:ok, field, tone}

  def tone(field, "#" <> _digits = tone) do
    case Regex.match?(@hex, String.downcase(tone)) do
      true -> {:ok, field, String.downcase(tone)}
      false -> {:error, field, gettext("unknown tone")}
    end
  end

  def tone(field, tone) when is_binary(tone) do
    case {Enum.find(@tones, &(Atom.to_string(&1) == tone)), Regex.match?(@tone_name, tone)} do
      {nil, true} -> {:ok, field, tone}
      {nil, false} -> {:error, field, gettext("unknown tone")}
      {known, _name} -> {:ok, field, known}
    end
  end

  def tone(field, _tone), do: {:error, field, gettext("unknown tone")}

  @doc "Whether `tone` is a colour of its own, a `\"#rrggbb\"` hex value, rather than a tone's name."
  @spec hex?(term()) :: boolean()
  def hex?(tone) when is_binary(tone), do: Regex.match?(@hex, tone)
  def hex?(_tone), do: false
end

defmodule MishkaCmsBuilder.Graph do
  @moduledoc """
  The document of a `:graph` editor kind: containers placed on a stage, nodes inside them, and
  edges between them.

  It is plain data the kind owns the meaning of. A kind's `load/1`
  (`MishkaCmsCore.Builder.Kind.Document`) answers it as plain maps, which the builder casts with
  `builder/1`, and every kind callback is handed it back as `dump/1` writes it. Ids are the kind's and are kept as they are, so a
  workflow's `steps.<id>.output` paths stay true. Every item carries a `data` map the builder never
  reads inside: a step's settings, a group's rules.

    * `containers` — `MishkaCmsBuilder.Graph.Container`, in the order they were added.
    * `nodes` — `MishkaCmsBuilder.Graph.Node`; the order of a container's nodes is their order here.
    * `edges` — `MishkaCmsBuilder.Graph.Edge`.
    * `meta` — the kind's own map for the whole document.

  `builder/1` refuses a graph that does not hold together: two items with one id, a node in a
  container that is not there, or an edge from or to nothing. Every change goes through
  `MishkaCmsBuilder.Graph.Op`, which keeps it so.
  """
  use GuardedStruct
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.Graph.Container
  alias MishkaCmsBuilder.Graph.Edge
  alias MishkaCmsBuilder.Graph.Node

  guardedstruct main_validator: {__MODULE__, :whole} do
    field(:containers, list(struct()), default: [], structs: Container)
    field(:nodes, list(struct()), default: [], structs: Node)
    field(:edges, list(struct()), default: [], structs: Edge)
    dynamic_field(:meta)
  end

  @typedoc "Anything on the canvas that has an id."
  @type item :: Container.t() | Node.t() | Edge.t()

  @doc false
  @spec whole(map()) :: {:ok, map()} | {:error, [map()]}
  def whole(attrs) do
    containers = Map.get(attrs, :containers) || []
    nodes = Map.get(attrs, :nodes) || []
    edges = Map.get(attrs, :edges) || []

    case problems(containers, nodes, edges) do
      [] -> {:ok, attrs}
      errors -> {:error, errors}
    end
  end

  defp problems(containers, nodes, edges) do
    ids = Enum.map(containers ++ nodes ++ edges, &id_of/1)
    boxes = MapSet.new(containers, &id_of/1)
    ends = MapSet.union(boxes, MapSet.new(nodes, &id_of/1))

    Enum.concat([
      for(
        id <- Enum.uniq(ids -- Enum.uniq(ids)),
        do: problem(:id, gettext("{$id} is used twice.", id: id))
      ),
      for(
        node <- nodes,
        container = field_of(node, :container),
        not is_nil(container) and not MapSet.member?(boxes, container),
        do:
          problem(
            :nodes,
            gettext("{$id} sits in {$container}, which is not there.",
              id: id_of(node),
              container: container
            )
          )
      ),
      for(
        container <- containers,
        parent = field_of(container, :parent),
        not is_nil(parent) and not MapSet.member?(boxes, parent),
        do:
          problem(
            :containers,
            gettext("{$id} sits in {$parent}, which is not there.",
              id: id_of(container),
              parent: parent
            )
          )
      ),
      for(
        container <- containers,
        circle?(container, Map.new(containers, &{id_of(&1), field_of(&1, :parent)})),
        do: problem(:containers, gettext("{$id} sits inside itself.", id: id_of(container)))
      ),
      for(
        edge <- edges,
        side <- [:from, :to],
        not MapSet.member?(ends, field_of(edge, side)),
        do:
          problem(
            :edges,
            gettext("{$id} joins {$end}, which is not there.",
              id: id_of(edge),
              end: field_of(edge, side)
            )
          )
      )
    ])
  end

  defp problem(field, message), do: %{field: field, action: :graph, message: message}

  # Following a container's parents comes back to it.
  defp circle?(container, parents),
    do: circle?(parents[id_of(container)], parents, MapSet.new([id_of(container)]))

  defp circle?(nil, _parents, _seen), do: false

  defp circle?(id, parents, seen) do
    case MapSet.member?(seen, id) do
      true -> true
      false -> circle?(parents[id], parents, MapSet.put(seen, id))
    end
  end

  defp id_of(item), do: field_of(item, :id)
  defp field_of(item, key), do: Map.get(item, key) || Map.get(item, Atom.to_string(key))

  @doc """
  Plain maps a kind can store as they are, a JSON column or a version row, with no builder struct
  in them; `builder(dump(graph))` gives the same graph back.
  """
  @spec dump(t()) :: map()
  def dump(%__MODULE__{} = graph) do
    %{
      containers: Enum.map(graph.containers, &Map.from_struct/1),
      nodes: Enum.map(graph.nodes, &Map.from_struct/1),
      edges: Enum.map(graph.edges, &Map.from_struct/1),
      meta: graph.meta
    }
  end

  @doc "The container, node or edge with `id`, or `nil`."
  @spec get(t(), String.t() | nil) :: item() | nil
  def get(%__MODULE__{} = graph, id) when is_binary(id) do
    Enum.find(graph.containers, &(&1.id == id)) || Enum.find(graph.nodes, &(&1.id == id)) ||
      Enum.find(graph.edges, &(&1.id == id))
  end

  def get(_graph, _id), do: nil

  @doc "The nodes of container `id`, in their order."
  @spec nodes_of(t(), String.t()) :: [Node.t()]
  def nodes_of(%__MODULE__{nodes: nodes}, id), do: Enum.filter(nodes, &(&1.container == id))

  @doc "The containers that sit inside container `id`, in their order."
  @spec children(t(), String.t()) :: [Container.t()]
  def children(%__MODULE__{containers: containers}, id),
    do: Enum.filter(containers, &(&1.parent == id))

  @doc "The containers placed on the stage: those inside no other."
  @spec top(t()) :: [Container.t()]
  def top(%__MODULE__{containers: containers}), do: Enum.filter(containers, &is_nil(&1.parent))

  @doc "The edges that leave the container or node `id`."
  @spec edges_from(t(), String.t()) :: [Edge.t()]
  def edges_from(%__MODULE__{edges: edges}, id), do: Enum.filter(edges, &(&1.from == id))

  @doc """
  What container `id` holds, top to bottom as the canvas draws it: its nodes in their order, and
  each container inside it at its `place`, after that many of the nodes (after all of them when
  the place is `nil` or past the last one). Containers at one place keep their order in
  `containers`. A workflow's run walks a group's steps and inner groups in this same order.

  In place of the graph and the id it takes the container's nodes and inner containers when they
  are already at hand, each list in its order in the graph.
  """
  @spec members(t() | [Node.t()], String.t() | [Container.t()]) :: [Node.t() | Container.t()]
  def members(%__MODULE__{} = graph, id), do: members(nodes_of(graph, id), children(graph, id))

  def members(nodes, []) when is_list(nodes), do: nodes

  def members(nodes, kids) when is_list(nodes) do
    count = length(nodes)

    kids
    |> Enum.map(&{min(&1.place || count, count), &1})
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.reverse()
    |> Enum.reduce(nodes, fn {at, kid}, acc -> List.insert_at(acc, at, kid) end)
  end

  @doc """
  The graph with container `id` holding `members` in that order, `members/2`'s answer after a
  change: its nodes take that order among themselves, each container inside it takes the place it
  has there (`nil` when no node comes after it), and those containers take that order in
  `containers`. `members` holds every node and inner container of `id` and nothing else.
  """
  @spec seat(t(), String.t(), [Node.t() | Container.t()]) :: t()
  def seat(%__MODULE__{} = graph, id, members) do
    {places, _count} =
      Enum.flat_map_reduce(members, 0, fn
        %Node{}, count -> {[], count + 1}
        %Container{id: kid}, count -> {[{kid, count}], count}
      end)

    total = Enum.count(members, &match?(%Node{}, &1))
    places = for {kid, count} <- places, into: %{}, do: {kid, if(count < total, do: count)}

    order = fn items, held -> in_order(items, held, Enum.filter(members, &held.(&1))) end
    node? = &match?(%Node{container: ^id}, &1)
    kid? = &match?(%Container{parent: ^id}, &1)

    containers =
      graph.containers
      |> order.(kid?)
      |> Enum.map(fn
        %Container{parent: ^id, id: kid} = container -> %{container | place: places[kid]}
        container -> container
      end)

    %{graph | nodes: order.(graph.nodes, node?), containers: containers}
  end

  # The items `held` picks take the places those items already have in `items`, in `wanted`'s
  # order, matched by id.
  defp in_order(items, held, wanted) do
    by_id = Map.new(items, &{&1.id, &1})

    {placed, _rest} =
      Enum.map_reduce(items, Enum.map(wanted, & &1.id), fn item, ids ->
        case {held.(item), ids} do
          {true, [next | rest]} -> {by_id[next], rest}
          {_other, ids} -> {item, ids}
        end
      end)

    placed
  end

  @doc """
  Every container on the stage, then what it holds in `members/2`'s order, each container inside
  it followed by what that one holds, then the nodes that sit in no container: the order the
  Outline view and the Layers tab list them in.
  """
  @spec walk(t()) :: [Container.t() | Node.t()]
  def walk(%__MODULE__{} = graph) do
    boxed = graph |> top() |> Enum.flat_map(&walked(graph, &1))
    boxed ++ Enum.filter(graph.nodes, &is_nil(&1.container))
  end

  defp walked(graph, %Container{} = container),
    do: [container | Enum.flat_map(members(graph, container.id), &walked(graph, &1))]

  defp walked(_graph, %Node{} = node), do: [node]
end
