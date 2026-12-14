# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.AgentConnect do
  @moduledoc """
  What the editor's "Connect an agent" dialog (`MishkaCmsBuilderWeb.Live.AgentConnect`) asks of
  whatever package connects agents, such as an MCP hub: five transform events, each fired with the
  document and the person on the page, so the builder names no such package and works with none.

  Every payload carries `section` (the section's name, or the editor kind's key), `resource_id`,
  `site_id` and `actor`, the person at the editor. Each answer is checked here and one of another
  shape is dropped, as if nobody answered.

  | Event | Adds | Answer |
  |---|---|---|
  | `builder:agent:connect` | `guide: nil` beside its `entries` | `guide/1` |
  | `builder:agent:key` | `agent:`, `result: nil` | `key/2` |
  | `builder:agent:cards` | `message:`, `cards: []`, `reasons: []` | `cards/2` |
  | `builder:agent:answer` | `card_id:`, `answer:`, `reason_kind:`, `note:`, `result: nil` | `answer/2` |
  | `builder:agent:status` | `since:`, `key_id:`, `message:`, `status: nil` | `status/2` |

  ## The guide

  `builder:agent:connect`'s `guide` is what the dialog draws, nil when no package fills it (the
  dialog then says no MCP hub is installed):

      %{
        mcp: %{key: "content", label: "Content", address: "https://…/mcp/content", about: "…"},
        agents: [%{key: "claude_code", label: "Claude Code", browser: [block]}],
        key: :ok | {:refused, "sentence"},
        tips: [%{key: "asks_first", tone: :warn, text: "…"}],
        watch: %{connect: ["topic"], cards: ["topic"]}
      }

  A block is `%{text:}` with an optional `title`, `sub` and `note: true`, as on
  `"builder:agent:connect"`'s pickers. A tip's `tone` is `:info`, `:warn` or `:bad`. `watch` names
  the `Phoenix.PubSub` topics the editor follows: `cards` while agents are on, to read the
  document's cards again on `builder:agent:cards` with the broadcast's payload as `message`, and
  `connect` only while the dialog's test waits, to ask `builder:agent:status` the same way.

  ## The others

    * `builder:agent:key` makes a key for the person, set up for the agent `agent` (a key of the
      guide's `agents`): `result` is `{:ok, %{id, name, prefix, read_only, ends_at, token, blocks}}`
      or `{:error, sentence}`.
    * `builder:agent:cards` answers the document's waiting decision cards the person may answer,
      each `%{id, title, agent, tool, body, asked_at, ends_at}`, and the `reasons` a refusal gives,
      each `%{key, label}`; `cards: :unchanged` when `message` changes nothing. A card may also
      carry `said`, the plain sentence it opens with here ("Claude Code wants to read this
      page"), `who`, the line of who asks, `open`, `%{href, label}`, a page of its own that
      opens in a new tab (only an address on this site is kept), and `locked`, the sentence that
      says why this person may not answer it ("Only a master can answer this one."): the card
      still counts as waiting, but is drawn without Approve and Reject.
    * `builder:agent:answer` answers one, as the person (`answer` `:approve` or `:reject`, a refusal
      with its `reason_kind` and `note`): `result` is `{:ok, sentence}` or `{:error, sentence}`.
      The payload's `context` is the editor's, never an agent's, so the answering package can
      refuse any call that is not a person's.
    * `builder:agent:status` says whether `message` is this person's agent showing up since `since`
      (through the key `key_id`, nil for a browser sign-in): `status` is
      `%{state: :signed_in | :called, name, at}` or nil.
    * `builder:agent:about` says more of one agent here, for the details its activity row opens:
      the payload carries `agent`, `%{client_id, name, app, via}` from its presence entry, and
      `about: nil`, which the answer sets to `%{mcp: %{label, address}, hub: %{href, label},
      calls_today}`, each part optional (`hub.href` only an address on this site). With no
      plugin the details show what presence knows.
  """

  alias MishkaCmsCore.Builder.Events

  @tones [:info, :warn, :bad]

  @typedoc "The document and the person every event is fired with."
  @type base :: %{
          section: String.t(),
          resource_id: String.t(),
          site_id: String.t() | nil,
          actor: map() | nil
        }

  @doc "The guide in a `builder:agent:connect` answer, kept when it has the guide's shape."
  @spec guide(term()) :: map() | nil
  def guide(
        %{mcp: %{key: key, label: label, address: address} = mcp, agents: agents, key: may} =
          guide
      )
      when is_binary(key) and is_binary(label) and is_binary(address) and is_list(agents) do
    case {Enum.flat_map(agents, &agent/1), may(may)} do
      {[_agent | _rest] = kept, may} ->
        %{
          mcp: %{key: key, label: label, address: address, about: text(mcp[:about])},
          agents: kept,
          key: may,
          tips: guide |> Map.get(:tips, []) |> List.wrap() |> Enum.flat_map(&tip/1),
          watch: watch(Map.get(guide, :watch))
        }

      {[], _may} ->
        nil
    end
  end

  def guide(_other), do: nil

  @doc "Asks for a key for `base`'s person, set up for `agent`: nil when nobody answers."
  @spec key(base(), String.t()) :: {:ok, map()} | {:error, String.t()} | nil
  def key(base, agent) when is_binary(agent) do
    base
    |> Map.merge(%{agent: agent, result: nil})
    |> fire("builder:agent:key")
    |> Map.get(:result)
    |> made()
  end

  @doc """
  The document's cards and the reasons a refusal gives, `{cards, reasons}`, or `:unchanged` when
  `message` changes nothing; `{[], []}` when nobody answers.
  """
  @spec cards(base(), term()) :: {[map()], [map()]} | :unchanged
  def cards(base, message \\ nil) do
    answer =
      base
      |> Map.merge(%{message: message, cards: [], reasons: []})
      |> fire("builder:agent:cards")

    case answer do
      %{cards: :unchanged} ->
        :unchanged

      %{cards: cards, reasons: reasons} when is_list(cards) and is_list(reasons) ->
        {Enum.flat_map(cards, &card/1), Enum.flat_map(reasons, &reason/1)}

      _other ->
        {[], []}
    end
  end

  @doc """
  Answers the card `card_id` as `base`'s person: `answer` `:approve` or `:reject`, `extra` a
  refusal's `reason_kind` and `note`. Nil when nobody answers.
  """
  @spec answer(base(), map()) :: {:ok, String.t()} | {:error, String.t()} | nil
  def answer(base, %{card_id: card_id, answer: answer} = extra)
      when is_binary(card_id) and answer in [:approve, :reject] do
    base
    |> Map.merge(%{
      card_id: card_id,
      answer: answer,
      reason_kind: extra[:reason_kind],
      note: extra[:note],
      context: %{},
      result: nil
    })
    |> fire("builder:agent:answer")
    |> Map.get(:result)
    |> said()
  end

  @doc """
  Whether `message` is `base`'s person's agent showing up since `since`, through `key_id` (nil
  for a browser sign-in): a status, or nil.
  """
  @spec status(base(), map()) :: map() | nil
  def status(base, %{since: %DateTime{} = since, key_id: key_id, message: message}) do
    base
    |> Map.merge(%{since: since, key_id: key_id, message: message, status: nil})
    |> fire("builder:agent:status")
    |> Map.get(:status)
    |> case do
      %{state: state} = status when state in [:signed_in, :called] ->
        %{state: state, name: text(status[:name]), at: status[:at]}

      _nothing ->
        nil
    end
  end

  @doc """
  What the package that connects agents says of `agent` (`%{client_id, name, app, via}`) on
  `base`'s document: `%{mcp, hub, calls_today}`, each nil when it says nothing.
  """
  @spec about(base(), map()) :: %{
          mcp: map() | nil,
          hub: map() | nil,
          calls_today: integer() | nil
        }
  def about(base, agent) when is_map(agent) do
    about =
      base
      |> Map.merge(%{agent: agent, about: nil})
      |> fire("builder:agent:about")
      |> Map.get(:about)

    about = if is_map(about), do: about, else: %{}

    %{
      mcp: mcp(about[:mcp]),
      hub: open(about[:hub]),
      calls_today: if(is_integer(about[:calls_today]), do: about[:calls_today])
    }
  end

  defp mcp(%{label: label} = mcp) when is_binary(label),
    do: %{label: label, address: text(mcp[:address])}

  defp mcp(_none), do: nil

  defp fire(payload, event), do: Events.transform(event, payload)

  defp agent(%{key: key, label: label, browser: blocks})
       when is_binary(key) and is_binary(label) do
    case key =~ ~r/\A[a-z0-9_]+\z/ do
      true -> [%{key: key, label: label, browser: blocks(blocks)}]
      false -> []
    end
  end

  defp agent(_other), do: []

  defp blocks(blocks) when is_list(blocks),
    do: Enum.filter(blocks, &match?(%{text: text} when is_binary(text), &1))

  defp blocks(_none), do: []

  defp may(:ok), do: :ok
  defp may({:refused, sentence}) when is_binary(sentence), do: {:refused, sentence}
  defp may(_other), do: {:refused, nil}

  defp tip(%{key: key, tone: tone, text: text})
       when is_binary(key) and tone in @tones and is_binary(text),
       do: [%{key: key, tone: tone, text: text}]

  defp tip(_other), do: []

  defp watch(%{} = watch), do: %{connect: topics(watch[:connect]), cards: topics(watch[:cards])}
  defp watch(_none), do: %{connect: [], cards: []}

  defp topics(topics) when is_list(topics), do: Enum.filter(topics, &is_binary/1)
  defp topics(_none), do: []

  defp made({:ok, %{id: id, name: name, token: token} = key})
       when is_binary(id) and is_binary(name) and is_binary(token),
       do:
         {:ok,
          %{
            id: id,
            name: name,
            token: token,
            prefix: text(key[:prefix]),
            read_only: key[:read_only] == true,
            ends_at: key[:ends_at],
            blocks: blocks(key[:blocks])
          }}

  defp made({:error, sentence}) when is_binary(sentence), do: {:error, sentence}
  defp made(_nobody), do: nil

  defp card(%{id: id, title: title} = card) when is_binary(id) and is_binary(title) do
    [
      %{
        id: id,
        title: title,
        said: text(card[:said]),
        who: text(card[:who]),
        agent: text(card[:agent]),
        tool: text(card[:tool]),
        body: text(card[:body]),
        asked_at: card[:asked_at],
        ends_at: card[:ends_at],
        open: open(card[:open]),
        locked: locked(card[:locked])
      }
    ]
  end

  defp card(_other), do: []

  defp reason(%{key: key, label: label}) when is_binary(key) and is_binary(label),
    do: [%{key: key, label: label}]

  defp reason(_other), do: []

  defp said({:ok, sentence}) when is_binary(sentence), do: {:ok, sentence}
  defp said({:error, sentence}) when is_binary(sentence), do: {:error, sentence}
  defp said(_nobody), do: nil

  # A local address only: one starting `//` or `/\\` would leave the site.
  defp open(%{href: "/" <> rest = href, label: label})
       when is_binary(label) and rest != "" do
    case String.starts_with?(rest, ["/", "\\"]) do
      true -> nil
      false -> %{href: href, label: label}
    end
  end

  defp open(_none), do: nil

  defp locked(sentence) when is_binary(sentence) and sentence != "", do: sentence
  defp locked(_none), do: nil

  defp text(text) when is_binary(text), do: text
  defp text(_none), do: nil
end
