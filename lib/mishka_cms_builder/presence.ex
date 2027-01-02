# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Presence do
  @moduledoc """
  Who else is in this editing session — real `Phoenix.Presence` on the session's own PubSub topic.

  The prototype drew three hardcoded avatars (JD, AB, CD). That is worse than showing none: it tells
  an author their colleagues are watching when nobody is, and it hides the one case that actually
  matters — two people editing the same page, where the editor is last-write-wins at the op level.

  Tracking costs nothing here because the topic already exists: both LiveViews of a session are
  subscribed to it for document updates, so presence rides along.

  ## The record, beside the session

  Everyone with one document open also meets on the record's own key (`record/2`), whichever
  session each one has, so two people who opened the same page apart see each other.

  ## Agents

  An agent working on the document through `MishkaCmsBuilder.AgentDocument` is an entry here too,
  tracked by `MishkaCmsBuilder.AgentPresence` while it keeps calling (`agent_entry/2`). Its entry
  carries `agent: name` and `person_id`, the person it works as, and is named "Claude Code, as Sam":
  an agent's id is its own, so the person it works as sees it as well.
  """
  use Phoenix.Presence,
    otp_app: :mishka_cms_builder,
    pubsub_server: MishkaCmsCore.PubSub

  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsCore.Accounts.Helper
  alias MishkaCmsCore.Accounts.User
  alias MishkaCmsBuilder.EditorSession

  require Ash.Query

  @doc """
  Announces a user as editing `token`. Safe to call with no user — an anonymous mount tracks nothing.

  The entry carries the user's id, initials and whether it is a master, never its email, and the page
  it stands for (`page`, the caller's pid), which `open?/1` asks.
  """
  @spec join(String.t(), map() | nil) :: {:ok, binary()} | {:error, term()} | :ignore
  def join(_token, nil), do: :ignore

  def join(token, user) do
    track(self(), EditorSession.topic(token), user.id, %{
      id: user.id,
      master?: Helper.master_user?(user),
      initials: initials(user),
      page: self(),
      at: System.system_time(:second)
    })
  end

  @doc """
  Whether a page has the session `token` open now, the caller's own left out.

  A page that has just closed can still be listed for a moment, so each one of this node is asked whether
  it is alive: a refresh is not taken for a second tab. One of another node counts while it is listed.
  """
  @spec open?(String.t()) :: boolean()
  def open?(token) do
    token
    |> EditorSession.topic()
    |> list()
    |> Enum.flat_map(fn {_id, %{metas: metas}} -> Enum.map(metas, & &1[:page]) end)
    |> Enum.any?(&(is_pid(&1) and &1 != self() and here?(&1)))
  end

  defp here?(page) when node(page) == node(), do: Process.alive?(page)
  defp here?(_page_of_another_node), do: true

  @doc """
  The key everyone with one document open meets on, whichever session each one has: the section
  as the editing session spells it (`"page"`, `"error_page"`) and the record's id. Used where a
  session token is, by `join/2`, `others/2` and `editors/1`.
  """
  @spec record(String.t() | atom(), String.t()) :: String.t()
  def record(section, resource_id),
    do: "#{MishkaCmsCore.Runtime.Authoring.Section.to_underscored(section)}:#{resource_id}"

  @doc """
  The presence entry of the agent `name` working as `actor` through the MCP `via`: its own id,
  the agent's initials and name, the person it works as, the MCP's key (`nil` for none) and its
  last change, `last: %{label, entry, at}` (`nil` until `MishkaCmsBuilder.AgentPresence.did/6`).

  `client` is what the hub says of the client beside its name
  (`MishkaCmsBuilder.Resources.Actions.AgentDocument.client/1`):
  `app`, the app the agent said it is ("Claude Code", shown before the key's name), and
  `client_id`, the key or sign-in it came with, by which `MishkaCmsBuilder.AgentPresence.forget_client/1`
  takes it away at once. `busy_at` is the time of its last call, read or change.
  """
  @spec agent_entry(String.t(), map(), String.t() | nil, map()) :: map()
  def agent_entry(name, actor, via \\ nil, client \\ %{}) do
    %{
      id: "agent:#{actor.id}:#{name}",
      agent: name,
      app: client[:app],
      client_id: client[:client_id],
      via: via,
      last: nil,
      busy_at: DateTime.utc_now(),
      person_id: actor.id,
      master?: Helper.master_user?(actor),
      initials: agent_initials(name),
      at: System.system_time(:second)
    }
  end

  @doc "Tracks an agent's entry (`agent_entry/3`) on `key` for `pid`, the process that keeps it."
  @spec track_agent(pid(), String.t(), map()) :: {:ok, binary()} | {:error, term()}
  def track_agent(pid, key, entry), do: track(pid, EditorSession.topic(key), entry.id, entry)

  @doc "Puts `entry` in place of the agent's entry `pid` tracks on `key`, as `track_agent/3` made it."
  @spec update_agent(pid(), String.t(), map()) :: {:ok, binary()} | {:error, term()}
  def update_agent(pid, key, entry), do: update(pid, EditorSession.topic(key), entry.id, entry)

  @doc """
  Says which part of the document the person behind `pid` has selected, by the name a reader
  calls it (`"Heading"`, `"Hero"`), or `nil` for none: kept on their entry as `on`, so the others
  see it in the editor's activity line. The caller sends it only when it changed.
  """
  @spec on_node(pid(), String.t(), map() | nil, String.t() | nil) :: :ok
  def on_node(pid, key, %{id: id}, label) do
    update(pid, EditorSession.topic(key), id, &Map.put(&1, :on, label))
    :ok
  end

  def on_node(_pid, _key, _user, _label), do: :ok

  @doc "Takes an entry `pid` tracks off `key`."
  @spec leave(pid(), String.t(), String.t()) :: :ok
  def leave(pid, key, id), do: untrack(pid, EditorSession.topic(key), id)

  @doc "The agents among `editors` (`others/2`): the entries an agent's calls keep."
  @spec agents([map()]) :: [map()]
  def agents(editors), do: Enum.filter(editors, &is_binary(&1[:agent]))

  @doc "The people among `editors`, without the agents."
  @spec people([map()]) :: [map()]
  def people(editors), do: Enum.reject(editors, &is_binary(&1[:agent]))

  @doc "Everyone currently in the session, one entry per person however many tabs they have open."
  @spec editors(String.t()) :: [map()]
  def editors(token) do
    token
    |> EditorSession.topic()
    |> list()
    |> Enum.map(fn {_id, %{metas: [meta | _rest]}} -> meta end)
    |> Enum.sort_by(& &1.at)
  end

  @doc """
  Everyone except `user` — the avatars worth showing, since your own presence is not news.

  A master's avatar reads the first letter of `MishkaCmsCore.Accounts.Helper.label(:master)`, "M",
  unless `user` is a master too.

  Each entry also carries `:name`, who it is as `user` may call them — the same answer a review note's
  byline gives (`name/2`): the address of somebody `user` may see, "Master" for a master a site user
  may not. Two people with one set of initials are told apart by it. It is read from the accounts,
  in one read for the whole session, because the entry itself carries no address.

  An agent is named "Claude Code, as Sam" only when `user` may see Sam's account (`shown?: true`).
  Otherwise, the agent of another site's person or of a master seen by a site user, it is "Agent,
  as Master" with no MCP (`via: nil`): its key's name and its MCP are that person's.

  `known` is what this call answered last time for the same `user`: an entry it already named
  keeps its name, so a presence update that only says what someone is doing reads no account.
  """
  @spec others(String.t(), map() | nil, [map()]) :: [map()]
  def others(token, user, known \\ [])
  def others(token, nil, known), do: token |> editors() |> named(nil, known)

  def others(token, user, known) do
    token
    |> editors()
    |> Enum.reject(&(&1.id == user.id))
    |> named(user, known)
  end

  @named [:name, :shown?, :initials, :agent]

  defp named([], _viewer, _known), do: []

  defp named(editors, viewer, known) do
    kept = Map.new(known, &{&1.id, Map.take(&1, @named)})

    accounts =
      editors
      |> Enum.reject(&Map.has_key?(kept, &1.id))
      |> Enum.map(&person_id/1)
      |> Enum.uniq()
      |> accounts()

    Enum.map(editors, &named_one(&1, Map.get(kept, &1.id), accounts, viewer))
  end

  defp named_one(editor, %{shown?: _shown?} = kept, _accounts, _viewer),
    do: editor |> Map.merge(kept) |> hidden()

  defp named_one(editor, _new, accounts, viewer) do
    person = Map.get(accounts, person_id(editor))

    seen =
      editor
      |> Map.put(:shown?, shown?(editor, person, viewer))
      |> seen_by(viewer)
      |> hidden()

    Map.put(seen, :name, name_of(seen, person, viewer))
  end

  defp person_id(%{person_id: id}), do: id
  defp person_id(%{id: id}), do: id

  defp shown?(%{agent: agent}, person, viewer) when is_binary(agent),
    do: not is_nil(Helper.visible_to(person, viewer))

  defp shown?(_person, _account, _viewer), do: true

  defp hidden(%{agent: agent, shown?: false} = editor) when is_binary(agent),
    do:
      Map.merge(editor, %{
        agent: gettext("Agent"),
        via: nil,
        app: nil,
        client_id: nil,
        initials: agent_initials(gettext("Agent"))
      })

  defp hidden(editor), do: editor

  defp name_of(%{agent: agent, master?: master?}, person, viewer) when is_binary(agent),
    do: gettext("{$agent}, as {$person}", agent: agent, person: who(person, master?, viewer))

  defp name_of(editor, person, viewer), do: who(person, editor.master?, viewer)

  defp accounts([]), do: %{}

  defp accounts(ids) do
    User
    |> Ash.Query.filter(id in ^ids)
    |> Ash.Query.select([:id, :email, :site_id])
    |> Ash.read(authorize?: false)
    |> case do
      {:ok, users} -> Map.new(users, &{&1.id, &1})
      {:error, _reason} -> %{}
    end
  end

  defp seen_by(%{agent: agent} = editor, _viewer) when is_binary(agent), do: editor

  defp seen_by(%{master?: true} = editor, viewer) do
    case Helper.master_user?(viewer) do
      true -> editor
      false -> %{editor | initials: String.first(Helper.label(:master))}
    end
  end

  defp seen_by(editor, _viewer), do: editor

  @doc """
  Who `user` is to `viewer`: their address when `viewer` may see it, "Master" for a master when not,
  "Unknown" for anyone else — what `MishkaCmsBuilderWeb.Templates.ReviewComments` writes on a note by
  them, so a person's avatar and their notes are named alike.
  """
  @spec name(map() | nil, map() | nil) :: String.t()
  def name(user, viewer), do: who(user, Helper.master_user?(user), viewer)

  defp who(user, master?, viewer),
    do: Helper.who(Helper.visible_to(user, viewer), master?, :unknown)

  @doc ~S"""
  Two letters for an avatar chip, from the local part of an email: `"ada.love@x.com"` gives `"AL"`.

  An address is an `Ash.CiString`, not a binary, so it is stringified rather than guarded on —
  guarding on `is_binary/1` silently produced "?" for every real user.
  """
  @spec initials(map()) :: String.t()
  def initials(%{email: email}) when not is_nil(email) do
    email
    |> to_string()
    |> String.split("@")
    |> hd()
    |> String.split(~r/[._\-+]/, trim: true)
    |> Enum.map(&String.first/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.take(2)
    |> Enum.map_join(&String.upcase/1)
    |> fallback()
  end

  def initials(_user), do: "?"

  defp agent_initials(name) do
    name
    |> String.split(~r/[\s._\-]+/u, trim: true)
    |> Enum.map(&String.first/1)
    |> Enum.take(2)
    |> Enum.map_join(&String.upcase/1)
    |> fallback()
  end

  defp fallback(""), do: "?"
  defp fallback(initials), do: initials

  @doc """
  A short byline for the person at the keyboard: their name, else the local part of their address,
  `"Someone"` with neither. Not for another person's account: `name/2` asks what the viewer may read.
  """
  @spec display_name(map() | nil) :: String.t()
  def display_name(%{name: name} = user) when is_binary(name) do
    case String.trim(name) do
      "" -> address_name(user)
      trimmed -> trimmed
    end
  end

  def display_name(user), do: address_name(user)

  defp address_name(%{email: email}) when not is_nil(email),
    do: email |> to_string() |> String.split("@") |> hd() |> named()

  defp address_name(_user), do: gettext("Someone")

  defp named(""), do: gettext("Someone")
  defp named(name), do: name
end
