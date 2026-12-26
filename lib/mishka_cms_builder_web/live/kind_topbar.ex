# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindTopbar do
  @moduledoc """
  The top bar of an editor kind's page (`MishkaCmsBuilderWeb.Live.KindChrome`), built from the
  `MishkaCmsBuilderWeb.Live.Shell` parts the page editor's bar takes too, every control 32px:

    * the back link, then `Shell.title_block/1`: line 1 is the last crumb as a muted link
      ("Workflows ›", the whole path on hover), the title (a press runs the kind's
      `place: :title` action, such as Rename) and the `chips` `load/1` answers (the project, the
      site); line 2 is the saved dot and words, the version pill (a press opens Drafts and
      versions), the kind's `place: :status` actions as chips tinted by their `tone`, the one
      count of what to fix (a press opens the rail's Audit) and, for a `:single` kind, the
      watching line and the avatar of whoever else has the draft open
      (`MishkaCmsBuilderWeb.Live.KindHold.who/1`).
    * the ••• menu, which opens with the kind's `place: :more` actions | the views
      (`Shell.segment/1`) | the preview (`Info.preview?/1`), History and the kind's `place: :bar`
      actions (`Shell.bar_button/1`) | the publish button and its menu (`Info.stage?/1`,
      `Shell.stage/1`), then everyone with the record open.

  The page hands it what the host keeps; the bar reads nothing else. `stage` is the host's
  `%{label, pill, locked, state}` (`MishkaCmsBuilderWeb.Live.KindPublish.stage/2`), `nil` for a kind with
  no stage, or `:read` to read the kind's `stage` section here.

  The time of the last save is in the reader's own clock, or in the site's where the kind's `load/1`
  names it with `zone` (`MishkaCmsBuilderWeb.Live.KindParts.clock/2`).

  The ••• menu holds the kind's `place: :more` actions (their icon and label), the status chips
  again for a narrow bar, which hides them, then the steps of this session, the sheet, the palette
  and the views. An action whose `shown` does not answer `true` with the editor's ctx is drawn
  nowhere (`KindHost.hidden_actions/2`). The sheet's drafts tab is the one whose
  descriptor says `drafts: true`, else the first a plugin adds after History.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.AuditFinding
  alias MishkaCmsBuilderWeb.Live.KindHold
  alias MishkaCmsBuilderWeb.Live.KindHost
  alias MishkaCmsBuilderWeb.Live.KindParts
  alias MishkaCmsBuilderWeb.Live.KindPublish
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsBuilderWeb.Live.Shell
  alias MishkaCmsCore.Builder.Kind.Info
  alias MishkaCmsCore.Localized
  alias Phoenix.LiveView.JS

  attr(:kind_host, :map,
    required: true,
    doc: "the host's `@kind_host`: `kind`, `loaded`, `views`, `topbar`, `sheet_tabs`"
  )

  attr(:session, :map, required: true, doc: "the `MishkaCmsBuilder.DocumentSession` state")
  attr(:hold, :map, required: true, doc: "`%{single?, mine?, holder}`, who holds the record")
  attr(:editors, :list, default: [], doc: "everybody else with the record open")

  attr(:agent_working, :map,
    default: %{},
    doc: "the agents changing the record now (`MishkaCmsBuilderWeb.Live.PageAgents`)"
  )

  attr(:current_user, :map, default: nil)
  attr(:findings, :list, default: [], doc: "the Audit's findings; the `:error` ones are counted")
  attr(:keeping?, :boolean, default: false, doc: "a save is running")
  attr(:save_error, :string, default: nil, doc: "why the last save failed")
  attr(:preview, :any, default: nil, doc: "the running preview; the Preview button is pressed")
  attr(:overlay, :map, default: %{}, doc: "the kind's live state, for a `{m, f}` label")

  attr(:stage, :any,
    default: :read,
    doc:
      "`%{label, pill, state}`, `nil` for no stage button, or `:read` to read the kind's `stage`"
  )

  attr(:may_publish?, :boolean, default: true, doc: "whether this person may publish")

  attr(:refusal, :string,
    default: nil,
    doc: "why this page may not publish now; Publish is off and says it while one is given"
  )

  attr(:code_dirty?, :boolean, default: false, doc: "the Code view holds text not applied")

  @doc "The whole top bar."
  def bar(assigns) do
    %{kind_host: %{topbar: every, loaded: loaded}} = assigns
    ctx = KindHost.action_ctx(assigns)
    hidden = KindHost.hidden_actions(every, ctx)
    topbar = Enum.reject(every, &(&1.key in hidden))

    {whose, at} = assigns.session |> saved_at() |> KindParts.clock(loaded[:zone])

    assigns =
      assign(assigns,
        saved_iso: if(at && whose == :reader, do: DateTime.to_iso8601(at)),
        saved_utc: at && Localized.time(at, :Hm),
        saved_line: saved_line(assigns.session, at, assigns.keeping?, assigns.save_error),
        errors: Enum.count(assigns.findings, &AuditFinding.stops?/1),
        warnings:
          Enum.count(assigns.findings, &(&1[:level] == :warning and not AuditFinding.stops?(&1))),
        stage_words: stage_words(assigns),
        crumb: List.last(Map.get(loaded, :crumbs, [])),
        crumbs: Map.get(loaded, :crumbs, []),
        chips: Map.get(loaded, :chips, []),
        title_action: Enum.find(topbar, &(place(&1) == :title)),
        status_actions: status_actions(topbar, ctx),
        bar_actions: Enum.filter(topbar, &(place(&1) == :bar)),
        more_actions: Enum.filter(topbar, &(place(&1) == :more)),
        drafts: drafts_tab(assigns.kind_host.sheet_tabs)
      )

    ~H"""
    <Shell.top_bar>
      <Shell.back_link
        link={%{href: Map.get(@kind_host.loaded, :back, "/admin/dashboard")}}
        title={@crumb && gettext("Back to {$place}", place: elem(@crumb, 0))}
      />
      <Shell.title_block
        id="pb-kind-title-block"
        title_id="pb-kind-title"
        title={@kind_host.loaded.title}
        title_event={@title_action && JS.push("kind_action", value: %{key: @title_action.key})}
        title_hint={@title_action && action_label(@title_action, @session, @overlay)}
      >
        <:lead :if={@crumb}>
          <a
            id="pb-kind-crumb"
            href={elem(@crumb, 1)}
            title={Enum.map_join(@crumbs, " › ", &elem(&1, 0))}
            class="inline-flex flex-none items-center gap-1 text-[12px] font-semibold text-(--pb-text-muted-2) hover:text-(--pb-focus) max-[1060px]:hidden"
          >
            {elem(@crumb, 0)}
            <Panels.icon name={:chevron} size={11} class="flex-none opacity-70" />
          </a>
        </:lead>
        <:chips>
          <Shell.status_chip
            :for={{chip, index} <- Enum.with_index(@chips)}
            id={"pb-kind-chip-#{index}"}
            label={chip.label}
            title={chip[:title]}
            tone={chip[:tone] || :neutral}
            class="max-[1180px]:hidden"
          />
        </:chips>
        <:status>
          <Shell.saved_state
            id="pb-kind-saved-dot"
            at={@saved_iso}
            utc={@saved_iso && @saved_utc}
            dirty?={@session.dirty? or @save_error != nil}
            title={@saved_line}
          />
          <span
            id="pb-kind-saved"
            phx-hook={@saved_iso && "PbLocalTime"}
            data-at={@saved_iso}
            data-utc={@saved_iso && @saved_utc}
            title={@saved_line}
            class={[
              "min-w-0 truncate",
              (@save_error && "font-semibold text-(--pb-warning-5)") || "max-[1180px]:hidden"
            ]}
          >
            {@saved_line}
          </span>
          <Shell.status_chip
            :if={@stage_words && @stage_words[:pill]}
            id="pb-kind-stage-pill"
            class="shrink"
            label={@stage_words.pill}
            title={gettext("Drafts and versions")}
            tone={:info}
            caret
            event="open_sheet"
            value={%{tab: @drafts || "history"}}
          />
          <Shell.status_chip
            :for={action <- @status_actions}
            id={"pb-kind-top-#{action.key}"}
            label={action.label}
            tone={action.tone}
            event={JS.push("kind_action", value: %{key: action.key})}
            class="max-[1280px]:hidden"
          />
          <.count_chip errors={@errors} warnings={@warnings} stage?={@stage_words != nil} />
          <span
            :if={@hold.single? and not @hold.mine?}
            id="pb-kind-watching"
            class="inline-flex h-5 min-w-0 items-center gap-1.5 truncate rounded-full border border-(--pb-warning-line) bg-(--pb-warning-soft) px-2 text-[10.5px] font-bold text-(--pb-warning)"
          >
            <span class="truncate">{watching_line(@hold, @editors, @current_user)}</span>
            <button
              :if={@hold.holder == nil or own_hold?(@hold, @current_user)}
              type="button"
              id="pb-kind-take-over"
              phx-click="claim_hold"
              class="flex-none underline hover:text-(--pb-focus)"
            >
              {(own_hold?(@hold, @current_user) && gettext("Edit here")) || gettext("Edit it")}
            </button>
          </span>
          <KindHold.who hold={@hold} editors={@editors} />
        </:status>
      </Shell.title_block>
      <Shell.more_menu id="pb-kind-more" items={more_items(assigns)} overflow={overflow(assigns)} />
      <Shell.divider :if={length(@kind_host.views) > 1} />
      <Shell.segment
        :if={length(@kind_host.views) > 1}
        id="pb-kind-views"
        button_id="pb-kind-view-"
        items={Enum.map(@kind_host.views, &%{key: &1.key, label: translate(&1.label), icon: &1.icon})}
        value={@session.view}
        event="set_view"
        param="view"
        marked={(@code_dirty? && ["code"]) || []}
      />
      <Shell.divider />
      <Shell.bar_button
        :if={Info.preview?(@kind_host.kind)}
        id="pb-kind-preview"
        icon={:play}
        label={translate(Info.preview_label!(@kind_host.kind))}
        title={translate(Info.preview_label!(@kind_host.kind)) <> " (⌘P)"}
        event="preview_toggle"
        active={@preview != nil}
        tone={:green}
        fold={:bar}
        priority={2}
      />
      <Shell.bar_button
        id="pb-kind-history"
        icon={:history}
        label={gettext("History")}
        event="open_sheet"
        value={%{tab: "history"}}
        fold={:always}
        priority={3}
      />
      <.action
        :for={action <- @bar_actions}
        action={action}
        session={@session}
        overlay={@overlay}
        id={"pb-kind-top-#{action.key}"}
      />
      <Shell.divider :if={@stage_words} />
      <Shell.stage
        :if={@stage_words}
        id="pb-kind-stage"
        label={@stage_words.label}
        state={Map.get(@stage_words, :state, :changes)}
        items={stage_items(@kind_host.kind, @kind_host.sheet_tabs, @may_publish?)}
        publish?={@may_publish?}
        locked={@stage_words[:locked]}
        problems={@errors}
        refusal={@refusal}
      />
      <Shell.avatars current_user={@current_user} editors={@editors} working={@agent_working} />
    </Shell.top_bar>
    """
  end

  attr(:errors, :integer, required: true)
  attr(:warnings, :integer, required: true)
  attr(:stage?, :boolean, required: true)

  # THE COUNT OF WHAT TO FIX, ONCE in the bar: what stops a publish (red), else the
  # warnings (amber), else "Ready" (green) for a kind that publishes. A press opens the Audit.
  defp count_chip(%{errors: 0, warnings: 0, stage?: false} = assigns), do: ~H""

  defp count_chip(assigns) do
    assigns = assign(assigns, count_face(assigns.errors, assigns.warnings))

    ~H"""
    <Shell.status_chip
      id="pb-kind-problems"
      label={@label}
      title={@title}
      tone={@tone}
      dot={@tone != :ok}
      icon={@tone == :ok && :check}
      event="set_rail_tab"
      value={%{tab: "audit"}}
      class="flex-none"
    />
    """
  end

  defp count_face(0, 0),
    do: %{label: gettext("Ready"), title: gettext("Nothing stops a publish"), tone: :ok}

  defp count_face(0, warnings),
    do: %{
      label:
        gettext(
          ".input {$count :number}\n.match $count\none {{1 warning}}\n* {{{$count} warnings}}",
          count: warnings
        ),
      title: gettext("Open the Audit"),
      tone: :warning
    }

  defp count_face(errors, _warnings),
    do: %{
      label:
        gettext(".input {$count :number}\n.match $count\none {{1 to fix}}\n* {{{$count} to fix}}",
          count: errors
        ),
      title:
        gettext(
          ".input {$count :number}\n.match $count\none {{1 problem stops a publish: open the Audit}}\n* {{{$count} problems stop a publish: open the Audit}}",
          count: errors
        ),
      tone: :error
    }

  attr(:action, :map, required: true)
  attr(:session, :map, required: true)
  attr(:overlay, :map, default: %{})
  attr(:id, :string, required: true)

  attr(:fold, :atom,
    values: [nil, :canvas],
    default: nil,
    doc: "`:canvas` shows the icon alone while the canvas column is narrower than 720px"
  )

  @doc """
  One kind button of a bar, drawn with `Shell.bar_button/1`: a `topbar` or `toolbar` action's
  descriptor (`MishkaCmsBuilderWeb.Live.KindParts.topbar/1`, `toolbar/2`), pushing `kind_action`
  with its key. A `primary` action is solid violet and never leaves a narrow bar; any other leaves
  it for the ••• menu (`Shell.overflow_bar/1`, `overflow_action/4`) at the `priority` the kind
  names, 2 when it names none. The canvas's toolbar draws its buttons with it too.
  """
  def action(assigns) do
    assigns =
      assign(assigns,
        label: action_label(assigns.action, assigns.session, assigns.overlay),
        icon: assigns.action.icon && Panels.icon_name(assigns.action.icon)
      )

    ~H"""
    <Shell.bar_button
      id={@id}
      label={@label}
      icon={@icon}
      event={JS.push("kind_action", value: %{key: @action.key})}
      primary={@action.config[:primary] == true}
      fold={@fold || :bar}
      priority={action_priority(@action)}
    />
    """
  end

  defp action_priority(%{config: %{priority: priority}}) when priority in 1..3, do: priority
  defp action_priority(%{config: %{primary: true}}), do: 1
  defp action_priority(_action), do: 2

  @doc """
  The ••• menu's entry for the bar button `id` that `action/1` draws for `action`, should a
  narrow bar hand it over (`MishkaCmsBuilderWeb.Live.Shell.overflow_bar/1`).
  """
  @spec overflow_action(map(), String.t(), map(), map()) :: map()
  def overflow_action(action, id, session, overlay) do
    Shell.overflow_bar(%{
      id: id,
      icon: (action.icon && Panels.icon_name(action.icon)) || :sliders,
      label: action_label(action, session, overlay),
      event: JS.push("kind_action", value: %{key: action.key}),
      shortcut: action.shortcut
    })
  end

  # The bar's buttons that a narrow bar hands to the ••• menu: the preview, History and the
  # kind's `place: :bar` actions whose priority is not 1.
  defp overflow(assigns) do
    preview =
      Info.preview?(assigns.kind_host.kind) &&
        Shell.overflow_bar(%{
          id: "pb-kind-preview",
          icon: :play,
          label: translate(Info.preview_label!(assigns.kind_host.kind)),
          event: "preview_toggle",
          active: assigns.preview != nil,
          shortcut: "⌘P"
        })

    history =
      Shell.overflow_bar(%{
        id: "pb-kind-history",
        icon: :history,
        label: gettext("History"),
        event: "open_sheet",
        value: %{tab: "history"}
      })

    actions =
      for action <- assigns.bar_actions, action_priority(action) > 1 do
        overflow_action(action, "pb-kind-top-#{action.key}", assigns.session, assigns.overlay)
      end

    Enum.reject([preview, history | actions], &(&1 in [nil, false]))
  end

  defp place(%{config: %{place: place}}) when place in [:bar, :status, :title, :more], do: place
  defp place(_action), do: :bar

  # A `:status` action is a chip: its words and its tint, each a `{module, function}` or plain.
  defp status_actions(topbar, ctx) do
    for action <- topbar, place(action) == :status do
      %{
        key: action.key,
        label: action_label(action, ctx.session, ctx.overlay),
        tone: tone(action, ctx),
        icon: action.icon
      }
    end
  end

  @tones [:neutral, :info, :ok, :warning, :error]

  defp tone(%{config: %{tone: {module, function}}}, ctx) do
    case apply(module, function, [ctx]) do
      tone when tone in @tones -> tone
      _other -> :neutral
    end
  end

  defp tone(_action, _ctx), do: :neutral

  # THE SAVED STATE IN WORDS, beside the dot: what the last save said, or that one is running, or
  # that a change is not saved yet. The server writes the time in UTC
  # (`MishkaCmsCore.Localized.time/2`, in the admin's language) and names the moment in `data-at`;
  # the `PbLocalTime` hook puts it in the admin's own time zone, as the page editor's draft chip. A
  # time in the kind's own zone is written as it is and names no moment for the hook.
  defp saved_at(%{saved_at: %DateTime{} = at}), do: at
  defp saved_at(_session), do: nil

  defp saved_line(_session, _at, _keeping?, error) when is_binary(error),
    do: gettext("Not saved: {$reason}", reason: error)

  defp saved_line(_session, _at, true, _error), do: gettext("Saving…")
  defp saved_line(%{dirty?: true}, _at, _keeping?, _error), do: gettext("Unsaved changes")

  defp saved_line(%{kind: kind}, at, _keeping?, _error),
    do: kept(Info.editor_persists!(kind), at && Localized.time(at, :Hm))

  # A kind whose `save/2` writes nowhere (`persists false`) keeps its changes only in the editing
  # session, so it never says they are saved.
  defp kept(true, nil), do: gettext("Saved")
  defp kept(true, time), do: gettext("Saved · {$time}", time: time)
  defp kept(false, nil), do: gettext("Kept in this session")
  defp kept(false, time), do: gettext("Kept in this session · {$time}", time: time)

  defp watching_line(%{holder: nil}, _editors, _user), do: gettext("Nobody is editing it now.")

  defp watching_line(%{holder: %{actor_id: id}}, _editors, %{id: id}),
    do: gettext("You are editing it in another page of yours.")

  defp watching_line(hold, editors, _user) do
    case KindHost.holder_name(hold, editors) do
      nil -> gettext("Someone else is editing. You are watching.")
      name -> gettext("{$name} is editing. You are watching.", name: name)
    end
  end

  # The record is held by another page of this same admin: a tab they left open.
  defp own_hold?(%{holder: %{actor_id: id}}, %{id: id}), do: true
  defp own_hold?(_hold, _user), do: false

  # A `{module, function}` label is called with the editor's state: the session and the overlay.
  defp action_label(%{config: %{label: {module, function}}}, session, overlay),
    do: apply(module, function, [%{session: session, overlay: overlay}])

  defp action_label(%{label: label}, _session, _overlay) when is_binary(label),
    do: translate(label)

  defp action_label(%{key: key}, _session, _overlay),
    do: key |> String.replace("_", " ") |> String.capitalize()

  defp more_items(assigns) do
    %{session: session, overlay: overlay, kind_host: %{kind: kind, sheet_tabs: tabs}} = assigns

    more_items(assigns.more_actions, session, overlay) ++
      status_items(assigns.status_actions) ++ steps_items(session, kind, tabs)
  end

  defp more_items([], _session, _overlay), do: []

  defp more_items(actions, session, overlay) do
    Enum.map(actions, fn action ->
      %{
        id: "pb-kind-more-#{action.key}",
        event: "kind_action",
        value: %{key: action.key},
        icon: (action.icon && Panels.icon_name(action.icon)) || :sliders,
        label: action_label(action, session, overlay)
      }
    end) ++ [:divider]
  end

  defp status_items([]), do: []

  defp status_items(actions) do
    Enum.map(actions, fn action ->
      %{
        id: "pb-kind-more-#{action.key}",
        event: "kind_action",
        value: %{key: action.key},
        icon: (action.icon && Panels.icon_name(action.icon)) || :sliders,
        label: action.label
      }
    end) ++ [:divider]
  end

  defp steps_items(session, kind, tabs) do
    past = length(session.past)
    total = past + length(session.future)
    drafts = drafts_tab(tabs)

    [
      %{
        id: "pb-kind-more-undo",
        event: "undo",
        icon: :undo,
        label: gettext("Undo"),
        hint: "#{past}/#{total}",
        badge: "⌘Z",
        disabled: past == 0
      },
      %{
        id: "pb-kind-more-redo",
        event: "redo",
        icon: :redo,
        label: gettext("Redo"),
        badge: "⇧⌘Z",
        disabled: session.future == []
      },
      :divider,
      %{
        id: "pb-kind-more-history",
        event: "open_sheet",
        value: %{tab: "history"},
        icon: :history,
        label: gettext("History"),
        description: gettext("Every change of this session; go back to any of them")
      }
    ] ++
      ((drafts &&
          [
            %{
              id: "pb-kind-more-drafts",
              event: "open_sheet",
              value: %{tab: drafts},
              icon: :layers,
              label: gettext("Drafts and versions")
            },
            %{
              id: "pb-kind-more-save-draft",
              event: "draft_save_as",
              icon: :draft,
              label: gettext("Save a named draft"),
              badge: "⌘S"
            }
          ]) || []) ++
      [
        :divider,
        %{
          id: "pb-kind-more-command",
          event: "toggle_command",
          icon: :search,
          accent: true,
          label: gettext("Command palette"),
          badge: "⌘K"
        },
        %{
          id: "pb-kind-more-fit",
          event: "shortcut",
          value: %{key: "fit"},
          icon: :frames,
          label: gettext("Fit to screen"),
          badge: "⇧1"
        },
        %{
          id: "pb-kind-more-shortcuts",
          event: "shortcut",
          value: %{key: "help"},
          icon: :key,
          label: gettext("Shortcuts"),
          badge: "?"
        }
      ] ++
      ((:code in Info.editor_views!(kind) &&
          [
            %{
              id: "pb-kind-more-download",
              event: "code_download",
              icon: :download,
              label: gettext("Download the code")
            }
          ]) || [])
  end

  defp drafts_tab(tabs) do
    case Enum.find(tabs, &(&1.config[:drafts] == true)) ||
           Enum.find(tabs, &(&1.key != "history")) do
      %{key: key} -> key
      nil -> nil
    end
  end

  defp stage_items(kind, tabs, may_publish?) do
    drafts = drafts_tab(tabs)

    ((may_publish? &&
        [
          %{
            key: "publish",
            label: gettext("Publish"),
            event: "stage_publish",
            icon: :rocket,
            description: gettext("Make the draft live, with a note on what changed.")
          }
        ]) || []) ++
      ((drafts &&
          [
            %{
              key: "save-draft",
              label: gettext("Save a named draft"),
              event: "draft_save_as",
              icon: :draft,
              description: gettext("Keep this draft under a name to come back to.")
            },
            %{
              key: "drafts",
              label: gettext("Drafts and versions"),
              event: "open_sheet",
              value: %{tab: drafts},
              icon: :layers,
              description: gettext("Open a named draft, or look at an older version.")
            }
          ]) || []) ++
      ((snapshots?(kind) &&
          [
            %{
              key: "live-again",
              label: gettext("Start again from the live version"),
              event: "snapshot_use",
              value: %{ref: "live"},
              icon: :refresh,
              description: gettext("The draft becomes what is live now. Undo brings yours back.")
            }
          ]) || [])
  end

  defp snapshots?(kind) do
    document = Info.editor_document!(kind)
    Code.ensure_loaded?(document) and function_exported?(document, :snapshot, 2)
  end

  defp stage_words(%{stage: :read, kind_host: %{kind: kind}, session: session} = assigns) do
    ctx = KindHost.ctx(assigns[:current_user], %{"id" => session.resource_id}, session.token)

    case KindPublish.stage(kind, ctx) do
      nil ->
        nil

      stage ->
        %{
          stage
          | label: translate(stage.label),
            pill: translate(stage.pill),
            locked: translate(stage.locked)
        }
    end
  end

  defp stage_words(%{stage: stage}), do: stage

  defp translate(text) when is_binary(text), do: Gettext.gettext(MishkaCmsCore.Gettext, text)
  defp translate(other), do: other
end
