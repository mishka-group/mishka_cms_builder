# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.PageAgents do
  @moduledoc """
  The page editor's side of working with people and agents on one document, kept out of
  `MishkaCmsBuilderWeb.Live.BuilderLive`, which calls it:

    * **People see each other.** Everyone with the document open meets on the record's presence
      key (`MishkaCmsBuilder.Presence.record/2`), whichever session each one has, so the top bar's
      avatars show two people who opened the same page apart, and the agents working on it.
    * **The switch.** The Assistant tab's card (`MishkaCmsBuilderWeb.Live.KindAssistant.agents/1`)
      turns agents on or off for the document (`MishkaCmsBuilder.AgentAccess`), says who turned
      them on, lists the agents connected now and draws what other packages add on
      `"builder:agent:connect"`.
    * **Another session's draft.** When a draft of the same document that this session does not
      write changes, one line says so, with a button that joins the session writing it.
    * **Who is doing what.** The banner's activity line (`activity/2`) lists only the agents
      working now or active in the last minute, each by the app it said it is, then its key, the
      MCP it came through and its last change, read from its presence entry
      (`MishkaCmsBuilder.AgentPresence.did/6`), and each person by the part they have selected
      (`on_node/2`). A change or a read counts as working for a few seconds, then settles:
      `follow_activity/2` sends the LiveView `{:agent_activity, {:settle, id, at}}` with
      `Process.send_after/3` (`config :mishka_cms_builder, :agent_activity_settle`, in
      milliseconds, 4 seconds by default). A minute after it was last active
      (`{:agent_activity, {:expire, id, at}}`, `live_for/0`) the row folds away, and an agent
      that left the document's presence, or whose key was revoked, goes at once. `{:agent_activity,
      :clock}` every 30 seconds while a change is shown keeps its "ago" true. All go to
      `activity_message/2`. Under the rows, Recent (Earlier when none is live) folds out the last
      four agent changes on this document, from History, each by its app and MCP, and each opening
      the History sheet on that change alone (`entry`, its History row's id).
    * **An agent's details.** Pressing a row opens a small card (`about/2`, `"agent_about"`) with
      its app and key, the person it acts as, when it connected and its last changes here; what
      the package that connects agents answers on `"builder:agent:about"` adds the MCP and its
      address, its page on the hub and its calls today. A press outside or Escape closes it.

  ## Connecting an agent and its decisions

  The "Connect an agent" dialog (`MishkaCmsBuilderWeb.Live.AgentConnect`) walks a person through
  turning agents on, picking their agent, signing in or making a key, copying the setup and
  testing it, all here; the package that connects agents answers it through
  `MishkaCmsBuilder.AgentConnect`'s events. Its state is the `:agent_connect` assign
  (`connect_event/2` takes the dialog's presses as `"agent_connect"` with a `"do"`). It opens by
  itself, once, on its second step, when the person turns agents on from the banner with none of
  their agents here yet and a package fills the guide.

  While agents are on, the document's waiting decision cards the person may answer are drawn in
  the Assistant tab with Approve and Reject (`answer_card/2`, `"agent_card_answer"`), read again
  on each broadcast of the guide's `cards` topics. A card leads with its sentence and who asks,
  its arguments under a closed Details; once answered it shows the answer for `settle_ms/0` and
  folds away (`{:agent_card_settled, id}`, `settled/2`). A Reject's picked reason stays picked
  while the note is typed (`note_card/2`). While the dialog's test waits, the guide's
  `connect` topics are followed too, and the test turns "Connected" on what
  `"builder:agent:status"` says of a broadcast, or when one of the person's agents reaches the
  document's presence. `watched/2` takes those broadcasts.

  An editor kind's page (`MishkaCmsBuilderWeb.Live.KindHost`) draws the same card for its record,
  with the section `{:kind, key}` and the record as `%{id, site_id}`: `assign_card/4`,
  `refresh_agents/2` and `toggle/3` serve it.

  ## `"builder:agent:connect"`

  A transform event: the payload is `%{section:, resource_id:, site_id:, actor:, on?:, entries: []}`
  and a plugin appends entries to `entries`. The card folds them under one "Connect an agent" row,
  closed until it is pressed, and draws them in the order they come. An entry is one of:

    * a value, `%{label: String.t(), value: String.t()}`, drawn whole with Copy, or as a link with
      an optional `href`: the address an agent connects to;
    * a picker, `%{label: String.t(), choices: [choice]}`, drawn as chips with the first one picked
      and the picked one's blocks under them. A choice is `%{key:, label:, blocks: [block]}` (`key`
      of `[a-z0-9_]`), a block `%{text:}` with an optional `title` and `sub`, drawn as code with
      Copy, or with `note: true` as a short note: each agent's own setup.

  An entry, choice or block of another shape is dropped.

      defmodule MyHub.Plugins.EditorConnect do
        use MishkaInstaller.Event.Hook, event: "builder:agent:connect"

        def call(%{entries: entries} = payload) do
          agent = %{key: "my_agent", label: "My agent", blocks: [%{title: "Add it", text: "my-agent add https://..."}]}
          added = [%{label: "Your agent", choices: [agent]}, %{label: "Address", value: "https://..."}]
          {:reply, %{payload | entries: entries ++ added}}
        end
      end
  """
  use Gettext, backend: MishkaCmsCore.Gettext

  require Ash.Query

  import Phoenix.Component, only: [assign: 2, assign: 3, assign_new: 3]
  import Phoenix.LiveView, only: [connected?: 1, push_navigate: 2, put_flash: 3]

  alias MishkaCmsBuilder.{AgentAccess, AgentConnect, Document, DocumentSession, EditorSession}
  alias MishkaCmsBuilder.{HistoryEvent, Presence}
  alias MishkaCmsCore.Accounts.Helper
  alias MishkaCmsBuilder.EditorSession.Keeper
  alias MishkaCmsBuilder.States.EditorSessionState
  alias MishkaCmsBuilderWeb.Paths
  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Runtime.Authoring.{Drafts, Section}

  @connect_event "builder:agent:connect"
  @draft_events ["created", "updated", "destroyed"]
  @default_settle 4_000
  @clock :timer.seconds(30)
  @shown 2
  @settle_ms 3_000
  @live_for 60_000
  @recent 4

  @doc """
  The presence key of the editor's document: the record's, or the session's own token while the
  document is not made yet.
  """
  @spec key(String.t(), map() | nil, map()) :: String.t()
  def key(section, %{id: id}, _editor) when is_binary(id), do: Presence.record(section, id)
  def key(_section, _record, editor), do: editor.token

  @doc """
  On the connected mount: joins the record's presence and follows what the switch and the other
  sessions' drafts publish. Then assigns `:presence_key`, `:editors`, `:agent_card` and
  `:elsewhere`.
  """
  @spec mount(Phoenix.LiveView.Socket.t(), String.t(), map() | nil, map() | nil, map()) ::
          Phoenix.LiveView.Socket.t()
  def mount(socket, section, record, actor, editor) do
    key = key(section, record, editor)

    if connected?(socket), do: follow(key, section, record, actor)

    socket
    |> assign(:presence_key, key)
    |> assign(:elsewhere, nil)
    |> assign(agent_working: %{}, agent_seen: %{}, agent_clock?: false, presence_on: nil)
    |> assign(agent_idle: %{}, agent_recent: [], agent_about: nil)
    |> assign(:agent_now, DateTime.utc_now())
    |> assign_editors(actor)
    |> assign_card(section, record, actor)
  end

  defp follow(key, section, record, actor) do
    Presence.join(key, actor)
    EditorSession.subscribe(key)

    if record do
      Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, AgentAccess.topic(record.id))
      Enum.each(draft_topics(section, actor), &Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, &1))
    end
  end

  defp draft_topics(section, actor) do
    case Drafts.preview_segment(Section.normalize(section)) do
      nil -> []
      segment -> MishkaGervaz.Table.Realtime.topics("#{segment}_draft", actor, @draft_events)
    end
  end

  @doc "Everyone else with the document open, people and agents, for the top bar."
  @spec assign_editors(Phoenix.LiveView.Socket.t(), map() | nil) :: Phoenix.LiveView.Socket.t()
  def assign_editors(socket, actor) do
    editors =
      case connected?(socket) do
        true ->
          Presence.others(socket.assigns.presence_key, actor, socket.assigns[:editors] || [])

        false ->
          []
      end

    socket
    |> assign(:editors, editors)
    |> refresh_agents(editors)
  end

  @doc """
  The card's list of agents connected now, from everyone with the document open, and what each
  is doing (`follow_activity/2`).
  """
  @spec refresh_agents(Phoenix.LiveView.Socket.t(), [map()]) :: Phoenix.LiveView.Socket.t()
  def refresh_agents(%{assigns: %{agent_card: %{} = card}} = socket, editors) do
    socket
    |> assign(:agent_card, %{card | agents: Presence.agents(editors)})
    |> follow_activity(editors)
    |> present(editors)
  end

  def refresh_agents(socket, editors), do: follow_activity(socket, editors)

  @doc """
  Marks as working each agent whose last call (`busy_at`) or change (`last.at`) is new to this
  page and a few seconds old at most, and asks for `{:agent_activity, {:settle, id, at}}` once that
  time has passed, which `activity_message/2` takes to put it back to idle. An agent that left is
  forgotten.

  An agent with nothing new for `live_for/0` leaves the live rows: `{:agent_activity, {:expire,
  id, at}}` is asked for then, and one already that old (a reload) leaves at once. A new change
  also leads the "Recent" list, so it needs no read.
  """
  @spec follow_activity(Phoenix.LiveView.Socket.t(), [map()]) :: Phoenix.LiveView.Socket.t()
  def follow_activity(socket, editors) do
    seen = Map.get(socket.assigns, :agent_seen, %{})
    now = DateTime.utc_now()
    agents = Presence.agents(editors)
    lasts = for agent <- agents, at = active_at(agent), into: %{}, do: {agent.id, at}
    fresh = Map.filter(lasts, fn {id, at} -> Map.get(seen, id) != at end)

    news = Map.filter(fresh, fn {_id, at} -> DateTime.diff(now, at, :millisecond) < settle() end)
    {gone, live} = Map.split_with(fresh, fn {_id, at} -> age(now, at) >= @live_for end)

    if connected?(socket) do
      Enum.each(news, fn {id, at} -> send_settle(id, at, settle_in(now, at)) end)
      Enum.each(live, fn {id, at} -> send_expire(id, at, @live_for - age(now, at)) end)
    end

    working =
      socket.assigns
      |> Map.get(:agent_working, %{})
      |> Map.merge(news)
      |> Map.take(Map.keys(lasts))

    idle =
      socket.assigns
      |> Map.get(:agent_idle, %{})
      |> Map.merge(gone)
      |> Map.filter(fn {id, at} -> Map.get(lasts, id) == at end)

    socket
    |> assign(agent_seen: lasts, agent_working: working, agent_idle: idle, agent_now: now)
    |> recent_news(agents, seen)
  end

  @doc """
  The details an agent's activity row opens, `"agent_about"` with `"do"`: `"open"` and the row's
  `"ref"` (`:erlang.phash2/1` of its presence id, which names the key and so never reaches a page
  that may not read it) reads them, `"close"` (pressing outside it, or Escape) closes them. They are what its
  presence entry knows (the agent, its key, the MCP, the person it acts as, when it connected),
  its last changes here from "Recent", and what `"builder:agent:about"` adds (the MCP's address,
  its page on the hub, how many calls it made today). An agent whose person the reader may not
  see asks nothing of that event.
  """
  @spec about(Phoenix.LiveView.Socket.t(), map()) :: Phoenix.LiveView.Socket.t()
  def about(socket, %{"do" => "open", "ref" => ref}) when is_integer(ref) do
    socket.assigns
    |> Map.get(:editors, [])
    |> Presence.agents()
    |> Enum.find(&(:erlang.phash2(&1.id) == ref))
    |> case do
      nil -> assign(socket, :agent_about, nil)
      agent -> assign(socket, :agent_about, about_of(socket, agent))
    end
  end

  def about(socket, _params), do: assign(socket, :agent_about, nil)

  defp about_of(socket, agent) do
    row = agent_row(agent, socket.assigns[:agent_working] || %{})
    said = said_about(socket, agent)

    Map.merge(row, %{
      changes: Enum.filter(socket.assigns[:agent_recent] || [], &(&1.agent == agent.agent)),
      mcp: said.mcp,
      hub: said.hub,
      calls_today: said.calls_today
    })
  end

  defp said_about(%{assigns: %{agent_card: %{base: _base}}} = socket, agent)
       when agent.shown? != false do
    AgentConnect.about(base(socket), %{
      client_id: agent[:client_id],
      name: agent.agent,
      app: agent[:app],
      via: agent[:via]
    })
  end

  defp said_about(_socket, _agent), do: %{mcp: nil, hub: nil, calls_today: nil}

  @doc "How long an agent with nothing new stays in the live rows: 60 seconds."
  @spec live_for() :: pos_integer()
  def live_for, do: @live_for

  defp active_at(agent) do
    [agent[:busy_at], get_in(agent, [:last, :at])]
    |> Enum.filter(&match?(%DateTime{}, &1))
    |> Enum.max(DateTime, fn -> nil end)
  end

  defp age(now, at), do: DateTime.diff(now, at, :millisecond)

  defp send_expire(id, at, after_ms),
    do: Process.send_after(self(), {:agent_activity, {:expire, id, at}}, max(after_ms, 0))

  # A change this page has not shown yet leads "Recent", newest first.
  defp recent_news(socket, agents, seen) do
    news =
      for %{last: %{label: label, at: at} = last} = agent <- agents,
          Map.get(seen, agent.id) != active_at(agent),
          not Enum.any?(socket.assigns[:agent_recent] || [], &told?(&1, agent, last)) do
        %{
          id: "#{agent.id}:#{DateTime.to_unix(at, :microsecond)}",
          agent: agent.agent,
          app: agent[:app],
          via: agent[:via],
          label: label,
          entry: last[:entry],
          at: at
        }
      end

    case news do
      [] ->
        socket

      news ->
        recent =
          (news ++ (socket.assigns[:agent_recent] || []))
          |> Enum.sort_by(&DateTime.to_unix(&1.at, :microsecond), :desc)
          |> Enum.take(@recent)

        assign(socket, :agent_recent, recent)
    end
  end

  # The list a page starts with is read from History, whose row has a time of its own: the entry
  # says that both are one change.
  defp told?(%{entry: entry}, _agent, %{entry: entry}) when is_binary(entry), do: true
  defp told?(line, agent, last), do: line.at == last.at and line.agent == agent.agent

  defp send_settle(id, at, after_ms),
    do: Process.send_after(self(), {:agent_activity, {:settle, id, at}}, after_ms)

  defp settle_in(now, at), do: max(settle() - DateTime.diff(now, at, :millisecond), 0)

  defp settle,
    do: Application.get_env(:mishka_cms_builder, :agent_activity_settle, @default_settle)

  @doc """
  Takes the activity line's messages: `{:agent_activity, {:settle, id, at}}` puts the agent `id`
  back to idle when `at` is still its last change, `{:agent_activity, {:expire, id, at}}` takes it
  out of the live rows when `at` is still its last call or change, and `{:agent_activity, :clock}` draws the
  line again so its "ago" stays true, every 30 seconds while an agent here has a change to show.
  """
  @spec activity_message(Phoenix.LiveView.Socket.t(), tuple()) :: Phoenix.LiveView.Socket.t()
  def activity_message(%{assigns: assigns} = socket, {:agent_activity, {:settle, id, at}}) do
    working =
      case Map.get(assigns[:agent_working] || %{}, id) do
        ^at -> Map.delete(assigns.agent_working, id)
        _newer -> assigns[:agent_working] || %{}
      end

    socket
    |> assign(agent_working: working, agent_now: DateTime.utc_now())
    |> keep_clock()
  end

  def activity_message(%{assigns: assigns} = socket, {:agent_activity, {:expire, id, at}}) do
    case Map.get(assigns[:agent_seen] || %{}, id) do
      ^at -> assign(socket, :agent_idle, Map.put(assigns[:agent_idle] || %{}, id, at))
      _newer -> socket
    end
  end

  def activity_message(socket, {:agent_activity, :clock}) do
    socket
    |> assign(agent_clock?: false, agent_now: DateTime.utc_now())
    |> keep_clock()
  end

  defp keep_clock(%{assigns: %{agent_clock?: true}} = socket), do: socket

  defp keep_clock(socket) do
    case socket.assigns[:agent_seen] || %{} do
      seen when map_size(seen) == 0 ->
        socket

      _shown ->
        Process.send_after(self(), {:agent_activity, :clock}, @clock)
        assign(socket, :agent_clock?, true)
    end
  end

  @doc """
  The activity line, for `MishkaCmsBuilderWeb.Live.KindAssistant.agents/1`.

  `rows` are the live ones: the agents working now or active within `live_for/0` (not in
  `state.idle`), working ones leading and then by their last call or change, then the people who
  have a part selected. The first `shown` are drawn, and the rest fold under "+N more". `recent`
  is the last few agent changes on the document (`state.recent`), drawn under "Recent" (or
  "Earlier" with no live row), closed at first: each is `%{id, agent, app, via, label, entry, at}`,
  `entry` the id of its History row, or of its step in a kind's session (`nil` for a change with none).

  An agent row is `%{kind: :agent, id, initials, agent, app, via, title, label, at, working?,
  reading?, connected_at, client_id}`, its `label` the last change's (`nil` when it has only read
  so far); a person's is `%{kind: :person, id, initials, title, on}`.
  """
  @spec activity([map()], map()) :: %{rows: [map()], shown: pos_integer(), recent: [map()]}
  def activity(editors, state) do
    working = state[:working] || %{}
    idle = state[:idle] || %{}

    agents =
      editors
      |> Presence.agents()
      |> Enum.reject(&is_map_key(idle, &1.id))
      |> Enum.map(&agent_row(&1, working))
      |> Enum.sort_by(&{not &1.working?, -unix(&1.busy)})

    people =
      for %{on: on} = person <- Presence.people(editors), is_binary(on) do
        %{kind: :person, id: person.id, initials: person.initials, title: person.name, on: on}
      end

    %{rows: agents ++ people, shown: @shown, recent: state[:recent] || []}
  end

  defp agent_row(agent, working) do
    last = agent[:last] || %{}
    busy = active_at(agent)

    %{
      kind: :agent,
      id: agent.id,
      initials: agent.initials,
      agent: agent.agent,
      app: agent[:app],
      via: agent[:via],
      title: agent.name,
      label: last[:label],
      at: last[:at] || busy,
      busy: busy,
      working?: Map.has_key?(working, agent.id),
      reading?: reading?(busy, last[:at]),
      connected_at: connected_at(agent[:at]),
      client_id: agent[:client_id]
    }
  end

  # Its last call came after its last change: what it is doing now is reading.
  defp reading?(%DateTime{} = busy, %DateTime{} = changed), do: DateTime.after?(busy, changed)
  defp reading?(%DateTime{}, nil), do: true
  defp reading?(_busy, _changed), do: false

  defp connected_at(seconds) when is_integer(seconds), do: DateTime.from_unix!(seconds)
  defp connected_at(_none), do: nil

  defp unix(%DateTime{} = at), do: DateTime.to_unix(at, :millisecond)
  defp unix(_never), do: 0

  @doc """
  Puts the part this person has selected in `editor` on their presence entry
  (`MishkaCmsBuilder.Presence.on_node/4`), by the name a reader calls it, when it changed since
  the last time: the others' activity line shows it.
  """
  @spec on_node(Phoenix.LiveView.Socket.t(), map()) :: Phoenix.LiveView.Socket.t()
  def on_node(%{assigns: %{presence_key: key} = assigns} = socket, %{tree: tree, selection: id}) do
    label = Document.Tree.label(tree, id)

    case connected?(socket) and label != assigns[:presence_on] do
      true ->
        Presence.on_node(self(), key, assigns[:current_user], label)
        assign(socket, :presence_on, label)

      false ->
        socket
    end
  end

  def on_node(socket, _editor), do: socket

  @doc """
  The Assistant tab's card for the document: `nil` while the document is not made yet, else
  whether agents are on, who turned them on and when, the agents connected now and the
  `"builder:agent:connect"` entries.
  """
  @spec assign_card(Phoenix.LiveView.Socket.t(), AgentAccess.section(), map() | nil, map() | nil) ::
          Phoenix.LiveView.Socket.t()
  def assign_card(socket, _section, nil, _actor) do
    socket
    |> assign(:agent_card, nil)
    |> assign_new(:agent_connect, &closed/0)
  end

  def assign_card(socket, section, record, actor) do
    access = AgentAccess.on(section, record.id, site(actor, record))
    on? = not is_nil(access)
    {entries, guide} = entries(section, record, actor, on?)

    card = %{
      on?: on?,
      by: by(access, actor),
      at: access && access.inserted_at,
      agents: Presence.agents(socket.assigns[:editors] || []),
      entries: entries,
      guide: guide,
      section: section_name(section),
      base: %{section: section_name(section), resource_id: record.id, site_id: record.site_id}
    }

    socket
    |> assign(:agent_card, card)
    |> assign_new(:agent_connect, &closed/0)
    |> assign_new(:agent_watch, fn -> MapSet.new() end)
    |> follow_cards(card)
    |> load_recent(section, record, actor)
  end

  # THE "RECENT" LIST STARTS FROM HISTORY, in one read while agents are on: a document's last agent
  # rows (`MishkaCmsBuilder.HistoryEvent`), or a kind's from its session's own steps, which cost no
  # read. An agent is named only to a reader who may see the person it acted as, as History does.
  defp load_recent(%{assigns: %{agent_card: %{on?: true}}} = socket, section, record, actor) do
    case connected?(socket) do
      true -> assign(socket, :agent_recent, recent(section, record, actor, socket.assigns))
      false -> socket
    end
  end

  defp load_recent(socket, _section, _record, _actor), do: socket

  defp recent({:kind, _key}, _record, actor, %{session: %DocumentSession{} = session}) do
    session
    |> DocumentSession.entries()
    |> Enum.filter(&(is_binary(&1.agent) and is_nil(&1.assistant) and not &1.undone?))
    |> Enum.take(@recent)
    |> Enum.map(fn entry ->
      %{
        id: "step:#{entry.index}",
        agent: kind_agent(entry, actor),
        app: nil,
        via: nil,
        label: entry.label,
        entry: entry.id,
        at: entry.at
      }
    end)
  end

  defp recent({:kind, _key}, _record, _actor, _assigns), do: []

  defp recent(section, record, actor, _assigns) do
    HistoryEvent
    |> Ash.Query.filter(
      source_type == ^Section.to_atom!(Section.normalize(section)) and source_id == ^record.id and
        author_type == :agent
    )
    |> Ash.Query.sort(inserted_at: :desc)
    |> Ash.Query.limit(@recent)
    |> Ash.Query.select([:id, :label, :backend, :app, :via, :inserted_at, :author_id])
    |> Ash.Query.load(:author)
    |> Ash.read(actor: actor, tenant: record.site_id)
    |> case do
      {:ok, rows} -> Enum.map(rows, &recent_row(&1, actor))
      {:error, _refused} -> []
    end
  end

  defp recent_row(row, actor) do
    row
    |> author_shown?(actor)
    |> agent_named(row)
    |> Map.merge(%{id: row.id, label: row.label, entry: row.id, at: row.inserted_at})
  end

  # Named as the presence entry is (`MishkaCmsBuilder.Presence`): the key's name, the app and the MCP
  # only to a reader who may see the person the agent acted as.
  defp agent_named(true, row),
    do: %{agent: row.backend || gettext("Agent"), app: row.app, via: row.via}

  defp agent_named(false, _row), do: %{agent: gettext("Agent"), app: nil, via: nil}

  # A master reads every author, anyone their own; else the author must be one they may see.
  defp author_shown?(_row, %{site_id: nil}), do: true
  defp author_shown?(%{author_id: id}, %{id: id}), do: true

  defp author_shown?(%{author: %{} = author}, actor),
    do: not is_nil(Helper.visible_to(author, actor))

  defp author_shown?(_row, _actor), do: false

  defp kind_agent(entry, %{site_id: nil}), do: entry.agent
  defp kind_agent(%{actor_id: id} = entry, %{id: id}), do: entry.agent
  defp kind_agent(_entry, _actor), do: gettext("Agent")

  defp closed,
    do: %{
      open?: false,
      step: 1,
      agent: nil,
      way: :browser,
      key: nil,
      key_error: nil,
      test: nil,
      opened?: false,
      cards: [],
      reasons: [],
      settled: %{},
      noted: MapSet.new(),
      picked: %{}
    }

  defp site(%{site_id: site_id}, _record) when is_binary(site_id), do: site_id
  defp site(_actor, record), do: record.site_id

  defp by(nil, _viewer), do: nil

  defp by(access, viewer) do
    case Ash.load(access, :turned_on_by, authorize?: false) do
      {:ok, %{turned_on_by: person}} -> Presence.name(person, viewer)
      {:error, _reason} -> nil
    end
  end

  defp entries(section, record, actor, on?) do
    answer =
      Events.transform(@connect_event, %{
        section: section_name(section),
        resource_id: record.id,
        site_id: record.site_id,
        actor: actor,
        on?: on?,
        entries: [],
        guide: nil
      })

    {answer |> Map.get(:entries, []) |> Enum.flat_map(&entry/1),
     AgentConnect.guide(Map.get(answer, :guide))}
  end

  defp entry(%{label: label, choices: choices} = entry)
       when is_binary(label) and is_list(choices) do
    case Enum.flat_map(choices, &choice/1) do
      [] -> []
      kept -> [%{entry | choices: kept}]
    end
  end

  defp entry(%{label: label, value: value} = entry) when is_binary(label) and is_binary(value),
    do: [entry]

  defp entry(_entry), do: []

  defp choice(%{key: key, label: label, blocks: blocks} = choice)
       when is_binary(key) and is_binary(label) and is_list(blocks) do
    case {key =~ ~r/\A[a-z0-9_]+\z/,
          Enum.filter(blocks, &match?(%{text: text} when is_binary(text), &1))} do
      {true, [_block | _rest] = kept} -> [%{choice | blocks: kept}]
      _refused -> []
    end
  end

  defp choice(_choice), do: []

  defp section_name({:kind, key}), do: key
  defp section_name(section), do: Section.normalize(section)

  @doc """
  Turns agents on for the document when they are off, off when they are on, as the person at the
  editor: the action's own policy holds them to the editor's permission and their site.
  """
  @spec toggle(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def toggle(%{assigns: %{record: nil}} = socket), do: socket

  def toggle(%{assigns: %{section: section, record: record}} = socket),
    do: toggle(socket, section, record)

  @doc "Turns agents on or off for `record` of `section`, as `toggle/1` does for the page's own."
  @spec toggle(Phoenix.LiveView.Socket.t(), AgentAccess.section(), map()) ::
          Phoenix.LiveView.Socket.t()
  def toggle(%{assigns: %{agent_card: card} = assigns} = socket, section, record) do
    actor = assigns[:current_user]

    case switch(card, section, record, actor) do
      :ok ->
        socket
        |> assign_card(section, record, actor)
        |> first_open(card)

      {:error, _reason} ->
        put_flash(socket, :error, refused())
    end
  end

  # THE FIRST TIME AGENTS GO ON HERE, the dialog opens on its second step by itself, unless the
  # person's own agent is already on the document, or nobody connects agents on this site.
  defp first_open(%{assigns: %{agent_card: %{on?: true, guide: %{}}} = assigns} = socket, %{
         on?: false
       }) do
    mine? = Enum.any?(assigns.agent_card.agents, &(&1[:person_id] == actor_id(assigns)))

    case assigns.agent_connect do
      %{opened?: false, open?: false} when not mine? -> open(socket, 2)
      _seen -> socket
    end
  end

  defp first_open(socket, _before), do: socket

  defp actor_id(%{current_user: %{id: id}}), do: id
  defp actor_id(_assigns), do: nil

  defp switch(%{on?: true}, section, record, actor),
    do: AgentAccess.turn_off(section, record, actor)

  defp switch(_off, section, record, actor) do
    case AgentAccess.turn_on(section, record, actor) do
      {:ok, _access} -> :ok
      error -> error
    end
  end

  defp refused, do: gettext("Agents could not be switched for this document.")

  @doc """
  A draft of the document changed: one line when it is a draft this session does not write,
  naming it, with a button that joins the session writing it (`join/2`). A draft of another
  document changes nothing.

  THIS SESSION'S OWN FIRST WRITE MAKES ITS DRAFT, and its notice can come before the session says
  which draft that is. So a draft that is not this page's is asked of the session once the write
  running for it is over (`MishkaCmsBuilder.EditorSession.Keeper.fetch/2`): only then is it news.
  """
  @spec draft_changed(Phoenix.LiveView.Socket.t(), struct()) :: Phoenix.LiveView.Socket.t()
  def draft_changed(%{assigns: %{record: %{id: id}} = assigns} = socket, draft) do
    key = Drafts.source_key(Section.normalize(assigns.section))

    case {Map.get(draft, key), draft.id} do
      {^id, mine} when mine == assigns.editor.draft_id ->
        socket

      {^id, _other} ->
        socket |> assign(:drafts?, true) |> elsewhere(Keeper.fetch(assigns.editor.token), draft)

      _other_document ->
        socket
    end
  end

  def draft_changed(socket, _draft), do: socket

  defp elsewhere(socket, {:ok, %{draft_id: id}}, %{id: id}), do: socket

  defp elsewhere(socket, _session, draft) do
    line = %{draft_id: draft.id, label: Drafts.display_label(Map.get(draft, :label))}
    assign(socket, :elsewhere, line)
  end

  @doc "The draft `draft_id` was deleted: the line that offers the session writing it goes."
  @spec draft_gone(Phoenix.LiveView.Socket.t(), String.t()) :: Phoenix.LiveView.Socket.t()
  def draft_gone(%{assigns: %{elsewhere: %{draft_id: id}}} = socket, id), do: dismiss(socket)
  def draft_gone(socket, _draft_id), do: socket

  @doc """
  Joins the session writing the draft `draft_id` of this document: the page opens again on it,
  where both people edit one draft and see each other's changes. Asked when pressed, not when the
  line was drawn, so a session opened since is found. With none open, says so.
  """
  @spec join(Phoenix.LiveView.Socket.t(), String.t()) :: Phoenix.LiveView.Socket.t()
  def join(%{assigns: %{section: section, record: %{id: id}, editor: editor}} = socket, draft_id) do
    section
    |> Section.to_underscored()
    |> EditorSessionState.on_draft(id, draft_id, nil, editor.status)
    |> case do
      {:ok, %{token: token}} ->
        push_navigate(socket,
          to: Paths.builder_path(section, id) <> "?" <> URI.encode_query(session: token)
        )

      :error ->
        socket
        |> assign(:elsewhere, nil)
        |> put_flash(:info, gettext("Nobody has that draft open now. Open it from Drafts."))
    end
  end

  def join(socket, _draft_id), do: socket

  @doc "Puts the other session's line away."
  @spec dismiss(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def dismiss(socket), do: assign(socket, :elsewhere, nil)

  @doc """
  Takes a press in the "Connect an agent" dialog, `"agent_connect"` with its `"do"`: `open`,
  `close`, `step` (`"to"`), `agent` (`"key"`), `way` (`"way"`: `browser` or `key`), `key` (makes a
  key on `"builder:agent:key"`), `test` (waits for the agent's first call) and `stop`.
  """
  @spec connect_event(Phoenix.LiveView.Socket.t(), map()) :: Phoenix.LiveView.Socket.t()
  def connect_event(%{assigns: %{agent_card: %{}}} = socket, %{"do" => what} = params),
    do: connect(socket, what, params)

  def connect_event(socket, _params), do: socket

  defp connect(socket, "open", _params) do
    case socket.assigns.agent_card do
      %{on?: true} -> open(socket, 2)
      _off -> open(socket, 1)
    end
  end

  defp connect(socket, "close", _params) do
    socket
    |> stop_test()
    |> update_connect(&%{&1 | open?: false, key: nil, key_error: nil, test: nil})
  end

  defp connect(socket, "step", %{"to" => to}) when to in 1..4,
    do: update_connect(socket, &%{&1 | step: to})

  defp connect(socket, "step", %{"to" => to}) when is_binary(to) do
    case Integer.parse(to) do
      {step, ""} -> connect(socket, "step", %{"to" => step})
      _other -> socket
    end
  end

  defp connect(socket, "agent", %{"key" => key}) do
    case Enum.any?(guide_agents(socket), &(&1.key == key)) do
      true -> update_connect(socket, &%{&1 | agent: key})
      false -> socket
    end
  end

  defp connect(socket, "way", %{"way" => way}) when way in ["browser", "key"],
    do: update_connect(socket, &%{&1 | way: String.to_existing_atom(way)})

  defp connect(%{assigns: %{agent_connect: %{key: nil} = state}} = socket, "key", _params) do
    case AgentConnect.key(base(socket), state.agent || first_agent(socket)) do
      {:ok, key} -> update_connect(socket, &%{&1 | key: key, key_error: nil, way: :key})
      {:error, sentence} -> update_connect(socket, &%{&1 | key_error: sentence})
      nil -> update_connect(socket, &%{&1 | key_error: nobody()})
    end
  end

  defp connect(socket, "test", _params) do
    socket
    |> update_connect(&%{&1 | test: %{since: DateTime.utc_now(), status: nil}})
    |> subscribe(connect_topics(socket))
    |> present(socket.assigns[:editors] || [])
  end

  defp connect(socket, "stop", _params),
    do: socket |> stop_test() |> update_connect(&%{&1 | test: nil})

  defp connect(socket, _what, _params), do: socket

  defp open(socket, step) do
    update_connect(socket, fn state ->
      %{state | open?: true, opened?: true, step: step, agent: state.agent || first_agent(socket)}
    end)
  end

  defp update_connect(socket, fun),
    do: assign(socket, :agent_connect, fun.(socket.assigns[:agent_connect] || closed()))

  defp guide_agents(%{assigns: %{agent_card: %{guide: %{agents: agents}}}}), do: agents
  defp guide_agents(_socket), do: []

  defp first_agent(socket) do
    case guide_agents(socket) do
      [%{key: key} | _rest] -> key
      [] -> nil
    end
  end

  defp base(%{assigns: %{agent_card: %{base: base}} = assigns}),
    do: Map.put(base, :actor, assigns[:current_user])

  defp nobody, do: gettext("Nothing on this site can make a key.")

  @doc """
  Answers a decision card of this document as the person at the editor, `"agent_card_answer"`
  with `"card"`, `"answer"` (`approve` or `reject`) and, for a refusal, `"reason_kind"` and
  `"note"`.

  The card stays in its place with the answer's sentence instead of its buttons for
  `settle_ms/0`, then `settled/2` takes it away (the page sends itself `{:agent_card_settled,
  id}`), and the card, and the whole "Waiting for you" block when it was the last, fold away.
  """
  @spec answer_card(Phoenix.LiveView.Socket.t(), map()) :: Phoenix.LiveView.Socket.t()
  def answer_card(
        %{assigns: %{agent_card: %{base: _base}}} = socket,
        %{"card" => card_id, "answer" => answer} = params
      )
      when answer in ["approve", "reject"] do
    said =
      AgentConnect.answer(base(socket), %{
        card_id: card_id,
        answer: String.to_existing_atom(answer),
        reason_kind: params["reason_kind"],
        note: params["note"]
      })

    Process.send_after(self(), {:agent_card_settled, card_id}, @settle_ms)

    update_connect(socket, fn state ->
      %{
        state
        | settled: Map.put(state.settled, card_id, card_said(said)),
          noted: MapSet.delete(state.noted, card_id),
          picked: Map.delete(state.picked, card_id)
      }
    end)
  end

  def answer_card(socket, _params), do: socket

  @doc """
  Follows a refusal being written, `"agent_card_note"` with `"card"`, `"note"` and the picked
  `"reason_kind"`: its Reject waits for words, since a refusal tells the agent why, and the
  picked reason is kept, so the page draws it picked again however often it is drawn.
  """
  @spec note_card(Phoenix.LiveView.Socket.t(), map()) :: Phoenix.LiveView.Socket.t()
  def note_card(socket, %{"card" => card_id, "note" => note} = params)
      when is_binary(card_id) and is_binary(note) do
    noted? = String.trim(note) != ""

    update_connect(socket, fn %{noted: noted} = state ->
      %{
        state
        | noted: (noted? && MapSet.put(noted, card_id)) || MapSet.delete(noted, card_id),
          picked: picked(state, card_id, params["reason_kind"])
      }
    end)
  end

  def note_card(socket, _params), do: socket

  defp picked(%{picked: picked, reasons: reasons}, card_id, "" <> key) do
    case Enum.any?(reasons, &(&1.key == key)) do
      true -> Map.put(picked, card_id, key)
      false -> picked
    end
  end

  defp picked(%{picked: picked}, _card_id, _none), do: picked

  @doc "How long an answered card shows its answer before it folds away: 3 seconds."
  @spec settle_ms() :: pos_integer()
  def settle_ms, do: @settle_ms

  @doc """
  Takes an answered card away, `{:agent_card_settled, id}` from `answer_card/2`: it leaves the
  list and the cards are read again, so one whose answer failed and still waits comes back with
  its buttons.
  """
  @spec settled(Phoenix.LiveView.Socket.t(), String.t()) :: Phoenix.LiveView.Socket.t()
  def settled(%{assigns: %{agent_connect: %{settled: settled}}} = socket, card_id)
      when is_map_key(settled, card_id) do
    socket
    |> update_connect(fn state ->
      %{
        state
        | settled: Map.delete(state.settled, card_id),
          cards: Enum.reject(state.cards, &(&1.id == card_id))
      }
    end)
    |> read_cards(nil)
  end

  def settled(socket, _card_id), do: socket

  defp card_said({:ok, sentence}), do: %{tone: :ok, text: sentence}
  defp card_said({:error, sentence}), do: %{tone: :bad, text: sentence}
  defp card_said(nil), do: %{tone: :bad, text: nobody_answers()}

  defp nobody_answers, do: gettext("Nothing on this site answers decision cards.")

  @doc """
  Takes a broadcast on one of the guide's topics: on a `cards` topic the document's cards are read
  again (`"builder:agent:cards"`, which may say nothing changed), and while the dialog's test waits,
  one on a `connect` topic is asked of `"builder:agent:status"`. Any other is left alone.
  """
  @spec watched(Phoenix.LiveView.Socket.t(), Phoenix.Socket.Broadcast.t()) ::
          Phoenix.LiveView.Socket.t()
  def watched(%{assigns: %{agent_card: %{guide: %{watch: watch}}}} = socket, %{
        topic: topic,
        payload: payload
      }) do
    cond do
      topic in watch.cards -> read_cards(socket, payload)
      topic in watch.connect -> tested(socket, payload)
      true -> socket
    end
  end

  def watched(socket, _broadcast), do: socket

  defp tested(
         %{assigns: %{agent_connect: %{test: %{since: since, status: nil}} = state}} = socket,
         payload
       ) do
    key_id = state.key && state.key.id

    case AgentConnect.status(base(socket), %{since: since, key_id: key_id, message: payload}) do
      nil -> socket
      status -> connected(socket, status)
    end
  end

  defp tested(socket, _payload), do: socket

  # The dialog's test is over once its agent is seen: the connect topics are left at once.
  defp connected(socket, status) do
    socket
    |> stop_test()
    |> update_connect(&put_in(&1, [:test, :status], status))
  end

  # ONE OF THE PERSON'S AGENTS ON THE DOCUMENT is the test's answer too, whichever way it came in.
  defp present(
         %{assigns: %{agent_connect: %{test: %{status: %{state: :working}}}}} = socket,
         _editors
       ),
       do: socket

  defp present(%{assigns: %{agent_connect: %{test: %{}}} = assigns} = socket, editors) do
    me = actor_id(assigns)

    case Enum.find(Presence.agents(editors), &(&1[:person_id] == me)) do
      nil -> socket
      agent -> connected(socket, %{state: :working, name: agent.agent, at: DateTime.utc_now()})
    end
  end

  defp present(socket, _editors), do: socket

  defp follow_cards(socket, %{on?: true, guide: %{watch: %{cards: topics}}}) do
    case connected?(socket) do
      true -> socket |> subscribe(topics) |> read_cards(nil)
      false -> socket
    end
  end

  defp follow_cards(socket, _card), do: update_connect(socket, &%{&1 | cards: []})

  defp read_cards(%{assigns: %{agent_card: %{on?: true, base: _base}}} = socket, message) do
    case AgentConnect.cards(base(socket), message) do
      :unchanged ->
        socket

      {cards, reasons} ->
        update_connect(socket, &%{&1 | cards: kept_cards(&1, cards), reasons: reasons})
    end
  end

  defp read_cards(socket, _message), do: socket

  # An answered card keeps its place until it folds away (`settled/2`), whatever a read says; the
  # others take the read's, and a new one comes in after them.
  defp kept_cards(%{cards: old, settled: settled}, fresh) do
    by_id = Map.new(fresh, &{&1.id, &1})

    kept =
      for card <- old,
          is_map_key(by_id, card.id) or is_map_key(settled, card.id),
          do: Map.get(by_id, card.id, card)

    ids = MapSet.new(kept, & &1.id)
    kept ++ Enum.reject(fresh, &MapSet.member?(ids, &1.id))
  end

  defp connect_topics(%{assigns: %{agent_card: %{guide: %{watch: %{connect: topics}}}}}),
    do: topics

  defp connect_topics(_socket), do: []

  defp subscribe(socket, topics) do
    watching = socket.assigns[:agent_watch] || MapSet.new()

    case connected?(socket) do
      true ->
        topics
        |> Enum.reject(&MapSet.member?(watching, &1))
        |> Enum.each(&Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, &1))

        assign(socket, :agent_watch, MapSet.union(watching, MapSet.new(topics)))

      false ->
        socket
    end
  end

  defp stop_test(socket) do
    topics = connect_topics(socket)
    Enum.each(topics, &Phoenix.PubSub.unsubscribe(MishkaCmsCore.PubSub, &1))

    assign(
      socket,
      :agent_watch,
      MapSet.difference(socket.assigns[:agent_watch] || MapSet.new(), MapSet.new(topics))
    )
  end

  @doc "Whether `topic` is the switch's topic of the open document."
  @spec switch_topic?(Phoenix.LiveView.Socket.t(), String.t()) :: boolean()
  def switch_topic?(%{assigns: %{record: %{id: id}}}, topic), do: topic == AgentAccess.topic(id)
  def switch_topic?(_socket, _topic), do: false
end
