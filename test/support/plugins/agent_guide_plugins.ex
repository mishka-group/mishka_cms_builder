# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.Plugins.AgentGuide do
  @moduledoc """
  A package that connects agents, as `MishkaCmsBuilder.AgentConnect`'s five events allow: one
  plugin per event (`plugins/0`), each led by what the test put with `put/1` (the test's pid, the
  cards waiting, whether a key may be made), and each telling the test what it was asked.

    * `Guide` fills `builder:agent:connect`'s guide: the content MCP, two agents, the tips, and the
      topics `topic(:cards, site_id)` and `topic(:connect, site_id)`;
    * `Guide` says keys may not be made with `key: :refused`; `Key` makes a key,
      `{:agent_key, actor_id, agent}`, or refuses one with `make: :refused`;
    * `Cards` answers the cards put with `cards: [...]`, `:unchanged` for a message of `:skip`;
    * `Answer` answers a card, `{:agent_answer, payload}`, taking it out of the cards, or refuses
      it with `answer: {:error, sentence}`, and refuses a card that carries `locked` with that
      sentence, as the package does when the person may not answer it;
    * `Status` says `:called` for a message whose `data` names the person;
    * `About` tells `{:agent_about, agent}` and answers the MCP, the hub page and the calls of
      today.
  """

  @doc "The plugins and their events, for `register_plugin/2`."
  @spec plugins() :: [{module(), String.t()}]
  def plugins,
    do: [
      {__MODULE__.Guide, "builder:agent:connect"},
      {__MODULE__.Key, "builder:agent:key"},
      {__MODULE__.Cards, "builder:agent:cards"},
      {__MODULE__.Answer, "builder:agent:answer"},
      {__MODULE__.Status, "builder:agent:status"},
      {__MODULE__.About, "builder:agent:about"}
    ]

  @doc "Puts what the plugins answer with, over what was put before."
  @spec put(keyword()) :: :ok
  def put(opts),
    do: Application.put_env(:mishka_cms_builder, __MODULE__, Keyword.merge(get(), opts))

  @doc "Forgets what was put."
  @spec forget() :: :ok
  def forget, do: Application.delete_env(:mishka_cms_builder, __MODULE__)

  @doc false
  def get, do: Application.get_env(:mishka_cms_builder, __MODULE__, [])

  @doc "The topic the guide names for `kind` (`:cards` or `:connect`) on `site_id`."
  @spec topic(:cards | :connect, String.t()) :: String.t()
  def topic(kind, site_id), do: "test_agent_#{kind}:#{site_id}"

  @doc false
  def tell(message) do
    case get()[:test] do
      pid when is_pid(pid) -> send(pid, message)
      nil -> :ok
    end
  end

  defmodule Guide do
    @moduledoc false
    use MishkaInstaller.Event.Hook, event: "builder:agent:connect"

    alias MishkaCmsBuilder.Test.Plugins.AgentGuide

    @impl true
    def call(%{site_id: site_id} = payload) do
      guide = %{
        mcp: %{
          key: "content",
          label: "Content",
          address: "https://hub.example/mcp/content",
          about: "Pages, as you."
        },
        agents: [
          %{
            key: "claude_code",
            label: "Claude Code",
            browser: [
              %{
                title: "Add it",
                text: "claude mcp add mishka-content https://hub.example/mcp/content"
              }
            ]
          },
          %{key: "codex", label: "Codex", browser: [%{text: "codex mcp login mishka-content"}]},
          %{key: "Bad Key", label: "Dropped", browser: []}
        ],
        key: (AgentGuide.get()[:key] == :refused && {:refused, "You may not make keys."}) || :ok,
        tips: [
          %{key: "asks_first", tone: :warn, text: "This site asks first for every tool."},
          %{key: "acts_as_you", tone: :info, text: "Your agent acts as you."},
          %{key: "broken", tone: :loud, text: "never drawn"}
        ],
        watch: %{
          cards: [AgentGuide.topic(:cards, site_id)],
          connect: [AgentGuide.topic(:connect, site_id)]
        }
      }

      {:reply, %{payload | guide: guide}}
    end
  end

  defmodule Key do
    @moduledoc false
    use MishkaInstaller.Event.Hook, event: "builder:agent:key"

    alias MishkaCmsBuilder.Test.Plugins.AgentGuide

    @impl true
    def call(%{actor: actor, agent: agent} = payload) do
      AgentGuide.tell({:agent_key, actor.id, agent})

      result =
        case AgentGuide.get()[:make] do
          :refused ->
            {:error, "Keys are not made here."}

          _made ->
            token = "mhub_test_" <> agent

            {:ok,
             %{
               id: "key-1",
               name: "Claude Code, from the builder",
               prefix: "mhub_test",
               token: token,
               read_only: false,
               ends_at: ~U[2027-03-14 00:00:00Z],
               blocks: [%{title: "Add it", text: "claude mcp add --header \"Bearer #{token}\""}]
             }}
        end

      {:reply, %{payload | result: result}}
    end
  end

  defmodule Cards do
    @moduledoc false
    use MishkaInstaller.Event.Hook, event: "builder:agent:cards"

    alias MishkaCmsBuilder.Test.Plugins.AgentGuide

    @impl true
    def call(%{message: %{data: :skip}} = payload), do: {:reply, %{payload | cards: :unchanged}}

    def call(payload) do
      AgentGuide.tell({:agent_cards, payload.resource_id})

      reasons = [%{key: "wrong", label: "It is wrong"}, %{key: "not_now", label: "Not now"}]
      {:reply, %{payload | cards: AgentGuide.get()[:cards] || [], reasons: reasons}}
    end
  end

  defmodule Answer do
    @moduledoc false
    use MishkaInstaller.Event.Hook, event: "builder:agent:answer"

    alias MishkaCmsBuilder.Test.Plugins.AgentGuide

    @impl true
    def call(%{card_id: id} = payload) do
      AgentGuide.tell({:agent_answer, payload})

      cards = AgentGuide.get()[:cards] || []
      locked = Enum.find_value(cards, &(&1.id == id && Map.get(&1, :locked)))

      result =
        case {AgentGuide.get()[:answer], locked} do
          {{:error, sentence}, _locked} ->
            {:error, sentence}

          {_answer, sentence} when is_binary(sentence) ->
            {:error, sentence}

          _yes ->
            AgentGuide.put(cards: Enum.reject(AgentGuide.get()[:cards] || [], &(&1.id == id)))
            {:ok, "Answered."}
        end

      {:reply, %{payload | result: result}}
    end
  end

  defmodule Status do
    @moduledoc false
    use MishkaInstaller.Event.Hook, event: "builder:agent:status"

    @impl true
    def call(%{actor: %{id: id}, message: %{data: %{user_id: id}}} = payload),
      do: {:reply, %{payload | status: %{state: :called, name: nil, at: DateTime.utc_now()}}}

    def call(payload), do: {:reply, payload}
  end

  defmodule About do
    @moduledoc false
    use MishkaInstaller.Event.Hook, event: "builder:agent:about"

    alias MishkaCmsBuilder.Test.Plugins.AgentGuide

    @impl true
    def call(%{agent: agent} = payload) do
      AgentGuide.tell({:agent_about, agent})

      about = %{
        mcp: %{label: "Content", address: "https://site.test/mcp/content"},
        hub: %{href: "/admin/hub/clients/#{agent.client_id}", label: "Open on the hub"},
        calls_today: 7
      }

      {:reply, %{payload | about: about}}
    end
  end
end
