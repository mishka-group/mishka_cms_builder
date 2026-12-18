# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindHold do
  @moduledoc """
  Who has a `:single` kind's draft open, and how it moves from one person to another
  (`MishkaCmsBuilder.Hold`): the avatar by the saved words, the drawer it opens ("Who has this
  draft open") and the two questions a move asks.

    * **The avatar** (`who/1`) shows whoever else has the draft open; a press opens the drawer.
    * **The drawer** (`drawer/1`) lists who is here now, who edits and who watches, each since
      when, and says how one person edits at a time. The person editing hands the draft to one of
      the others ("Hand the draft to …"); a person watching asks to take it over.
    * **Handing it over** asks the other person (`hand/2`, `MishkaCmsBuilder.Hold.offer/4`): their
      page shows "… hands you the draft" with Take it and No thanks. Taken, the draft moves to
      them; refused, the one who offered hears so and keeps it.
    * **Asking to take over** (`ask/1`) asks the person editing: their page shows "… asks to take
      over" with Keep editing, and the draft moves to the one who asked after `answer_ms/0`
      (30 seconds) unless they press it.

  The draft moves as it does to an admin's own newer page: the last change is written, the hold
  let go without a word, and the new page claims it, which everyone hears
  (`MishkaCmsBuilderWeb.Live.KindHost`). Closing the builder, or the kind's `hold_idle` without a
  change (10 minutes by default), frees the draft for the next person.

  The functions here change the page's `hold` and say what happened; the messages between the
  pages are `MishkaCmsBuilderWeb.Live.KindHost`'s, which hands the record over.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.Hold
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsBuilderWeb.Live.Shell
  alias MishkaCmsCore.Localized

  @doc """
  How long the person editing has to say no when someone asks to take over, in milliseconds:
  `config :mishka_cms_builder, :hold_answer_ms`, 30 seconds unless set.
  """
  @spec answer_ms() :: non_neg_integer()
  def answer_ms, do: Application.get_env(:mishka_cms_builder, :hold_answer_ms, :timer.seconds(30))

  @doc """
  A page's `hold` as it opens: watching since now, with no question asked of it, by it or offered
  to it. A claim sets `since` again to when the draft became this page's.
  """
  @spec fresh() :: map()
  def fresh, do: %{since: System.system_time(:second), asked: nil, asking: nil, offer: nil}

  ## The moves

  @doc """
  A watching page asks the person who holds the draft to let it go. Nothing happens when nobody
  holds it, or when it is the admin's own other page (its "Edit here" takes it back).
  """
  @spec ask(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def ask(%{assigns: %{hold: %{mine?: false}, session: session}} = socket) do
    me = me(socket)

    case Hold.holder(session.section, session.resource_id) do
      {pid, %{actor_id: holder}} when holder != me ->
        send(pid, {:kind_hold_asked, self(), me})

        socket
        |> hold(asking: holder)
        |> said(
          gettext("Asked. The draft moves to you in {$seconds} seconds unless {$name} says no.",
            seconds: seconds(),
            name: name(socket, holder)
          )
        )

      _nobody_or_mine ->
        socket
    end
  end

  def ask(socket), do: socket

  @doc """
  The page holding the draft hears `from` (the page of `actor_id`) ask for it: it shows the
  question and waits `answer_ms/0` for a no. A page that no longer holds it, or that is already
  asked, says no at once.
  """
  @spec asked(Phoenix.LiveView.Socket.t(), pid(), String.t() | nil) ::
          Phoenix.LiveView.Socket.t()
  def asked(%{assigns: %{hold: %{mine?: true, asked: nil}}} = socket, from, actor_id) do
    ref = make_ref()
    Process.send_after(self(), {:kind_hold_answer_due, ref}, answer_ms())
    hold(socket, asked: %{from: from, actor_id: actor_id, ref: ref})
  end

  def asked(socket, from, _actor_id) do
    send(from, {:kind_hold_kept, me(socket)})
    socket
  end

  @doc "The person editing says no to the one who asked: they keep the draft."
  @spec keep(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def keep(%{assigns: %{hold: %{asked: %{from: from}}}} = socket) do
    send(from, {:kind_hold_kept, me(socket)})
    hold(socket, asked: nil)
  end

  def keep(socket), do: socket

  @doc "The page that asked hears the person editing (`actor_id`) keep the draft."
  @spec kept(Phoenix.LiveView.Socket.t(), String.t() | nil) :: Phoenix.LiveView.Socket.t()
  def kept(socket, actor_id) do
    socket
    |> hold(asking: nil)
    |> said(gettext("{$name} keeps editing the draft.", name: name(socket, actor_id)))
  end

  @doc """
  The page holding the draft offers it to the person `to` (an actor id) among the others here.
  """
  @spec hand(Phoenix.LiveView.Socket.t(), String.t()) :: Phoenix.LiveView.Socket.t()
  def hand(%{assigns: %{hold: %{mine?: true}, session: session}} = socket, to) do
    Hold.offer(session.section, session.resource_id, to, me(socket))

    socket
    |> assign(:who_open?, false)
    |> said(
      gettext("{$name} was asked. The draft moves when they accept.", name: name(socket, to))
    )
  end

  def hand(socket, _to), do: socket

  @doc "A page hears an offer: a watching page of the person it names keeps it to ask them."
  @spec offered(Phoenix.LiveView.Socket.t(), map()) :: Phoenix.LiveView.Socket.t()
  def offered(%{assigns: %{hold: %{mine?: false}}} = socket, %{to: to} = offer) do
    case me(socket) do
      ^to -> hold(socket, offer: offer)
      _other -> socket
    end
  end

  def offered(socket, _offer), do: socket

  @doc """
  The person offered the draft takes it: the page that offered it hands it over
  (`{:kind_hold_take, page, actor_id}`).
  """
  @spec take(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def take(%{assigns: %{hold: %{offer: %{from: from}}}} = socket) do
    send(from, {:kind_hold_take, self(), me(socket)})
    hold(socket, offer: nil)
  end

  def take(socket), do: socket

  @doc "The person offered the draft says no; the one who offered it hears so."
  @spec refuse(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def refuse(%{assigns: %{hold: %{offer: %{from: from}}}} = socket) do
    send(from, {:kind_hold_refused, me(socket)})
    hold(socket, offer: nil)
  end

  def refuse(socket), do: socket

  @doc "The page that offered the draft hears `actor_id` say no: it keeps the draft."
  @spec refused(Phoenix.LiveView.Socket.t(), String.t() | nil) :: Phoenix.LiveView.Socket.t()
  def refused(socket, actor_id),
    do:
      said(socket, gettext("{$name} said no. You keep the draft.", name: name(socket, actor_id)))

  @doc "What a page that let the draft go says: who has it now."
  @spec moved(Phoenix.LiveView.Socket.t(), String.t() | nil) :: Phoenix.LiveView.Socket.t()
  def moved(socket, nil), do: socket

  def moved(socket, actor_id),
    do: said(socket, gettext("The draft moved to {$name}.", name: name(socket, actor_id)))

  defp hold(socket, changes),
    do: Phoenix.Component.update(socket, :hold, &Map.merge(&1, Map.new(changes)))

  defp said(socket, message) do
    socket
    |> Phoenix.LiveView.put_flash(:info, message)
    |> assign(toast_undo: nil, toast_action: nil)
  end

  defp me(%{assigns: assigns}), do: get_in(assigns, [:current_user, Access.key(:id)])

  # The name of `actor_id` among the others with the draft open, as their avatar shows it.
  defp name(%{assigns: assigns}, actor_id) do
    case Enum.find(Map.get(assigns, :editors, []), &(&1.id == actor_id)) do
      %{name: name} -> name
      nil -> gettext("Someone")
    end
  end

  defp seconds, do: div(answer_ms(), 1000)

  ## The page

  attr(:hold, :map, required: true, doc: "the host's `hold`")
  attr(:editors, :list, default: [], doc: "everybody else with the record open")

  @doc """
  The avatar by the saved words of a `:single` kind: the first other person with the draft open,
  how many more, and what they do. A press opens the drawer. Not drawn while nobody else is here.
  """
  def who(assigns) do
    ~H"""
    <button
      :if={@hold.single? and @editors != []}
      type="button"
      id="pb-kind-who"
      phx-click="hold_who"
      title={who_title(@hold, @editors)}
      aria-label={who_title(@hold, @editors)}
      class="inline-flex h-5 flex-none items-center gap-1 rounded-full bg-(--pb-focus-soft) pl-0.5 pr-2 text-[10.5px] font-bold text-(--pb-focus) hover:bg-(--pb-hover) focus-visible:outline-2 focus-visible:outline-(--pb-focus)"
    >
      <span class="grid size-4 place-items-center rounded-full bg-(--pb-focus) font-['Space_Grotesk'] text-[8.5px] text-(--pb-on-signal)">
        {hd(@editors).initials}
      </span>
      <span :if={length(@editors) > 1}>+{length(@editors) - 1}</span>
    </button>
    """
  end

  defp who_title(%{mine?: true}, [one]),
    do: gettext("{$name} is viewing this draft", name: one.name)

  defp who_title(hold, [one]) do
    case holds?(hold, one) do
      true -> gettext("{$name} is editing this draft", name: one.name)
      false -> gettext("{$name} is viewing this draft", name: one.name)
    end
  end

  defp who_title(_hold, editors),
    do: gettext("{$count} others have this draft open", count: length(editors))

  attr(:hold, :map, required: true)
  attr(:editors, :list, default: [])

  @doc """
  The question a move asks, over the canvas: to the person editing, "… asks to take over" with
  Keep editing; to a person offered the draft, "… hands you the draft" with Take it and No thanks.
  """
  def question(assigns) do
    ~H"""
    <div
      :if={@hold[:asked] || @hold[:offer]}
      id="pb-kind-hold-question"
      role="alertdialog"
      aria-live="assertive"
      class="fixed left-1/2 top-[64px] z-[85] flex w-[min(460px,calc(100vw-24px))] -translate-x-1/2 items-center gap-3 rounded-[12px] border border-(--pb-border-strong) bg-(--pb-float) px-3.5 py-3 shadow-[0_18px_50px_rgba(20,18,26,.22)]"
    >
      <Panels.icon name={:people} size={16} class="flex-none text-(--pb-focus)" />
      <p :if={@hold[:asked]} class="min-w-0 flex-1 text-[12.5px] font-semibold text-(--pb-text)">
        {gettext(
          "{$name} asks to take over. The draft moves to them in {$seconds} seconds unless you keep it.",
          name: editor_name(@editors, @hold.asked.actor_id),
          seconds: seconds()
        )}
      </p>
      <button
        :if={@hold[:asked]}
        type="button"
        id="pb-kind-hold-keep"
        phx-click="hold_keep"
        class={primary()}
      >
        {gettext("Keep editing")}
      </button>
      <p :if={@hold[:offer]} class="min-w-0 flex-1 text-[12.5px] font-semibold text-(--pb-text)">
        {gettext("{$name} hands you the draft.",
          name: editor_name(@editors, @hold.offer.from_id)
        )}
      </p>
      <button
        :if={@hold[:offer]}
        type="button"
        id="pb-kind-hold-refuse"
        phx-click="hold_refuse"
        class={secondary()}
      >
        {gettext("No thanks")}
      </button>
      <button
        :if={@hold[:offer]}
        type="button"
        id="pb-kind-hold-take"
        phx-click="hold_take"
        class={primary()}
      >
        {gettext("Take it")}
      </button>
    </div>
    """
  end

  attr(:open?, :boolean, required: true)
  attr(:hold, :map, required: true)
  attr(:editors, :list, default: [])
  attr(:title, :string, default: nil, doc: "the draft's name, under the drawer's title")
  attr(:current_user, :map, default: nil)
  attr(:idle_minutes, :integer, default: 10, doc: "the kind's `hold_idle`, in minutes")

  @doc """
  "Who has this draft open": who is here now, who edits, since when, how one person edits at a
  time and how the draft moves; with "Hand the draft to …" for each other person on the page that
  holds it, and "Ask to take over" on a page that watches someone else.
  """
  def drawer(assigns) do
    ~H"""
    <div
      :if={@open? and @hold.single?}
      id="pb-kind-who-drawer"
      data-pb-modal
      class="fixed inset-0 z-[80] flex justify-end bg-(--pb-scrim)/30"
      phx-mounted={Panels.overlay_in("#pb-kind-who-drawer > section")}
      phx-remove={Panels.overlay_out("#pb-kind-who-drawer > section")}
      phx-window-keydown="hold_who_close"
      phx-key="Escape"
    >
      <section
        phx-click-away="hold_who_close"
        aria-labelledby="pb-kind-who-title"
        class={[
          "flex h-full w-[440px] max-w-[94vw] flex-col border-l border-(--pb-border-strong) bg-(--pb-float) shadow-[-18px_0_50px_rgba(20,18,26,.18)]",
          Shell.full_bleed(:box)
        ]}
      >
        <header class="flex flex-none items-start gap-3 border-b border-(--pb-divider) px-[18px] py-4">
          <div class="min-w-0 flex-1">
            <h2
              id="pb-kind-who-title"
              class="font-['Space_Grotesk'] text-[14px] font-bold text-(--pb-ink)"
            >
              {gettext("Who has this draft open")}
            </h2>
            <p :if={@title} class="mt-0.5 truncate text-[12px] text-(--pb-text-muted)">{@title}</p>
          </div>
          <button
            type="button"
            id="pb-kind-who-close"
            phx-click="hold_who_close"
            title={gettext("Close")}
            aria-label={gettext("Close")}
            class="grid size-[30px] flex-none place-items-center rounded-[9px] text-(--pb-text-muted) hover:bg-(--pb-hover) hover:text-(--pb-text) focus-visible:outline-2 focus-visible:outline-(--pb-focus)"
          >
            <Panels.icon name={:close} size={18} />
          </button>
        </header>
        <div class="flex min-h-0 flex-1 flex-col gap-4 overflow-y-auto px-[18px] py-4">
          <span
            id="pb-kind-who-state"
            class="w-fit rounded-full bg-(--pb-focus-soft) px-2.5 py-0.5 text-[11px] font-bold text-(--pb-focus)"
          >
            {(@hold.mine? && gettext("You are editing")) || gettext("You are watching")}
          </span>
          <section>
            <h3 class="mb-2 text-[11px] font-bold text-(--pb-text-muted)">{gettext("Here now")}</h3>
            <ul id="pb-kind-who-here" class="flex flex-col divide-y divide-(--pb-divider)">
              <li id="pb-kind-who-me" class="flex items-center gap-2 py-2 text-[12.5px]">
                <span class="flex-1 font-semibold text-(--pb-text)">{gettext("You")}</span>
                <span class="text-(--pb-text-muted)">{own_line(@hold)}</span>
              </li>
              <li
                :for={editor <- @editors}
                id={"pb-kind-who-#{editor.id}"}
                class="flex items-center gap-2 py-2 text-[12.5px]"
              >
                <span class="min-w-0 flex-1 truncate font-semibold text-(--pb-text)">
                  {editor.name}
                </span>
                <span class="text-(--pb-text-muted)">{their_line(@hold, editor)}</span>
                <button
                  :if={@hold.mine?}
                  type="button"
                  id={"pb-kind-hand-#{editor.id}"}
                  phx-click="hold_hand"
                  phx-value-id={editor.id}
                  class={primary()}
                >
                  {gettext("Hand the draft to {$name}", name: editor.name)}
                </button>
              </li>
            </ul>
          </section>
          <section class="text-[12.5px] leading-relaxed text-(--pb-text)">
            <h3 class="mb-1 text-[11px] font-bold text-(--pb-text-muted)">
              {gettext("One person edits at a time")}
            </h3>
            <p>
              {gettext(
                "The first person who opens the builder holds the draft. Everyone else sees the canvas without the controls that change it, and each change shows for them as it is saved."
              )}
            </p>
          </section>
          <section class="text-[12.5px] leading-relaxed text-(--pb-text)">
            <h3 class="mb-1 text-[11px] font-bold text-(--pb-text-muted)">
              {gettext("Taking over")}
            </h3>
            <p>
              {gettext(
                "A viewer can ask to take over. The editor sees the request and has {$seconds} seconds to say no. After that the draft moves to the person who asked. The draft is saved after each change, so nothing is lost when it moves.",
                seconds: seconds()
              )}
            </p>
          </section>
          <p class="text-[11.5px] text-(--pb-text-muted)">
            {gettext(
              ".input {$count :number}\n.match $count\none {{Closing the builder, or {$count} minute without a change, frees the draft for the next person.}}\n* {{Closing the builder, or {$count} minutes without a change, frees the draft for the next person.}}",
              count: @idle_minutes
            )}
          </p>
        </div>
        <footer class="flex flex-none items-center justify-end gap-2 border-t border-(--pb-divider) px-[18px] py-3">
          <button type="button" phx-click="hold_who_close" class={secondary()}>
            {gettext("Close")}
          </button>
          <button
            :if={asks?(@hold, @current_user)}
            type="button"
            id="pb-kind-ask"
            phx-click="hold_ask"
            disabled={@hold[:asking] != nil}
            class={primary()}
          >
            {(@hold[:asking] && gettext("Asked")) || gettext("Ask to take over")}
          </button>
        </footer>
      </section>
    </div>
    """
  end

  # A watching page asks the one who edits; nobody editing, or its own other page, it does not.
  defp asks?(%{mine?: false, holder: %{actor_id: id}}, %{id: id}), do: false
  defp asks?(%{mine?: false, holder: %{}}, _user), do: true
  defp asks?(_hold, _user), do: false

  defp own_line(%{mine?: true} = hold),
    do: gettext("editing since {$time}", time: at(hold[:since]))

  defp own_line(hold), do: gettext("viewing since {$time}", time: at(hold[:since]))

  defp their_line(hold, editor) do
    case holds?(hold, editor) do
      true -> gettext("editing since {$time}", time: at(hold.holder[:since] || editor.at))
      false -> gettext("viewing since {$time}", time: at(editor.at))
    end
  end

  defp holds?(%{holder: %{actor_id: id}}, %{id: id}), do: true
  defp holds?(_hold, _editor), do: false

  defp editor_name(editors, actor_id) do
    case Enum.find(editors, &(&1.id == actor_id)) do
      %{name: name} -> name
      nil -> gettext("Someone")
    end
  end

  defp at(seconds) when is_integer(seconds),
    do: seconds |> DateTime.from_unix!() |> Localized.time(:Hm)

  defp at(_seconds), do: "—"

  defp primary,
    do:
      "inline-flex h-8 flex-none items-center gap-1.5 rounded-[9px] bg-(--pb-focus) px-3 text-[12px] font-semibold text-(--pb-on-signal) hover:bg-(--pb-focus-strong) disabled:opacity-60"

  defp secondary,
    do:
      "inline-flex h-8 flex-none items-center rounded-[9px] border border-(--pb-border-strong) bg-(--pb-float) px-3 text-[12px] font-semibold text-(--pb-text) hover:bg-(--pb-hover)"
end
