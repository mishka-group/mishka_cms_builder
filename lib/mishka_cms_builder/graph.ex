# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Container do
  @moduledoc """
  A box on a graph canvas that holds nodes: a workflow's group. `x` and `y` are where its top left
  corner sits on the stage, in stage pixels. `parent` is the container it sits inside, drawn under
  the parent's nodes (`MishkaCmsBuilder.Graph.Layout`), or `nil` for one placed on the stage.
  `data` is the kind's own map, which the builder never reads inside.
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
    dynamic_field(:data)
  end
end

defmodule MishkaCmsBuilder.Graph.Node do
  @moduledoc """
  One node of a graph: a workflow's step. `container` is the id of the container it sits in (`nil`
  in a graph without containers), and its place among that container's nodes is its order in
  `MishkaCmsBuilder.Graph`'s `nodes`. `type` is the kind's own type name; `line` is the second line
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
  `tone` colours it (`:plain`, `:ok`, `:no` or `:loop`), and `max_visits` caps a loop. `data` is the
  kind's own map.
  """
  use GuardedStruct
  use Gettext, backend: MishkaCmsCore.Gettext

  @tones [:plain, :ok, :no, :loop]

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
    field(:tone, atom(), default: :plain, validator: {__MODULE__, :tone})
    field(:max_visits, integer(), derives: "validate(integer, min_len=1)")
    dynamic_field(:data)
  end

  @doc "The tones an edge is drawn in."
  @spec tones() :: [atom()]
  def tones, do: @tones

  @doc false
  @spec tone(atom(), term()) :: {:ok, atom(), atom()} | {:error, atom(), String.t()}
  def tone(field, tone) when tone in @tones, do: {:ok, field, tone}

  def tone(field, tone) when is_binary(tone) do
    case Enum.find(@tones, &(Atom.to_string(&1) == tone)) do
      nil -> {:error, field, gettext("unknown tone")}
      known -> {:ok, field, known}
    end
  end

  def tone(field, _tone), do: {:error, field, gettext("unknown tone")}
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
        do: problem(:id, gettext("%{id} is used twice.", id: id))
      ),
      for(
        node <- nodes,
        container = field_of(node, :container),
        not is_nil(container) and not MapSet.member?(boxes, container),
        do:
          problem(
            :nodes,
            gettext("%{id} sits in %{container}, which is not there.",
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
            gettext("%{id} sits in %{parent}, which is not there.",
              id: id_of(container),
              parent: parent
            )
          )
      ),
      for(
        container <- containers,
        circle?(container, Map.new(containers, &{id_of(&1), field_of(&1, :parent)})),
        do: problem(:containers, gettext("%{id} sits inside itself.", id: id_of(container)))
      ),
      for(
        edge <- edges,
        side <- [:from, :to],
        not MapSet.member?(ends, field_of(edge, side)),
        do:
          problem(
            :edges,
            gettext("%{id} joins %{end}, which is not there.",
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
  Every container followed by its nodes, then the nodes that sit in no container: the order the
  Outline view lists them in.
  """
  @spec walk(t()) :: [Container.t() | Node.t()]
  def walk(%__MODULE__{} = graph) do
    boxed = Enum.flat_map(graph.containers, &[&1 | nodes_of(graph, &1.id)])
    boxed ++ Enum.filter(graph.nodes, &is_nil(&1.container))
  end
end
