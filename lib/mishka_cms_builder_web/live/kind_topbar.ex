# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindTopbar do
  @moduledoc """
  The top bar of an editor kind's page (`MishkaCmsBuilderWeb.Live.KindChrome`), built from the
  `MishkaCmsBuilderWeb.Live.Shell` parts the page editor's bar takes too: the back link, the
  crumbs, the title, the saved state, the red dot counting what stops a publish (a press opens
  the rail's Checks), the watching line of a `:single` kind, the ••• menu, the views as one
  `Shell.segment/1`, the Preview button (`Info.preview?/1`), the kind's own `topbar` buttons, the
  publish button with its menu and the version pill (`Info.stage?/1`, `Shell.stage/1`) and
  everyone with the record open.

  The page hands it what the host keeps; the bar reads nothing else. `stage` is the host's
  `%{label, pill}` (`MishkaCmsBuilderWeb.Live.KindPublish.stage/2`), `nil` for a kind with no
  stage, or `:read` to read the kind's `stage` section here.

  The ••• menu holds the steps of this session, the sheet, the palette and the views. The sheet's
  drafts tab is the one whose descriptor says `drafts: true`, else the first a plugin adds after
  History.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilderWeb.Live.KindHost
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
  attr(:current_user, :map, default: nil)
  attr(:findings, :list, default: [], doc: "the Audit's findings; the `:error` ones are counted")
  attr(:keeping?, :boolean, default: false, doc: "a save is running")
  attr(:save_error, :string, default: nil, doc: "why the last save failed")
  attr(:preview, :any, default: nil, doc: "the running preview; the Preview button is pressed")
  attr(:overlay, :map, default: %{}, doc: "the kind's live state, for a `{m, f}` label")

  attr(:stage, :any,
    default: :read,
    doc: "`%{label, pill}`, `nil` for no stage button, or `:read` to read the kind's `stage`"
  )

  attr(:may_publish?, :boolean, default: true, doc: "whether this person may publish")
  attr(:code_dirty?, :boolean, default: false, doc: "the Code view holds text not applied")

  @doc "The whole top bar."
  def bar(assigns) do
    assigns =
      assign(assigns,
        errors: Enum.count(assigns.findings, &(&1[:level] == :error)),
        stage_words: stage_words(assigns)
      )

    ~H"""
    <Shell.top_bar>
      <Shell.back_link link={%{href: Map.get(@kind_host.loaded, :back, "/admin/dashboard")}} />
      <div class="min-w-0 flex-1">
        <nav
          :if={Map.get(@kind_host.loaded, :crumbs, []) != []}
          id="pb-kind-crumbs"
          class="flex items-center gap-1 truncate text-[11px] font-semibold text-[#7a776f]"
        >
          <span :for={{label, path} <- Map.get(@kind_host.loaded, :crumbs, [])} class="contents">
            <a href={path} class="hover:text-[#4f4bcc]">{label}</a><span>/</span>
          </span>
        </nav>
        <div class="flex items-center gap-2">
          <h1 id="pb-kind-title" class="truncate text-[14px] font-bold">
            {@kind_host.loaded.title}
          </h1>
          <Shell.saved_state
            dirty?={@session.dirty? or @save_error != nil}
            title={saved_line(@session, @keeping?, @save_error)}
          />
          <Shell.problems_dot
            id="pb-kind-problems-dot"
            count={@errors}
            click={JS.push("set_rail_tab", value: %{tab: "checks"})}
          />
          <span
            id="pb-kind-saved"
            phx-hook="PbLocalTime"
            data-at={saved_at(@session) && DateTime.to_iso8601(saved_at(@session))}
            data-utc={saved_at(@session) && Localized.time(saved_at(@session), :Hm)}
            class={[
              "truncate text-[11.5px] font-semibold",
              (@save_error && "text-[#c2410c]") || "text-[#7a776f]"
            ]}
          >
            {saved_line(@session, @keeping?, @save_error)}
          </span>
          <span
            :if={@hold.single? and not @hold.mine?}
            id="pb-kind-watching"
            class="flex flex-none items-center gap-1.5 rounded-full bg-[#fdf8ea] px-2.5 py-0.5 text-[11px] font-bold text-[#7a5200]"
          >
            {watching_line(@hold, @editors, @current_user)}
            <button
              :if={@hold.holder == nil or own_hold?(@hold, @current_user)}
              type="button"
              id="pb-kind-take-over"
              phx-click="claim_hold"
              class="underline"
            >
              {(own_hold?(@hold, @current_user) && gettext("Edit here")) || gettext("Edit it")}
            </button>
          </span>
        </div>
      </div>
      <Shell.more_menu id="pb-kind-more" items={more_items(assigns)} />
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
      <button
        :if={Info.preview?(@kind_host.kind)}
        type="button"
        id="pb-kind-preview"
        phx-click="preview_toggle"
        aria-pressed={to_string(@preview != nil)}
        title={translate(Info.preview_label!(@kind_host.kind)) <> " (⌘P)"}
        class={[
          "inline-flex h-[30px] flex-none items-center gap-1.5 rounded-[9px] border px-[11px] text-[11.5px] font-bold",
          (@preview && "border-[#cfe6d8] bg-[#e6f6ee] text-[#177a53]") ||
            "border-[#ecebe6] bg-white text-[#3a382f] hover:bg-[#f7f6f3]"
        ]}
      >
        <Panels.icon name={:eye} size={13} />
        <span class="max-[1180px]:hidden">{translate(Info.preview_label!(@kind_host.kind))}</span>
      </button>
      <.action
        :for={action <- @kind_host.topbar}
        action={action}
        session={@session}
        overlay={@overlay}
        id={"pb-kind-top-#{action.key}"}
      />
      <Shell.stage
        :if={@stage_words}
        id="pb-kind-stage"
        label={@stage_words.label}
        pill={@stage_words.pill}
        pill_value={%{tab: drafts_tab(@kind_host.sheet_tabs) || "history"}}
        items={stage_items(@kind_host.kind, @kind_host.sheet_tabs, @may_publish?)}
        publish?={@may_publish?}
        problems={@errors}
        refusal={(not @hold.mine? && gettext("Only the editor publishes")) || nil}
      />
      <Shell.avatars current_user={@current_user} editors={@editors} />
    </Shell.top_bar>
    """
  end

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
  One kind button of a bar: a `topbar` or `toolbar` action's descriptor
  (`MishkaCmsBuilderWeb.Live.KindParts.topbar/1`, `toolbar/2`), pushing `kind_action` with its key.
  The canvas's toolbar draws its buttons with it too.
  """
  def action(assigns) do
    assigns =
      assign(assigns, :label, action_label(assigns.action, assigns.session, assigns.overlay))

    ~H"""
    <button
      type="button"
      id={@id}
      phx-click="kind_action"
      phx-value-key={@action.key}
      title={@label}
      aria-label={@label}
      class={[
        "inline-flex h-[30px] flex-none items-center gap-1.5 rounded-[9px] border px-[11px] text-[11.5px] font-bold",
        (@action.config[:primary] && "border-[#4f4bcc] bg-[#4f4bcc] text-white hover:bg-[#3f3bb8]") ||
          "border-[#ecebe6] bg-white text-[#3a382f] hover:bg-[#f7f6f3]"
      ]}
    >
      <Panels.icon :if={@action.icon} name={Panels.icon_name(@action.icon)} size={13} />
      <span class={folded(@fold, @action.icon)}>{@label}</span>
    </button>
    """
  end

  defp folded(:canvas, icon) when not is_nil(icon), do: "@max-[720px]/canvas:sr-only"
  defp folded(_fold, _icon), do: nil

  # THE SAVED STATE IN WORDS, beside the dot: what the last save said, or that one is running, or
  # that a change is not saved yet. The server writes the time in UTC
  # (`MishkaCmsCore.Localized.time/2`, in the admin's language) and names the moment in `data-at`;
  # the `PbLocalTime` hook puts it in the admin's own time zone, as the page editor's draft chip.
  defp saved_at(%{saved_at: %DateTime{} = at}), do: at
  defp saved_at(_session), do: nil

  defp saved_line(_session, _keeping?, error) when is_binary(error),
    do: gettext("Not saved: %{reason}", reason: error)

  defp saved_line(_session, true, _error), do: gettext("Saving…")
  defp saved_line(%{dirty?: true}, _keeping?, _error), do: gettext("Unsaved changes")

  defp saved_line(%{saved_at: %DateTime{} = at, kind: kind}, _keeping?, _error),
    do: kept(Info.editor_persists!(kind), Localized.time(at, :Hm))

  defp saved_line(%{kind: kind}, _keeping?, _error), do: kept(Info.editor_persists!(kind), nil)

  # A kind whose `save/2` writes nowhere (`persists false`) keeps its changes only in the editing
  # session, so it never says they are saved.
  defp kept(true, nil), do: gettext("Saved")
  defp kept(true, time), do: gettext("Saved · %{time}", time: time)
  defp kept(false, nil), do: gettext("Kept in this session")
  defp kept(false, time), do: gettext("Kept in this session · %{time}", time: time)

  defp watching_line(%{holder: nil}, _editors, _user), do: gettext("Nobody is editing it now.")

  defp watching_line(%{holder: %{actor_id: id}}, _editors, %{id: id}),
    do: gettext("You are editing it in another tab.")

  defp watching_line(%{holder: %{actor_id: id}}, editors, _user) do
    case Enum.find(editors, &(&1.id == id)) do
      %{name: name} -> gettext("%{name} is editing. You are watching.", name: name)
      nil -> gettext("Someone else is editing. You are watching.")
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
    %{session: session, kind_host: %{kind: kind, sheet_tabs: tabs}} = assigns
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
    case Info.stage?(kind) do
      true ->
        ctx = KindHost.ctx(assigns[:current_user], %{"id" => session.resource_id}, session.token)

        %{
          label: worded(Info.stage_label(kind), ctx) || gettext("Publish"),
          pill: worded(Info.stage_pill(kind), ctx)
        }

      false ->
        nil
    end
  end

  defp stage_words(%{stage: stage}), do: stage

  defp worded({:ok, text}, _ctx) when is_binary(text), do: translate(text)
  defp worded({:ok, {module, function}}, ctx), do: apply(module, function, [ctx])
  defp worded(:error, _ctx), do: nil

  defp translate(text) when is_binary(text), do: Gettext.gettext(MishkaCmsCore.Gettext, text)
  defp translate(other), do: other
end
