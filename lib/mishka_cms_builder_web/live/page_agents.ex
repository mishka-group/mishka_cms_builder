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

  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView, only: [connected?: 1, push_navigate: 2, put_flash: 3]

  alias MishkaCmsBuilder.{AgentAccess, EditorSession, Presence}
  alias MishkaCmsBuilder.EditorSession.Keeper
  alias MishkaCmsBuilder.States.EditorSessionState
  alias MishkaCmsBuilderWeb.Paths
  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Runtime.Authoring.{Drafts, Section}

  @connect_event "builder:agent:connect"
  @draft_events ["created", "updated"]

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
        true -> Presence.others(socket.assigns.presence_key, actor)
        false -> []
      end

    socket
    |> assign(:editors, editors)
    |> refresh_agents(editors)
  end

  @doc "The card's list of agents connected now, from everyone with the document open."
  @spec refresh_agents(Phoenix.LiveView.Socket.t(), [map()]) :: Phoenix.LiveView.Socket.t()
  def refresh_agents(%{assigns: %{agent_card: %{} = card}} = socket, editors),
    do: assign(socket, :agent_card, %{card | agents: Presence.agents(editors)})

  def refresh_agents(socket, _editors), do: socket

  @doc """
  The Assistant tab's card for the document: `nil` while the document is not made yet, else
  whether agents are on, who turned them on and when, the agents connected now and the
  `"builder:agent:connect"` entries.
  """
  @spec assign_card(Phoenix.LiveView.Socket.t(), AgentAccess.section(), map() | nil, map() | nil) ::
          Phoenix.LiveView.Socket.t()
  def assign_card(socket, _section, nil, _actor), do: assign(socket, :agent_card, nil)

  def assign_card(socket, section, record, actor) do
    access = AgentAccess.on(section, record.id, site(actor, record))

    card = %{
      on?: not is_nil(access),
      by: by(access, actor),
      at: access && access.inserted_at,
      agents: Presence.agents(socket.assigns[:editors] || []),
      entries: entries(section, record, actor, not is_nil(access))
    }

    assign(socket, :agent_card, card)
  end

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
    %{
      section: section_name(section),
      resource_id: record.id,
      site_id: record.site_id,
      actor: actor,
      on?: on?,
      entries: []
    }
    |> then(&Events.transform(@connect_event, &1))
    |> Map.get(:entries, [])
    |> Enum.flat_map(&entry/1)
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
      :ok -> assign_card(socket, section, record, actor)
      {:error, _reason} -> put_flash(socket, :error, refused())
    end
  end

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
      {^id, mine} when mine == assigns.editor.draft_id -> socket
      {^id, _other} -> elsewhere(socket, Keeper.fetch(assigns.editor.token), draft)
      _other_document -> socket
    end
  end

  def draft_changed(socket, _draft), do: socket

  defp elsewhere(socket, {:ok, %{draft_id: id}}, %{id: id}), do: socket

  defp elsewhere(socket, _session, draft) do
    line = %{draft_id: draft.id, label: Drafts.display_label(Map.get(draft, :label))}
    assign(socket, :elsewhere, line)
  end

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

  @doc "Whether `topic` is the switch's topic of the open document."
  @spec switch_topic?(Phoenix.LiveView.Socket.t(), String.t()) :: boolean()
  def switch_topic?(%{assigns: %{record: %{id: id}}}, topic), do: topic == AgentAccess.topic(id)
  def switch_topic?(_socket, _topic), do: false
end
