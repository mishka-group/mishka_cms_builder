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
      `editable?`, and `locked`, why the page may not change the document now), and in the page
      editor `session` and `current_user`.
    * `run` — `{module, function}`, for the page editor alone: the editor draws its own chat and
      calls `function(prompt, scope, opts)` for each message, which answers `{:ok, message}`
      (`t:message/0`) or `{:error, sentence}`. The message's `ops` are applied as one undo step.
      `opts` names the document: `:token`, `:section`, `:resource_id`, `:site_id`. Without a
      `render`, this is what the page editor's tab shows.
    * `config.available?` — `{module, function}`, called with the site's id (`nil` for a record of
      no site) and the editor. An assistant that answers anything but `true`, such as one whose
      site has no key yet, is not there for that site. Left out, it always is. It is asked each
      time a tab is drawn and on every change, so it reads memory, never the database.
    * `config.take` — `{module, function}`, for an assistant that draws its own tab and takes a wish
      the editor hands it, such as an Audit finding with no fix of its own. See "A wish the editor
      hands on".
    * `permissions` — as on every descriptor: who may see it.

  ## A site has one

  The only assistant that serves an editor is that editor's, with nothing to pick. When several
  do, the site picks one in Settings, on the Assistant tab (`setting/0`, for whoever may change the
  site's settings; a master picks for each site, or for all of them). A site may also pick none.
  `pick/3` answers which one it is.

  ## A wish the editor hands on

  A press on Fix in the Audit, on a finding nobody has a fix for, asks the site's assistant. One that
  answers in the page editor's chat (`run`) is asked there. One with a `render` says how it is asked:

      config: %{take: {MyExtension.Assistant, :take}}

      def take(session, %{text: text, node_id: id, reason: :audit}, person) do
        case MyExtension.Assistant.ask(session.token, text, id, person) do
          {:ok, _answer} -> :ok
          {:error, sentence} -> {:error, sentence}
        end
      end

  From an editor kind's Audit the wish also names the finding's `rule` and, as `targets`, every part its
  row stands for (`t:wish/0`).

  It is called in the person's own editor page, so it may open an ask there (`ask/3`), and answers
  at once: `:ok` when it works on it, and the editor shows the Assistant tab, or `{:error, sentence}`,
  which the person reads. An assistant with neither takes no wish (`takes?/1`), and such a finding offers
  "Show me".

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

  ## A page, a layout, an error page, a component

  The page editor has the same door. Its page is seated as an editor kind's is, and an ask opened
  there stands for the document of its section, named `"page"`, `"layout"`, `"error-page"` or
  `"component"` as a kind is named by its key. A change goes through
  `MishkaCmsBuilder.EditorSession.apply_ops/4` with `asked:`, or from a job through
  `MishkaCmsBuilder.AgentDocument`'s `:read_document` and `:apply_ops` with `run/4`:

      Assistant.run(ask, :apply_ops, %{source: "page", id: id, ops: ops, label: "A shorter title"},
        actor: person, tenant: site_id)

  It lands in the editor the person has open and nowhere else: that page keeps the draft as it keeps
  the person's own changes, and nothing here publishes. The person may open the section's editor
  (`MishkaCmsCore.Runtime.Authoring.Section.allowed?/2`) and reads the document as the actor, or the
  change is refused; so is one while the editor stands on Published, where a change belongs to no
  draft. What it writes is held to `MishkaCmsCore.Runtime.AgentHeex`, as an agent's is.

  A `render` that follows something live, such as the work of a job, subscribes and calls `hear/2`:
  the page then hands it each message it hears.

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

  alias MishkaCmsBuilder.{DocumentSession, EditorSession}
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

  @typedoc "The session of an open editor: an editor kind's, or the page editor's."
  @type session :: DocumentSession.t() | EditorSession.t()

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

  @typedoc """
  What the editor asks for the person (`take/4`): the sentence to send, the node it is about, and where it
  was pressed. From an editor kind's Audit it has the finding's `rule` and as `targets` every part the
  pressed row stands for, containers and edges too, none for a finding about the whole document.
  """
  @type wish :: %{
          required(:text) => String.t(),
          required(:node_id) => String.t() | nil,
          required(:reason) => :audit,
          optional(:rule) => String.t(),
          optional(:targets) => [{:node | :container | :edge, String.t()}]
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

  @doc "Whether the editor can hand `assistant` a wish of the person's (`take/4`, or its `run`)."
  @spec takes?(Descriptor.t()) :: boolean()
  def takes?(%{config: %{take: {_module, _function}}}), do: true
  def takes?(%{render: nil, run: {_module, _function}}), do: true
  def takes?(_assistant), do: false

  @doc """
  Hands `assistant`, which draws its own tab, what `person` asked by a press in the open editor of
  `session`: its `config.take` is called in this process, the person's page.
  """
  @spec take(Descriptor.t(), session(), wish(), map() | nil) :: :ok | {:error, String.t()}
  def take(%{config: %{take: {module, function}}}, session, wish, person),
    do: apply(module, function, [session, wish, person])

  def take(_assistant, _session, _wish, _person),
    do: {:error, gettext("This assistant can't be asked from here.")}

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
  Has the page editor hand each message its page hears to the LiveComponent `module` with the id
  `id`, as `update(%{heard: message}, socket)`: for a `render` that subscribes to a topic of its own.
  Called from the component, once however often its tab is drawn. An editor kind's page hands
  messages on itself.
  """
  @spec hear(module(), String.t()) :: :ok
  def hear(module, id) when is_atom(module) and is_binary(id) do
    send(self(), {:assistant_hears, {module, id}})
    :ok
  end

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
           {:ok, _assistant} <- allowed(session, key, person),
           :ok <- unlocked(session) do
        ended()
        ask = named(:crypto.strong_rand_bytes(24)) <> "." <> named(Atom.to_string(node()))
        put({:ask, ask}, Map.put(seat, :assistant, key))
        {:ok, ask}
      end

    told(opened, token, key)
  end

  defp named(bytes), do: Base.url_encode64(bytes, padding: false)

  defp session(token) do
    with :error <- DocumentSession.fetch(token),
         :error <- EditorSession.fetch(token),
         do: {:error, over()}
  end

  @doc "The editor `session` belongs to: its kind's key, or its section as an address spells it."
  @spec editor(session()) :: String.t()
  def editor(%DocumentSession{section: key}), do: key
  def editor(%EditorSession{section: section}), do: Section.normalize(section)

  defp site(%DocumentSession{} = session), do: DocumentSession.record_site(session)
  defp site(%EditorSession{site_id: site_id}), do: site_id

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
      case session(token) do
        {:ok, session} -> editor(session)
        {:error, _gone} -> nil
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
  @spec standing(ask(), session(), map() | nil) :: {:ok, asked()} | {:error, String.t()}
  # The registry drops a closed page's ask a moment after the page ends, so this asks the page
  # itself.
  def standing(ask, %{token: token} = session, %{id: actor_id} = actor)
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

  # A page that only watches, looks at a version or runs a preview is told so before a model is
  # asked, not when the change comes back. The page editor has no such lock.
  defp unlocked(%{token: token}) do
    case DocumentSession.locked(token) do
      nil -> :ok
      sentence -> {:error, sentence}
    end
  end

  defp allowed(session, key, actor) do
    with :ok <- may_edit(session, actor), do: used(session, key, actor)
  end

  defp may_edit(session, actor) do
    case opens?(session, actor) and reaches?(actor, session) do
      true -> on_draft(session)
      false -> {:error, gettext("You may not change this document, so its assistant may not.")}
    end
  end

  defp opens?(%DocumentSession{kind: kind}, actor), do: Kind.allowed?(kind, actor)
  defp opens?(%EditorSession{section: section}, actor), do: Section.allowed?(actor, section)

  defp reaches?(actor, session),
    do: AdminSite.master?(actor) or actor.site_id == site(session)

  defp on_draft(%EditorSession{stage: :published}) do
    {:error,
     gettext(
       "The editor stands on Published, and the assistant changes a draft only. Switch to Draft, then ask again."
     )}
  end

  defp on_draft(_session), do: :ok

  defp used(session, key, actor) do
    with {:ok, assistant} <-
           pick(editor(session), site(session), actor),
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
  The context that carries `ask` to an action of `MishkaCmsBuilder.AgentKindDocument` or
  `MishkaCmsBuilder.AgentDocument`, given by code as `Ash.ActionInput.for_action/4`'s `:context`. An agent's call sets arguments only.
  """
  @spec context(ask()) :: map()
  def context(ask) when is_binary(ask), do: %{builder_assistant: %{ask: ask}}

  @doc "The ask a call's context carries (`context/1`), or `nil`."
  @spec asked_in(map() | nil) :: ask() | nil
  def asked_in(%{builder_assistant: %{ask: ask}}) when is_binary(ask), do: ask
  def asked_in(_context), do: nil

  @doc """
  `standing/3` for the record an action names, `id` of the editor `editor` (`editor/1`): an ask made
  on another record is refused. Answers the session with it.
  """
  @spec standing_on(ask(), String.t(), String.t(), map() | nil) ::
          {:ok, asked(), session()} | {:error, String.t()}
  def standing_on(ask, editor, id, actor) do
    with [{_page, %{token: token}}] <- Registry.lookup(@asks, {:ask, ask}),
         {:ok, %{resource_id: ^id} = session} <- session(token),
         ^editor <- editor(session),
         {:ok, asked} <- standing(ask, session, actor) do
      {:ok, asked, session}
    else
      {:error, sentence} -> {:error, sentence}
      _elsewhere -> {:error, over()}
    end
  end

  @doc """
  Runs `action` with `args` for `ask`, on the node of the page that asked: one of
  `MishkaCmsBuilder.AgentDocument` when `args` name a `source`, a section of the page editor, else one
  of `MishkaCmsBuilder.AgentKindDocument`. `opts` are the `:actor`, the `:tenant` and the call's own `:context`, as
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

    {resource, args} = changed_through(args)

    resource
    |> Ash.ActionInput.for_action(action, args, opts)
    |> Ash.run_action()
  end

  # The actions spell a section with an underscore, an editor's key with a dash.
  defp changed_through(%{source: section} = args),
    do: {MishkaCmsBuilder.AgentDocument, %{args | source: Section.to_underscored(section)}}

  defp changed_through(args), do: {MishkaCmsBuilder.AgentKindDocument, args}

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
