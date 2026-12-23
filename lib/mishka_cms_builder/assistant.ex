# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Assistant do
  @moduledoc """
  The assistant of an editor: which extensions bring one, which one a site uses, and the one way it
  may change the document a person has open.

  ## An assistant is a plugin

  An extension names its assistant on `builder:rails` with a `MishkaCmsCore.Builder.Descriptor` of
  the kind `:ai_backend`. It draws the Assistant tab of the editors it names, under the agents
  banner (`MishkaCmsBuilderWeb.Live.KindAssistant`):

      defmodule MyExtension.Plugins.Assistant do
        use MishkaInstaller.Event.Hook, event: "builder:rails"

        alias MishkaCmsCore.Builder.Descriptor

        def call(%{tabs: tabs} = payload) do
          {:ok, assistant} =
            Descriptor.builder(%{
              key: "my_extension",
              kind: :ai_backend,
              label: "My assistant",
              editors: ["my_extension.flow", "page"],
              render: MyExtension.AssistantTab,
              config: %{available?: {MyExtension.Assistant, :available?}}
            })

          {:reply, %{payload | tabs: tabs ++ [assistant]}}
        end

        def call(payload), do: {:reply, payload}
      end

    * `key` — its own, which the site's setting names. Of two with one key the first counts.
    * `editors` — the editors it serves: an editor kind's key, or a section of the page editor.
    * `render` — the tab's body: a LiveComponent, or a `{module, function}` component. An editor
      kind needs one. It is handed what a rail tab is (`session`, `kind`, `current_user`,
      `editable?`), and in the page editor `session` and `current_user`.
    * `run` — `{module, function}`, for the page editor alone: the editor draws its own chat and
      calls `function(prompt, scope, opts)` for each message, which answers `{:ok, message}`
      (`t:message/0`) or `{:error, sentence}`. The message's `ops` are applied as one undo step.
      `opts` names the document: `:token`, `:section`, `:resource_id`, `:site_id`. Without a
      `render`, this is what the page editor's tab shows.
    * `config.available?` — `{module, function}`, called with the site's id (`nil` for a record of
      no site) and the editor. An assistant that answers anything but `true`, such as one whose
      site has no key yet, is not there for that site. Left out, it always is. It is asked each
      time a tab is drawn and on every change, so it reads memory, never the database.
    * `permissions` — as on every descriptor: who may see it.

  ## A site has one

  The only assistant that serves an editor is that editor's, with nothing to pick. When several
  do, the site picks one in Settings, on the Assistant tab (`setting/0`, for whoever may change the
  site's settings; a master picks for each site, or for all of them). A site may also pick none.
  `pick/3` answers which one it is.

  ## A change the person asked for

  An outside agent changes a document only while a person has turned agents on for it
  (`MishkaCmsBuilder.AgentAccess`). The site's assistant needs no switch, because the person is on
  the page and asked; so it may do less. When the person sends their message, the tab opens an ask:

      {:ok, ask} = Assistant.ask(session.token, "my_extension", person)

  and every change names it, from the tab or from a job the message started:

      DocumentSession.apply_ops(session.token, ops, "Added a step", asked: ask, actor: person)

  A job that uses `MishkaCmsBuilder.AgentKindDocument`'s actions runs them with `run/4`, which puts
  the ask in the call's context (`context/1`), where no agent with a key can set it.

  An ask is one page's and one person's. It ends with `done/1`, when the same page asks again, and
  when the page closes. Until then `standing/3` checks each change anew, with no query for an actor
  whose permissions are loaded:

    * the ask is for this document, in the session the page has open;
    * the actor is the person who asked, may open this editor
      (`MishkaCmsCore.Builder.Kind.allowed?/2`), and the record is on their site (a master reaches
      every site's);
    * the assistant is the one the site uses now, so one turned off or replaced in between is
      refused.

  Whether the page may change the document at all, or only watches it, is the page's own lock
  (`MishkaCmsBuilder.DocumentSession.lock/2`), which holds for its assistant too. The change is an
  agent's to the kind: `check/3` finds the assistant's name as `ctx.agent`, and what the kind keeps
  from an agent it keeps from the assistant.

  Changes of one ask with nothing made in between are one undo step, so one undo takes back what
  one message made.

  ## On several nodes

  An ask is kept on the node of its page, as the session is, and its name says which node that is.
  A job may run on any node, so it changes the document with `run/4`, which runs the action where
  the page is: here with no hop, elsewhere as one call of that node. Every check above is made
  there, beside the page and the session. A node that is gone took the page with it, so the ask is
  over.

  ## Telemetry

  `[:mishka_cms, :builder, :assistant, :ask]`, once per `ask/3`: measurement `%{count: 1}`, metadata
  `%{assistant, section, outcome}` with `outcome` `:open` or `:refused`.
  """
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsCore.Accounts.AdminSite
  alias MishkaCmsCore.Builder.{Descriptor, Events, Kind}
  alias MishkaCmsCore.Runtime.Authoring.Section
  alias MishkaCmsCore.Settings

  @asks MishkaCmsBuilder.Assistant.Asks
  @setting "editor.assistant"
  @nobody "none"
  @page_editors Section.names()

  @typedoc """
  Which assistant an editor has for a person: `{:ok, descriptor}`, `:unpicked` when some are there
  and the site uses none of them, or `:none` when there is none.
  """
  @type pick :: {:ok, Descriptor.t()} | :unpicked | :none

  @typedoc "What a person asked for: opaque, handed on to each change."
  @type ask :: String.t()

  @typedoc "An ask that stands: the assistant's key and name, the page, and the person who asked."
  @type asked :: %{
          assistant: String.t(),
          name: String.t(),
          page: pid(),
          token: String.t(),
          person_id: String.t(),
          person: %{id: String.t(), email: term(), site_id: String.t() | nil}
        }

  @typedoc "What the page editor's chat is about: the element chosen, if any."
  @type scope :: %{node_id: String.t() | nil, label: String.t() | nil}

  @typedoc "One line of the page editor's chat. An answer's `ops` are applied as one undo step."
  @type message :: %{
          required(:role) => :ai | :user,
          required(:text) => String.t(),
          required(:plain) => String.t() | nil,
          required(:scope) => String.t() | nil,
          required(:ops) => [map()],
          optional(:attachment) => term(),
          optional(:revision) => term(),
          optional(:revision_note) => term()
        }

  @doc "The child spec of the registry the open asks live in, for the builder's application."
  @spec child_spec(term()) :: Supervisor.child_spec()
  def child_spec(_arg), do: Registry.child_spec(keys: :unique, name: @asks)

  @doc "The key of the setting that holds the assistant a site picked."
  @spec setting() :: String.t()
  def setting, do: @setting

  @doc "The address of the form that picks one: the Assistant tab of Settings."
  @spec settings_path() :: String.t()
  def settings_path, do: "/admin/dashboard/settings?tab=assistant"

  @doc "Whether `person` may pick the site's assistant."
  @spec picks?(map() | nil) :: boolean()
  def picks?(person), do: [] |> definition() |> Settings.writable?(person)

  @doc """
  The setting's definitions for `settings:register`: one select over the installed assistants, and
  none while no assistant is installed. A key without a definition takes the settings permission to
  write.
  """
  @spec definitions() :: [Settings.definition()]
  def definitions do
    case installed() do
      [] -> []
      installed -> [definition(installed)]
    end
  end

  defp definition(installed) do
    Settings.define(@setting, :select,
      default: "",
      category: "assistant",
      scope: :both,
      source: :plugin,
      label: gettext_noop("The editor's assistant"),
      description:
        gettext_noop(
          "Who answers in the Assistant tab of the editors. It changes a draft only when the person on the page asks, and only what that person may change."
        ),
      options:
        [
          {gettext_noop("Not picked: the only one installed is used"), ""},
          {gettext_noop("None"), @nobody}
        ] ++ Enum.map(installed, &{Descriptor.label(&1), Descriptor.key(&1)})
    )
  end

  @doc "Every installed assistant, whatever editor it serves."
  @spec installed() :: [Descriptor.t()]
  def installed do
    :rails
    |> Events.collect(Panels.core_rails())
    |> Enum.filter(&assistant?/1)
  end

  @doc "Whether an entry of `builder:rails` is an assistant rather than a tab of its own."
  @spec assistant?(map()) :: boolean()
  def assistant?(%{kind: :ai_backend}), do: true
  def assistant?(_tab), do: false

  @doc """
  The assistant of `editor` (an editor kind's key or a page section) on the site `site_id`, for
  `person`. No query: the registry, the setting and `available?` are read from memory. `pick/4`
  takes the entries of `builder:rails` a caller already collected.
  """
  @spec pick(String.t(), String.t() | nil, map() | nil) :: pick()
  def pick(editor, site_id, person), do: pick(installed(), editor, site_id, person)

  @doc false
  @spec pick([map()], String.t(), String.t() | nil, map() | nil) :: pick()
  def pick(entries, editor, site_id, person) do
    entries
    |> Enum.filter(&assistant?/1)
    |> Descriptor.for_editor(editor)
    |> Enum.filter(&(draws?(&1, editor) and available?(&1, site_id, editor)))
    |> picked(Settings.get(@setting, "", site_id))
    |> shown_to(person)
  end

  defp picked([], _key), do: :none
  defp picked([only], ""), do: {:ok, only}
  defp picked(_several, ""), do: :unpicked

  defp picked(serving, key) do
    case Enum.find(serving, &(Descriptor.key(&1) == key)) do
      nil -> :unpicked
      assistant -> {:ok, assistant}
    end
  end

  defp shown_to({:ok, assistant}, person) do
    case Descriptor.permitted?(assistant, person) do
      true -> {:ok, assistant}
      false -> :none
    end
  end

  defp shown_to(unpicked, _person), do: unpicked

  defp draws?(%{render: render}, _editor) when not is_nil(render), do: true
  defp draws?(%{run: {_module, _function}}, editor), do: editor in @page_editors
  defp draws?(_assistant, _editor), do: false

  defp available?(%{config: %{available?: {module, function}}}, site_id, editor),
    do: apply(module, function, [site_id, editor]) == true

  defp available?(_assistant, _site_id, _editor), do: true

  @doc "An assistant's name, translated."
  @spec name(Descriptor.t()) :: String.t()
  def name(assistant), do: Gettext.gettext(MishkaCmsCore.Gettext, Descriptor.label(assistant))

  @doc "Asks a page editor's assistant (its `run`) for an answer to `prompt`."
  @spec answer(Descriptor.t(), String.t(), scope(), keyword()) ::
          {:ok, message()} | {:error, term()}
  def answer(%{run: {module, function}}, prompt, scope, opts),
    do: apply(module, function, [prompt, scope, opts])

  @doc "A person's own message, for the page editor's chat."
  @spec user_message(String.t(), scope()) :: message()
  def user_message(text, scope),
    do: %{role: :user, text: text, plain: nil, scope: scope[:label], ops: [], attachment: nil}

  @doc """
  Says that the calling process is the editor page of `person` on the session `token`: only such a
  page may ask. An editor kind's page says it after each render
  (`MishkaCmsBuilderWeb.Live.KindHost`), so a page that moved to another session is that session's,
  and what was asked in the one before is over.
  """
  @spec seat(String.t(), map() | nil) :: :ok
  def seat(token, %{id: person_id} = person) when is_binary(token) do
    key = {:page, self()}

    case Registry.lookup(@asks, key) do
      [{_page, %{token: ^token, person_id: ^person_id}}] ->
        :ok

      _elsewhere ->
        Enum.each(Registry.keys(@asks, self()), &Registry.unregister(@asks, &1))

        put(key, %{
          token: token,
          person_id: person_id,
          person: Map.take(person, [:id, :email, :site_id])
        })
    end
  end

  def seat(_token, _nobody), do: :ok

  @doc """
  Opens an ask of the assistant `key` for `person`, whose page is the calling process, on the
  document it has open. The page's ask before it is over. `{:error, sentence}` when the calling
  process is not that person's editor page on that session, the person may not change the document,
  or the site does not use that assistant.
  """
  @spec ask(String.t(), String.t(), map() | nil) :: {:ok, ask()} | {:error, String.t()}
  def ask(token, key, person) when is_binary(token) and is_binary(key) do
    opened =
      with {:ok, session} <- session(token),
           {:ok, seat} <- seated(token, person),
           {:ok, _assistant} <- allowed(session, key, person) do
        ended()
        ask = named(:crypto.strong_rand_bytes(24)) <> "." <> named(Atom.to_string(node()))
        put({:ask, ask}, Map.put(seat, :assistant, key))
        {:ok, ask}
      end

    told(opened, token, key)
  end

  defp named(bytes), do: Base.url_encode64(bytes, padding: false)

  defp session(token) do
    case DocumentSession.fetch(token) do
      {:ok, session} -> {:ok, session}
      :error -> {:error, over()}
    end
  end

  defp seated(token, %{id: person_id}) do
    case Registry.lookup(@asks, {:page, self()}) do
      [{_page, %{token: ^token, person_id: ^person_id} = seat}] -> {:ok, seat}
      _another -> {:error, over()}
    end
  end

  defp seated(_token, _nobody), do: {:error, over()}

  defp put(key, value) do
    {:ok, _owner} = Registry.register(@asks, key, value)
    :ok
  end

  defp told(opened, token, key) do
    section =
      case DocumentSession.fetch(token) do
        {:ok, session} -> session.section
        :error -> nil
      end

    outcome = if match?({:ok, _ask}, opened), do: :open, else: :refused

    :telemetry.execute([:mishka_cms, :builder, :assistant, :ask], %{count: 1}, %{
      assistant: key,
      section: section,
      outcome: outcome
    })

    opened
  end

  @doc "Ends the ask, called by the page that opened it once the answer is whole."
  @spec done(ask()) :: :ok
  def done(ask) when is_binary(ask), do: Registry.unregister(@asks, {:ask, ask})

  defp ended do
    for {:ask, _ask} = key <- Registry.keys(@asks, self()), do: Registry.unregister(@asks, key)
  end

  @doc """
  Whether `ask` lets `actor` change `session`'s document now, by the rules of "A change the person
  asked for" above: `{:ok, asked}`, or `{:error, sentence}` that says why not.
  """
  @spec standing(ask(), DocumentSession.t(), map() | nil) :: {:ok, asked()} | {:error, String.t()}
  # The registry drops a closed page's ask a moment after the page ends, so this asks the page
  # itself.
  def standing(ask, %DocumentSession{token: token} = session, %{id: actor_id} = actor)
      when is_binary(ask) do
    with [{page, %{token: ^token, person_id: ^actor_id} = asked}] <-
           Registry.lookup(@asks, {:ask, ask}),
         true <- Process.alive?(page),
         {:ok, assistant} <- allowed(session, asked.assistant, actor) do
      {:ok, Map.merge(asked, %{page: page, name: name(assistant)})}
    else
      {:error, sentence} -> {:error, sentence}
      _over -> {:error, over()}
    end
  end

  def standing(_ask, _session, _actor), do: {:error, over()}

  defp allowed(session, key, actor) do
    with :ok <- may_edit(session, actor), do: used(session, key, actor)
  end

  defp may_edit(session, actor) do
    case Kind.allowed?(session.kind, actor) and reaches?(actor, session) do
      true -> :ok
      false -> {:error, gettext("You may not change this document, so its assistant may not.")}
    end
  end

  defp reaches?(actor, session),
    do: AdminSite.master?(actor) or actor.site_id == DocumentSession.record_site(session)

  defp used(session, key, actor) do
    with {:ok, assistant} <-
           pick(session.section, DocumentSession.record_site(session), actor),
         ^key <- Descriptor.key(assistant) do
      {:ok, assistant}
    else
      _another ->
        {:error, gettext("This site does not use that assistant now, so nothing was changed.")}
    end
  end

  @doc "The sentence for an ask that is over, or was never this person's on this page."
  @spec over() :: String.t()
  def over, do: gettext("This is no longer being asked for here, so nothing was changed.")

  @doc """
  The context that carries `ask` to an action of `MishkaCmsBuilder.AgentKindDocument`, given by
  code as `Ash.ActionInput.for_action/4`'s `:context`. An agent's call sets arguments only.
  """
  @spec context(ask()) :: map()
  def context(ask) when is_binary(ask), do: %{builder_assistant: %{ask: ask}}

  @doc "The ask a call's context carries (`context/1`), or `nil`."
  @spec asked_in(map() | nil) :: ask() | nil
  def asked_in(%{builder_assistant: %{ask: ask}}) when is_binary(ask), do: ask
  def asked_in(_context), do: nil

  @doc """
  `standing/3` for the record an action names, `id` of the editor kind `kind`: an ask made on
  another record is refused. Answers the session with it.
  """
  @spec standing_on(ask(), String.t(), String.t(), map() | nil) ::
          {:ok, asked(), DocumentSession.t()} | {:error, String.t()}
  def standing_on(ask, kind, id, actor) do
    with [{_page, %{token: token}}] <- Registry.lookup(@asks, {:ask, ask}),
         {:ok, %{section: ^kind, resource_id: ^id} = session} <- DocumentSession.fetch(token),
         {:ok, asked} <- standing(ask, session, actor) do
      {:ok, asked, session}
    else
      {:error, sentence} -> {:error, sentence}
      _elsewhere -> {:error, over()}
    end
  end

  @doc """
  Runs `action` of `MishkaCmsBuilder.AgentKindDocument` with `args` for `ask`, on the node of the
  page that asked. `opts` are the `:actor`, the `:tenant` and the call's own `:context`, as
  `Ash.ActionInput.for_action/4` takes them.
  """
  @spec run(ask(), atom(), map(), keyword()) :: {:ok, term()} | {:error, term()}
  def run(ask, action, args, opts) when is_binary(ask) and is_atom(action) do
    case page_node(ask) do
      nil ->
        {:error, over()}

      page_node when page_node == node() ->
        run_here(ask, action, args, opts)

      page_node ->
        page_node
        |> :rpc.call(__MODULE__, :run_here, [ask, action, args, opts])
        |> reached()
    end
  end

  @doc false
  @spec run_here(ask(), atom(), map(), keyword()) :: {:ok, term()} | {:error, term()}
  def run_here(ask, action, args, opts) do
    opts = Keyword.update(opts, :context, context(ask), &Map.merge(&1, context(ask)))

    MishkaCmsBuilder.AgentKindDocument
    |> Ash.ActionInput.for_action(action, args, opts)
    |> Ash.run_action()
  end

  # A node is looked for among those that are there: its name is a caller's text, never an atom.
  defp page_node(ask) do
    with [_random, name] <- String.split(ask, "."),
         {:ok, name} <- Base.url_decode64(name, padding: false) do
      Enum.find([node() | Node.list()], &(Atom.to_string(&1) == name))
    else
      _not_an_ask -> nil
    end
  end

  # The node went away in the middle of the call, or runs another release.
  defp reached({:badrpc, _reason}) do
    {:error,
     gettext(
       "The editor that asked could not be reached, so this change may not have been made. Read the document again."
     )}
  end

  defp reached(answer), do: answer
end
