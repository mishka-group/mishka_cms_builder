# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Graph.Layout.Order do
  @moduledoc """
  The ranks and order Tidy up lays the containers on the stage out by, for
  `MishkaCmsBuilder.Graph.Layout.tidy/2`.

  An edge between nodes counts as an edge between their containers, and a container inside
  another counts as the one on the stage it sits in. `links/1` are those edges, each pair once.

  `ranks/2` puts each container one rank after the furthest one that leads into it (the longest
  path). A depth-first walk in the graph's own order finds the links that close a loop, and those
  are left out of the ranking, so a loop back to an earlier container does not push it on.

  `columns/3` orders the containers of each rank so the links between ranks cross as little as
  they can: barycentre sweeps, each container placed at the mean place of its neighbours in the
  rank before (sweeping on) or after (sweeping back), the graph's own order breaking ties. The
  order with the fewest crossings seen is kept, the graph's own order among them, so Tidy never
  crosses more than the graph's order does.
  """

  @sweeps 4

  @doc """
  The links between the containers on the stage: `{from, to}` for every edge whose ends sit in
  two different ones, each pair once, in the graph's order.
  """
  @spec links(MishkaCmsBuilder.Graph.t()) :: [{String.t(), String.t()}]
  def links(graph) do
    parents = Map.new(graph.containers, &{&1.id, &1.parent})
    home = Map.new(graph.nodes, &{&1.id, &1.container})

    graph.edges
    |> Enum.map(fn edge ->
      {top(parents, Map.get(home, edge.from, edge.from)),
       top(parents, Map.get(home, edge.to, edge.to))}
    end)
    |> Enum.filter(fn {from, to} -> from != to and is_binary(from) and is_binary(to) end)
    |> Enum.uniq()
  end

  # The container on the stage `id` sits in, or `nil` when it is in none.
  defp top(parents, id), do: top(parents, id, 0)

  defp top(_parents, _id, depth) when depth > 64, do: nil

  defp top(parents, id, depth) do
    case parents do
      %{^id => nil} -> id
      %{^id => parent} -> top(parents, parent, depth + 1)
      _gone -> nil
    end
  end

  @doc "The rank of every id in `ids`: one after the furthest one that leads into it."
  @spec ranks([String.t()], [{String.t(), String.t()}]) :: %{String.t() => non_neg_integer()}
  def ranks(ids, links) do
    forward = forward(ids, links)

    Enum.reduce(topological(ids, forward), Map.new(ids, &{&1, 0}), fn id, ranks ->
      for {^id, to} <- forward, reduce: ranks do
        acc -> Map.update!(acc, to, &max(&1, Map.fetch!(acc, id) + 1))
      end
    end)
  end

  @doc "`links` without the ones that close a loop."
  @spec forward([String.t()], [{String.t(), String.t()}]) :: [{String.t(), String.t()}]
  def forward(ids, links), do: links -- back_links(ids, links)

  @doc """
  The ids of each rank in the order that crosses its links least, as a list of ranks. `ids` come
  in the graph's order.
  """
  @spec columns([String.t()], %{String.t() => non_neg_integer()}, [{String.t(), String.t()}]) ::
          [[String.t()]]
  def columns(ids, ranks, links) do
    count = if ranks == %{}, do: 0, else: ranks |> Map.values() |> Enum.max() |> Kernel.+(1)
    start = for rank <- 0..(count - 1)//1, do: Enum.filter(ids, &(ranks[&1] == rank))
    adjacent = Enum.filter(links, fn {from, to} -> abs(ranks[from] - ranks[to]) == 1 end)
    before = Enum.group_by(adjacent, &later(&1, ranks), &earlier(&1, ranks))
    after_ = Enum.group_by(adjacent, &earlier(&1, ranks), &later(&1, ranks))

    {_last, {_least, best}} =
      Enum.reduce(1..@sweeps, {start, {crossings(start, adjacent, ranks), start}}, fn sweep,
                                                                                      {current,
                                                                                       {least,
                                                                                        kept}} ->
        next = sweep(current, if(rem(sweep, 2) == 1, do: {:on, before}, else: {:back, after_}))
        crossed = crossings(next, adjacent, ranks)
        kept = if crossed < least, do: {crossed, next}, else: {least, kept}
        {next, kept}
      end)

    best
  end

  defp earlier({from, to}, ranks), do: if(ranks[from] < ranks[to], do: from, else: to)
  defp later({from, to}, ranks), do: if(ranks[from] < ranks[to], do: to, else: from)

  defp sweep(columns, {:on, neighbours}) do
    {swept, _prev} =
      Enum.map_reduce(columns, nil, fn column, prev ->
        column = if prev, do: by_mean(column, neighbours, places(prev)), else: column
        {column, column}
      end)

    swept
  end

  defp sweep(columns, {:back, neighbours}) do
    columns |> Enum.reverse() |> sweep({:on, neighbours}) |> Enum.reverse()
  end

  defp places(column), do: column |> Enum.with_index() |> Map.new()

  defp by_mean(column, neighbours, places) do
    column
    |> Enum.with_index()
    |> Enum.sort_by(fn {id, index} ->
      case neighbours |> Map.get(id, []) |> Enum.flat_map(&List.wrap(places[&1])) do
        [] -> {index, index}
        seen -> {Enum.sum(seen) / length(seen), index}
      end
    end)
    |> Enum.map(&elem(&1, 0))
  end

  @doc "How many pairs of links between neighbouring ranks cross, with the ranks in `columns`' order."
  @spec crossings([[String.t()]], [{String.t(), String.t()}], %{String.t() => non_neg_integer()}) ::
          non_neg_integer()
  def crossings(columns, links, ranks) do
    places = columns |> Enum.flat_map(&Enum.with_index/1) |> Map.new()

    spans =
      for {from, to} = link <- links, abs(ranks[from] - ranks[to]) == 1 do
        {min(ranks[from], ranks[to]), places[earlier(link, ranks)], places[later(link, ranks)]}
      end

    for {rank, a1, b1} <- spans, {^rank, a2, b2} <- spans, a1 < a2 and b1 > b2, reduce: 0 do
      acc -> acc + 1
    end
  end

  defp back_links(ids, links) do
    {back, _seen} =
      Enum.reduce(ids, {[], %{}}, fn id, {back, seen} -> visit(id, links, %{}, back, seen) end)

    back
  end

  defp visit(id, _links, _path, back, seen) when is_map_key(seen, id), do: {back, seen}

  defp visit(id, links, path, back, seen),
    do: follow(id, links, Map.put(path, id, true), back, Map.put(seen, id, true))

  defp follow(id, links, path, back, seen) do
    for {^id, to} <- links, reduce: {back, seen} do
      {back, seen} -> onward(id, to, links, path, back, seen)
    end
  end

  defp onward(id, to, _links, path, back, seen) when is_map_key(path, to),
    do: {[{id, to} | back], seen}

  defp onward(_id, to, links, path, back, seen), do: visit(to, links, path, back, seen)

  defp topological(ids, links) do
    indegree =
      Enum.reduce(links, Map.new(ids, &{&1, 0}), fn {_from, to}, acc ->
        Map.update!(acc, to, &(&1 + 1))
      end)

    sorted(Enum.filter(ids, &(indegree[&1] == 0)), links, indegree, [])
  end

  defp sorted([], _links, _indegree, done), do: Enum.reverse(done)

  defp sorted([id | rest], links, indegree, done) do
    {ready, indegree} =
      for {^id, to} <- links, reduce: {[], indegree} do
        {ready, acc} ->
          acc = Map.update!(acc, to, &(&1 - 1))
          {if(acc[to] == 0, do: ready ++ [to], else: ready), acc}
      end

    sorted(rest ++ ready, links, indegree, [id | done])
  end
end
