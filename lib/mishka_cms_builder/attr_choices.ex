# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.AttrChoices do
  @moduledoc """
  The choices of an attribute whose kit names a source for them (`opts.choices`), read for the
  Inspector: the products of the site a block shows, the categories of a blog.

  The choices come from `MishkaCmsCore.Builder.Events.attr_choices/1`, the `builder:attr:choices`
  event, asked with the source, the component, the attribute and the site. Only the editor asks, so
  a published page never pays for it.

  ## Read only what is shown

  A source can hold thousands of choices, so the Inspector draws a searchable picker and never the
  whole list. Each ask carries three more keys a plugin uses to read only what is drawn:

  | Key | Meaning |
  |---|---|
  | `:query` | the words the author typed, `""` for none; a choice matches when its label or value holds them, case ignored |
  | `:limit` | answer at most this many choices, newest first; the editor asks one more than it draws to know whether there are more |
  | `:values` | answer only the choices of these values (the value a block already holds, for its label), or `nil` for any |

  Load more asks again with a bigger `:limit`, so a plugin never keeps a cursor. A plugin that
  ignores the three keys still works: the editor matches the query, keeps the asked values and cuts
  the list itself, so it only reads more than it draws.

  ## One ask for the same question

  The Inspector draws again on every keystroke, and a plugin reads something to answer. So an answer
  is kept in the asking process for a few seconds under what was asked (the source, the component,
  the attribute, the site, the query, the limit and the values), as
  `MishkaCmsBuilder.ComponentNotes` keeps its notes: the renders of a burst of typing share one ask,
  and a product published a moment ago is offered a few seconds later.
  """

  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Runtime.Authoring.Inspector

  @memo {__MODULE__, :asked}
  @fresh_ms 5_000
  @page 15

  @doc "How many choices the picker draws at first, and how many more each Load more adds."
  @spec page() :: pos_integer()
  def page, do: @page

  @doc """
  `attr` ready for its control. When its kit names a source, the attribute is marked as a picker
  (`picker?/1`) carrying the label of `value`, the value the block holds (`picked_label/1`, `nil`
  when the source no longer offers it); when the source offers nothing at all it is a text box. An
  attribute whose kit names no source is returned as it is. `component` is the component's name and
  `scope` the site (`:site_id` and `:site_name`).

  One ask of at most one choice: the held value's own, or the first one to learn the source answers.
  """
  @spec resolved(map(), String.t() | nil, map(), String.t() | nil) :: map()
  def resolved(attr, component, scope, value \\ nil) do
    case Inspector.choices_source(attr) do
      nil -> attr
      source -> source |> question(attr, component, scope) |> held(value) |> marked(attr)
    end
  end

  @doc "Whether `attr` was marked by `resolved/4` to be drawn as a searchable picker."
  @spec picker?(map()) :: boolean()
  def picker?(attr), do: Inspector.opts(attr)["choices_picker"] == true

  @doc "The label of the value the block holds, read by `resolved/4`; `nil` for none."
  @spec picked_label(map()) :: String.t() | nil
  def picked_label(attr), do: Inspector.opts(attr)["choices_label"]

  @doc """
  The choices `attr` offers on the site of `scope` that match `query`, at most `limit`, and whether
  there are more: `{choices, more?}`. One ask of `limit + 1` choices.
  """
  @spec page(map(), String.t() | nil, map(), String.t(), pos_integer()) ::
          {[%{value: String.t(), label: String.t()}], boolean()}
  def page(attr, component, scope, query, limit) do
    case Inspector.choices_source(attr) do
      nil ->
        {[], false}

      source ->
        asked_for = %{query: String.trim(query), limit: limit + 1, values: nil}
        choices = source |> question(attr, component, scope) |> Map.merge(asked_for) |> asked()
        {Enum.take(choices, limit), length(choices) > limit}
    end
  end

  @doc "Drops the answers this process kept, so the next ask goes to the extensions again."
  @spec forget() :: :ok
  def forget do
    Process.delete(@memo)
    :ok
  end

  defp question(source, attr, component, scope) do
    %{
      source: source,
      component: component,
      attr: Inspector.name(attr),
      site_id: scope[:site_id],
      site_name: scope[:site_name]
    }
  end

  # The held value's label when it is offered; else whether the source answers anything at all.
  defp held(question, value) when is_binary(value) and value != "" do
    case asked(Map.merge(question, %{query: "", limit: 1, values: [value]})) do
      [%{label: label}] -> {:offered, label}
      [] -> held(question, nil)
    end
  end

  defp held(question, _value) do
    case asked(Map.merge(question, %{query: "", limit: 1, values: nil})) do
      [] -> :nothing
      [_choice] -> {:offered, nil}
    end
  end

  defp marked(:nothing, attr) do
    opts = attr |> Inspector.opts() |> Map.put("editor", "text") |> Map.delete("values")
    attr |> stringified() |> Map.put("opts", opts)
  end

  defp marked({:offered, label}, attr) do
    opts =
      attr
      |> Inspector.opts()
      |> Map.merge(%{"choices_picker" => true, "choices_label" => label})
      |> Map.delete("values")

    attr |> stringified() |> Map.put("opts", opts)
  end

  defp stringified(attr), do: Map.new(attr, fn {key, value} -> {to_string(key), value} end)

  defp asked(question) do
    now = System.monotonic_time(:millisecond)
    kept = Process.get(@memo, %{})

    case kept do
      %{^question => {choices, at}} when now - at < @fresh_ms ->
        choices

      _stale_or_new ->
        choices = question |> Events.attr_choices() |> narrowed(question)

        fresh =
          for {key, {_choices, at} = answer} <- kept,
              now - at < @fresh_ms,
              into: %{},
              do: {key, answer}

        Process.put(@memo, Map.put(fresh, question, {choices, now}))
        choices
    end
  end

  # What a plugin that reads only what is asked answers already; one that answers its whole list
  # is cut here to the same.
  defp narrowed(choices, %{query: query, limit: limit, values: values}) do
    choices
    |> Enum.filter(&(of_values?(&1, values) and matches?(&1, query)))
    |> Enum.take(limit)
  end

  defp of_values?(_choice, nil), do: true
  defp of_values?(%{value: value}, values), do: value in values

  defp matches?(_choice, ""), do: true

  defp matches?(%{value: value, label: label}, query) do
    words = String.downcase(query)

    String.contains?(String.downcase(label), words) or
      String.contains?(String.downcase(value), words)
  end
end
