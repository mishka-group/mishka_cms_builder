# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Clipboard do
  @moduledoc """
  Copy, cut, paste and duplicate on the graph canvas, inside one document.

  `copy/2` takes the parts of a graph a set of ids names: each container with every container
  inside it and all their nodes, each lone node, and the edges whose two ends are both among
  them. The copy is plain data (the shape `MishkaCmsBuilder.Graph.dump/1` gives), so the canvas's
  hook keeps it in the page and hands it back to paste.

  `paste/3` turns a copy into the op params that add it again, as one undo step. A part whose id
  is still on the canvas (a copy) gets a new id and "copy" after its name; one whose id is free
  again (a cut) comes back as it was:

    * the containers on the stage land with the top left corner of their box at `:at`, or `:shift`
      px down and right of where they were copied from (a duplicate);
    * a copy of nodes alone goes into the container `:into` names, or into a new container at
      `:at`;
    * every copied node is handed to `:fresh` first (the kind's `new_node/3` with `copy_of`, when
      it answers one) for its new id and name; without one it gets a new id and "copy" after it.
      `:allowed` is asked of every pasted node first, copied or cut, and answers `:ok` or
      `{:error, sentence}` (a step type this person may not add), which refuses the paste;
      `:fresh` may refuse a copy with `{:error, sentence}` (a part a workflow allows once), and the
      paste is refused with that sentence;
    * an edge whose two ends came along is made again between the new ones; an edge to a part that
      was not copied is not.

  The ops go through the kind's `check/3` like any other change, so a part the kind allows only
  once (a workflow's trigger) is refused with the kind's sentence.

  ## Kept in the browser

  `sign/3` turns the page's copy into an encrypted `Phoenix.Token` bound to the person, the editor
  kind and the site the document belongs to, which the page keeps in the browser tab's
  `sessionStorage`, so a copy survives a reload and pastes into another document of the same kind
  and site. The browser cannot read it (a step's settings may hold a secret). `verify/3` takes it
  back only when it decrypts, it is at most #{div(12 * 60 * 60, 3600)} hours old, at most
  #{div(64 * 1024, 1024)} KB, and it names the same person, kind and site; the paste then runs
  every check a paste on the page runs. Nothing the browser sends that this did not seal is ever
  pasted, and a copy too large to keep (`keepable?/1`) stays in the page only.

  A pasted node keeps the id it was given unless the canvas or another node of the same paste
  already has it (a kind's `new_node/3` answers each copy alone, so two copies of one type can be
  handed one id); then it takes that id with the first free number after it.
  """
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsCore.Localized

  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Op

  @typedoc "A copy: the containers, nodes and edges taken, as plain maps."
  @type clip :: %{containers: [map()], nodes: [map()], edges: [map()]}

  @typedoc """
  Who a kept copy belongs to: the person's id, the editor kind's key and the site of the document
  it was copied from (`nil` for none).
  """
  @type owner :: %{
          required(:user_id) => String.t(),
          required(:kind) => String.t(),
          optional(:site_id) => String.t() | nil
        }

  @salt "builder graph clipboard"
  @max_age 12 * 60 * 60
  @max_bytes 64 * 1024

  @doc "The page's copy (`{id, clip}`) as an encrypted token for `owner`, to keep in the browser."
  @spec sign(module(), {String.t(), clip()}, owner()) :: String.t()
  def sign(endpoint, {id, clip}, %{user_id: user_id, kind: kind} = owner),
    do:
      Phoenix.Token.encrypt(endpoint, @salt, %{
        id: id,
        clip: clip,
        user_id: user_id,
        kind: kind,
        site_id: owner[:site_id]
      })

  @doc "Whether a token from `sign/3` is small enough to keep in the browser and paste back."
  @spec keepable?(String.t()) :: boolean()
  def keepable?(token) when is_binary(token), do: byte_size(token) <= @max_bytes

  @doc """
  The copy a token from `sign/3` holds, when its signature holds, it is not too old, and it was
  signed for `owner`; `:error` otherwise.
  """
  @spec verify(module(), term(), owner()) :: {:ok, {String.t(), clip()}} | :error
  def verify(endpoint, token, %{user_id: user_id, kind: kind} = owner) when is_binary(token) do
    site_id = owner[:site_id]

    with true <- keepable?(token),
         {:ok, %{id: id, clip: %{} = clip, user_id: ^user_id, kind: ^kind, site_id: ^site_id}}
         when is_binary(id) <- Phoenix.Token.decrypt(endpoint, @salt, token, max_age: @max_age) do
      {:ok, {id, clip}}
    else
      _refused -> :error
    end
  end

  def verify(_endpoint, _token, _owner), do: :error

  @doc "The parts `ids` names, with what they hold and the edges among them."
  @spec copy(Graph.t(), [String.t()]) :: clip()
  def copy(%Graph{} = graph, ids) when is_list(ids) do
    wanted = MapSet.new(ids)
    containers = graph.containers |> Enum.filter(&MapSet.member?(wanted, &1.id)) |> inner(graph)
    held = MapSet.new(containers, & &1.id)

    nodes =
      Enum.filter(
        graph.nodes,
        &(MapSet.member?(held, &1.container) or MapSet.member?(wanted, &1.id))
      )

    ends = MapSet.union(held, MapSet.new(nodes, & &1.id))

    edges =
      Enum.filter(graph.edges, &(MapSet.member?(ends, &1.from) and MapSet.member?(ends, &1.to)))

    %Graph{containers: containers, nodes: nodes, edges: edges}
    |> Graph.dump()
    |> Map.take([:containers, :nodes, :edges])
  end

  defp inner(taken, graph) do
    kids = Enum.group_by(graph.containers, & &1.parent)
    walk(taken, kids, %{}, [])
  end

  defp walk([], _kids, _seen, acc), do: Enum.reverse(acc)

  defp walk([container | rest], kids, seen, acc) do
    case is_map_key(seen, container.id) do
      true ->
        walk(rest, kids, seen, acc)

      false ->
        walk(
          rest ++ Map.get(kids, container.id, []),
          kids,
          Map.put(seen, container.id, true),
          [container | acc]
        )
    end
  end

  @doc """
  The op params that add `clip` to `graph` with new ids, and the label of the undo step. `opts`:
  `:at` (`{x, y}` on the stage), `:shift` (px), `:into` (a container id), `:fresh` (a function
  from a node map to the node map to add), `:words` (the kind's, `MishkaCmsBuilder.Graph.Op.words/1`)
  and `:verb` (`:pasted`, or `:duplicated` for a copy made in place) name the step.
  """
  @spec paste(Graph.t(), map(), keyword()) :: {:ops, [map()], String.t()} | {:error, String.t()}
  def paste(%Graph{} = graph, clip, opts \\ []) do
    clip = plain(clip)

    case {clip.containers, clip.nodes} do
      {[], []} -> {:error, gettext("There is nothing to paste.")}
      {[], nodes} -> nodes_only(graph, nodes, clip.edges, opts)
      {containers, nodes} -> whole(graph, containers, nodes, clip.edges, opts)
    end
  end

  defp whole(graph, containers, nodes, edges, opts) do
    ids = Map.new(containers, &{&1["id"], new_id(graph, &1["id"], "c")})
    {dx, dy} = shift(containers, ids, opts)

    added =
      for container <- containers do
        parent = ids[container["parent"]]

        item =
          container
          |> Map.merge(%{"id" => ids[container["id"]], "parent" => parent})
          |> Map.put("label", named(graph, container))
          |> moved(parent, dx, dy)

        %{kind: :add_container, item: item}
      end

    with {:ok, node_ops, node_ids} <- node_ops(graph, nodes, &ids[&1["container"]], opts) do
      ops = added ++ node_ops ++ edge_ops(graph, edges, Map.merge(ids, node_ids))
      count = Enum.count(added, &top?/1)
      {:ops, ops, said(opts, count, :container, :containers)}
    end
  end

  defp top?(%{item: item}), do: is_nil(item["parent"])

  defp said(opts, count, one, many) do
    words = opts[:words] || Op.words(nil)
    bindings = [one: words[one], many: words[many]]

    case opts[:verb] do
      :duplicated ->
        Localized.plain(
          "default",
          gettext_noop(
            ".input {$count :number}\n.match $count\none {{Duplicated a {$one}}}\n* {{Duplicated {$count} {$many}}}"
          ),
          Map.put(Map.new(bindings), :count, count)
        )

      _pasted ->
        Localized.plain(
          "default",
          gettext_noop(
            ".input {$count :number}\n.match $count\none {{Pasted a {$one}}}\n* {{Pasted {$count} {$many}}}"
          ),
          Map.put(Map.new(bindings), :count, count)
        )
    end
  end

  defp nodes_only(graph, nodes, edges, opts) do
    {into, first} = holder(graph, nodes, opts)

    with {:ok, node_ops, node_ids} <- node_ops(graph, nodes, fn _node -> into end, opts) do
      label = said(opts, length(node_ops), :node, :nodes)
      {:ops, first ++ node_ops ++ edge_ops(graph, edges, node_ids), label}
    end
  end

  defp holder(graph, nodes, opts) do
    case opts[:into] && Graph.get(graph, opts[:into]) do
      %Graph.Container{id: into} ->
        {into, []}

      _none ->
        id = Op.new_id("c")
        {x, y} = Keyword.get(opts, :at, {40, 40})
        item = %{"id" => id, "label" => named(graph, hd(nodes)), "x" => x, "y" => y}
        {id, [%{kind: :add_container, item: item}]}
    end
  end

  defp node_ops(graph, nodes, container_of, opts) do
    fresh = Keyword.get(opts, :fresh, &fresh/1)
    allowed = Keyword.get(opts, :allowed, fn _node -> :ok end)

    made =
      Enum.reduce_while(nodes, {[], %{}}, fn node, {ops, ids} ->
        case pasted_node(graph, node, fresh, allowed) do
          {:error, sentence} ->
            {:halt, {:error, sentence}}

          made ->
            id = free(graph, made["id"], Map.values(ids))
            op = %{kind: :add_node, container: container_of.(node), item: Map.put(made, "id", id)}
            {:cont, {[op | ops], Map.put(ids, node["id"], id)}}
        end
      end)

    case made do
      {:error, sentence} -> {:error, sentence}
      {ops, ids} -> {:ok, Enum.reverse(ops), ids}
    end
  end

  defp pasted_node(graph, node, fresh, allowed) do
    plain = Map.delete(node, "container")

    with :ok <- allowed.(node), do: as_pasted(Graph.get(graph, node["id"]), plain, fresh)
  end

  defp as_pasted(nil, plain, _fresh), do: plain
  defp as_pasted(_taken, plain, fresh), do: with(%{} = made <- fresh.(plain), do: plain_map(made))

  defp free(_graph, nil, _used), do: Op.new_id("n")

  defp free(graph, id, used) do
    taken? = &(Graph.get(graph, &1) != nil or &1 in used)

    case taken?.(id) do
      false ->
        id

      true ->
        2
        |> Stream.iterate(&(&1 + 1))
        |> Stream.map(&"#{id}_#{&1}")
        |> Enum.find(&(not taken?.(&1)))
    end
  end

  @doc "The builder's own new node for a copy: a new id and \"copy\" after its name."
  @spec fresh(map()) :: map()
  def fresh(node), do: node |> Map.delete("id") |> Map.put("label", copied(node["label"]))

  defp edge_ops(graph, edges, ids) do
    for edge <- edges,
        from = ids[edge["from"]],
        to = ids[edge["to"]] do
      item =
        Map.merge(edge, %{"id" => new_id(graph, edge["id"], "e"), "from" => from, "to" => to})

      %{kind: :add_edge, item: item}
    end
  end

  defp shift(containers, ids, opts) do
    tops = Enum.filter(containers, &is_nil(ids[&1["parent"]]))

    case opts[:at] do
      {x, y} ->
        {x - Enum.min(Enum.map(tops, &(&1["x"] || 8))),
         y - Enum.min(Enum.map(tops, &(&1["y"] || 8)))}

      nil ->
        by = Keyword.get(opts, :shift, 24)
        {by, by}
    end
  end

  defp moved(item, nil, dx, dy),
    do: Map.merge(item, %{"x" => (item["x"] || 8) + dx, "y" => (item["y"] || 8) + dy})

  defp moved(item, _parent, _dx, _dy), do: item

  defp new_id(graph, id, prefix) do
    case is_binary(id) and Graph.get(graph, id) == nil do
      true -> id
      false -> Op.new_id(prefix)
    end
  end

  defp named(graph, item) do
    case Graph.get(graph, item["id"]) do
      nil -> item["label"]
      _taken -> copied(item["label"])
    end
  end

  defp copied(label) when is_binary(label) and label != "",
    do: Localized.plain("default", gettext_noop("{$label} copy"), label: label)

  defp copied(_label), do: gettext("Copy")

  defp plain(clip) do
    clip = plain_map(clip)

    %{
      containers: Enum.map(List.wrap(clip["containers"]), &plain_map/1),
      nodes: Enum.map(List.wrap(clip["nodes"]), &plain_map/1),
      edges: Enum.map(List.wrap(clip["edges"]), &plain_map/1)
    }
  end

  defp plain_map(map) when is_map(map),
    do: Map.new(map, fn {key, value} -> {to_string(key), value} end)

  defp plain_map(_other), do: %{}
end
