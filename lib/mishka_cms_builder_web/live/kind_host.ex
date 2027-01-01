# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindHost do
  @moduledoc """
  The builder page (`MishkaCmsBuilderWeb.Live.BuilderLive`) opened on an editor kind
  (`MishkaCmsCore.Builder.Kind`) rather than a page section: one host, one chrome, the kind's
  document in the middle.

  `BuilderLive` hands a mount over here when its address names no page section, and this module
  attaches its own `handle_params`, `handle_event` and `handle_info` hooks with
  `Phoenix.LiveView.attach_hook/4`. Each one halts, so the page editor's handlers never see a kind's
  socket and a kind's events never reach them. `BuilderLive` draws `render/1` for such a socket and
  calls `terminate/2` when it closes.

  ## Addresses

  A kind opens at the builder's own address, `/runtime/builder/<key>/<id>`, or at an address its
  extension routes to `BuilderLive` with the kind's key as the action
  (`{:live, "/my_extension/workflows/:id/edit", BuilderLive, :"my_extension.workflow"}`). Both
  are the same page. The address also carries the view (`?view=outline`) and what is selected
  (`?node=<id>`, `?container=<id>` or `?edge=<id>`, or the names the kind's `selection_params`
  gives them, such as `?step=<id>` and `?group=<id>`): both are read in `handle_params` and
  patched when they change, so a reload or a shared link opens where it was.

  ## Opening

  The kind is read with `MishkaCmsCore.Builder.Kind.fetch/1` and opened only for whom
  `MishkaCmsCore.Builder.Kind.allowed?/2` lets in; `MishkaCmsBuilderWeb.SidebarMenu` declares the
  builder page for every kind's permissions, so `MishkaCmsCore.Sidebar.PageGuard` lets them reach
  this check. Its `canvas` is looked up on `builder:canvases` (`MishkaCmsBuilderWeb.Canvas`); the
  kind's document module `load/1`s the record. The connected mount opens a
  `MishkaCmsBuilder.DocumentSession` over it, or resumes the one this admin already has open on
  the record, joins `MishkaCmsBuilder.Presence` on the record, so everyone who has it open sees
  each other, and announces `builder:session:after_open`.

  ## The overlay

  A kind may draw a live state over its document, such as the dots of a running run: its document
  module answers `topics/1` (`MishkaCmsCore.Builder.Kind.Document`), and the connected page follows
  those PubSub topics. Every message heard there goes to the kind's `overlay/3` with the overlay as
  it stands, and the one it answers is drawn; the first message is `:opened`, once the page is
  connected, so the kind can draw what was already going. The overlay is a map the kind owns, with
  one key of the host's, `shown?`, which a `:toggle_overlay` button flips; it is handed to the
  canvas, to the node component, to every rail tab and window and to a `{module, function}` button
  label.

  ## Marks

  A kind whose document answers `marks/2` (`MishkaCmsCore.Builder.Kind.Info.marks?/1`) puts small
  badges on its nodes and containers that only the whole document can tell, such as "Lines meet"
  on the step where two lines join. They are asked again each time the document changes (a change,
  a delete, undo, redo, another page's change, a snapshot drawn in its place), never on a press
  that only chooses a part, pans or zooms, and kept in `@marks` (`%{part_id => [mark]}`, `%{}`
  for a kind without them). A mark is its words, or `%{text: words, target: part_id}` (atom or
  string keys) when it is about another part, such as the start a line comes from:
  `%{"step_3" => [%{text: "Start joins here", target: "trigger_1"}]}`. The canvas draws them
  itself, never through the kind's `node_component` and `container_component`: one chip on the
  top edge of the part's card, and several marks on one part as one chip whose list opens from it
  (`MishkaCmsBuilderWeb.Live.GraphCanvas`); a mark with a target is a button there (the chip, or
  its row in the list) that chooses that part and scrolls it into view (`graph_goto`).

  ## The sheet, the tree, the code drawer and the right-press menu

  `open_sheet` `{tab}` and `close_sheet` open and close the History sheet (`@sheet`, the open
  tab's key or `nil`; its tabs are `kind_host.sheet_tabs`, `KindParts.sheet_tabs/2`). An `entry`
  beside the `tab`, the id of a step, marks that step in History (`@sheet_entry`).
  `toggle_code` opens and closes the code drawer under the canvas (`@code_drawer?`).
  `tree_select` `{type, id}` chooses a part from the Layers tab as a press on the canvas does;
  `tree_filter` `{value}` and `tree_toggle` `{id}` keep the tab's filter and folded rows in
  `@tree`. `tree_rename` and `tree_drop`, like every `graph_*` event, go to the canvas
  (`MishkaCmsBuilderWeb.Canvas.event/5`). `ctx` `{action, type, id, choice, name, colour}` runs a right-press
  menu item (`kind_host.context_actions`, `KindParts.context_actions/2`): a plugin's `run` is
  called with `%{action, target, choice, name, colour, document, ctx}` (`action` the pressed
  item's key, so one `run` serves several items; `choice` the id picked from its submenu, or
  `nil`, refused unless the item offers it there, `KindParts.choices/2`; `name` the words typed
  in its text field, trimmed, 1 to 200 characters; `colour` the `"#rrggbb"` picked in its colour
  field, in lower case; either `nil` when not sent, and the run refused when sent but not so) and its answer made: `{:ops, ops, label}` as one undo step, `{:window, module}` or
  `{:window, module, params}` (the window opened with `params`, as a line drawn by hand opens
  one on its two ends), `{:select, {type, id}}` to choose a part, `{:ops, ops, label, {:inspect, {type, id}, field}}`
  to make the ops one undo step and then inspect as below (nothing is inspected when they are
  refused), `{:inspect, {type, id}, field}` to choose it and
  open the Inspector with the focus in the field whose DOM id is `field` (a plain id, through
  `Phoenix.LiveView.JS.focus/1`), `{:error, sentence}`; a
  builder's own item goes to the canvas as a `ctx` event.

  `history_go` `{index}` moves the document to a step of the History tab
  (`MishkaCmsBuilder.DocumentSession.go_to/2`), as undo and redo steps. A step that takes away
  what is chosen (an undo, a step of History, taking the draft over) leaves the address naming
  nothing.

  ## The panes

  The left panel holds the Library and the Inspector, the right rail Layers, Assistant and Audit
  (`MishkaCmsBuilderWeb.Live.KindChrome`). `set_left_tab` `{tab}` opens a left tab and keeps it in
  the address (`?left=inspector`); `set_rail_tab` `{tab}` opens a right one. Choosing a part on
  the canvas, in Layers or in Audit opens the Inspector and leaves the right rail as it is; a
  press anywhere in a container's card chooses that container. A press on the bare canvas
  (`select` with `on: "canvas"`) chooses nothing and opens the Library; the Inspector's tab then
  shows the whole document. A change that chooses what it made (a library entry dropped or added)
  keeps the Library open and puts a dot on the Inspector's tab (`@inspector_dot?`) until it is
  opened. A refused publish opens Audit; ⌘F opens Layers.

  `resize` `{panel, value}` sets the left panel's width (`panel` `"left"`) or the right rail's,
  kept between 260 and 560 pixels; `toggle_left` and `toggle_rail` fold them. A kind drawer's
  grip (`MishkaCmsBuilderWeb.Live.KindDrawer`, panel `"kind-drawer"`) keeps its height in the
  browser, so its `resize` changes nothing here. Each change is pushed
  as `pb:panes` (`%{left_width, left_hidden, rail_width, rail_hidden, rail_tab}`), which the
  body's `PbPanes` hook keeps in the browser tab's `sessionStorage`; after a reload the hook hands
  it back once as `panes`, so both open as they were left (the left tab is in the address). What
  comes back is checked like any input: a width outside the range is clamped, a tab the rail does
  not have and anything else are ignored.

  ## Telemetry

    * `[:mishka_cms, :builder, :code, :apply, :start | :stop | :exception]`, a span around
      `code_apply`. Metadata `%{kind, resource_id}` (`kind` the editor kind's key); `:stop` adds
      `outcome: :applied | :refused`.
    * `[:mishka_cms, :builder, :graph, :pasted]` after a paste was made or refused. Measurements
      `%{containers, nodes, edges}`, the parts it added; metadata `%{kind, resource_id, outcome}`
      (`:pasted` or `:refused`).

  The preview's events are `MishkaCmsBuilderWeb.Live.KindPreview`'s, a named draft's and the
  publish span `MishkaCmsBuilderWeb.Live.KindPublish`'s.

  ## The clipboard

  The canvas keeps a copy as the page's `@clip` (`{:clip, kept, outcome}`); the page seals it
  for this person, kind and the document's site (`MishkaCmsBuilder.Graph.Clipboard.sign/3`) and pushes it as
  `pb:clip` `{token}`, which `PbClip` (an empty element of the chrome's own) keeps in `sessionStorage`. After a reload, or in
  another document of the same kind, the hook hands it back as `clip_restore` `{token}`, and with
  each ⌘V as the `shortcut`'s `clip_token`; only a token that verifies becomes `@clip`, and the
  paste runs the canvas's checks as any paste does.

  ## Code

  The Code view (`MishkaCmsBuilderWeb.Live.KindCode`) is the kind's `code/2`; with `editor code
  write: true` and this page holding the draft, `code_apply` `{text}` reads it back with the
  kind's `from_code/3` and puts it in place as one undo step named "Edited the code", through
  `builder:code:before_apply`. What could not be read is a list of findings drawn under the text,
  and nothing is applied while one stands. `code_discard` throws the typed text away, and
  `code_leave` `{to}` (pushed by `PbCodeGuard` when a press would switch the view away from text
  not applied) asks first. `code_typed` `{typed}` says whether the Code view holds such text: while it
  does, a document changed elsewhere (another tab, an agent, an undo) is not drawn over it, and the
  view says so. The drawer under the canvas (`toggle_code`, ⌘/) is the chosen part's
  `part_code/3`; `part_code_apply` `{part_type, part_id, text}` makes the ops `from_part_code/4` answers.
  `@code_view` and `@part_code` carry what both draw.

  ## Publish, drafts, snapshots, preview

  See `MishkaCmsBuilderWeb.Live.KindPublish` (`stage_publish`, `draft_save_as`, the stage's words
  in `@stage`) and `MishkaCmsBuilderWeb.Live.KindPreview` (`preview_toggle`, `preview_leave`,
  `snapshot_look`, `snapshot_leave`). `snapshot_use` `{ref}` puts a named draft, a version or the live version in
  place of the working draft as one undo step. While a snapshot is drawn (`@looking`) or a preview
  runs (`@preview`) nothing changes the document: a change is refused with a sentence that says
  why, and that sentence is taken off the page once the snapshot or the preview ends. The page
  draws the snapshot in place of the session's document; the stored session is never changed by
  looking. A publish or a preview first writes what is not saved yet, so it acts on the saved
  record. A publish (the button, and again the window's answer) is refused while the canvas is
  still not saved after that write (it is still running, or a plugin, a rule or the kind's
  `save/2` refused it): "The last change is not saved yet, so nothing was published.", with the
  window kept open as it was typed. A kind's window sends its answer with `publish/1` or
  `preview/1`.

  ## Saving

  Each save of a kind's document runs `builder:save:before` (a plugin refuses with a sentence,
  which the saved state shows) and, once the kind's `save/2` wrote it, `builder:save:after`.

  `save/2`'s ctx carries `stamp`, the draft stamp of the document the session descends from
  (`MishkaCmsCore.Builder.Kind.Document`'s "The draft stamp"), and the session keeps the one the
  answer gives. A page taking over a `:single` kind's record takes the holder's stamp with its
  document, after the holder's last write. A kind that refuses a stale stamp leaves the session's
  edits unsaved, and the top bar says the kind's sentence.

  ## One person edits at a time

  A `:single` kind's record is held by one page (`MishkaCmsBuilder.Hold`); the others watch. The
  avatar by the saved words opens "Who has this draft open" (`MishkaCmsBuilderWeb.Live.KindHold`),
  where the person editing hands the draft to another and a person watching asks to take it over;
  the person editing has `KindHold.answer_ms/0` to keep it. Either way the holder's page writes its
  last change, lets the hold go without a word and tells the page taking it
  (`:kind_hold_yielded`), which claims it, as an admin's own newer page does.

  A page that watches, looks at a snapshot or runs a preview changes nothing: every change through
  the session is refused with the reason (`MishkaCmsBuilder.DocumentSession.lock/2`), and no
  window or drawer of the kind's opens there, since a window may write to the record itself (a
  rename). One that only shows something exports `watching?/0` answering `true` and opens
  everywhere; what it saves, if anything, asks `MishkaCmsBuilder.DocumentSession.locked/2` first.
  A window left open closes when another page takes the draft.

  ## Toasts

  A kind's rail tab, window or form runs in the builder page's process but cannot reach its flash:
  a LiveComponent's `put_flash/3` reaches the page only from the component's own `handle_event/3`,
  not from `update/2` or from a form's hook. Any of them calls `flash/3` instead, and the page shows
  the sentence as a toast:

      MishkaCmsBuilderWeb.Live.KindHost.flash(:info, gettext("The step is called {$name} now.", name: name))

  A toast about a change the admin may want back (a removal) carries an Undo button with
  `undo: true`. A toast may carry one button of its own beside it with `action: {label, answer}`,
  where `answer` is `{:select, {type, id}}` or `{:inspect, {type, id}, field}` as a context
  action's run answers: a press makes it, such as opening the settings of the line a change just
  made, and closes the toast.

  A window a `{:window, module}` or `{:drawer, module}` button opened closes itself once its work
  is done with `close_window/0`. A rail tab opens one of its own with `open_window/2`, so nothing
  draws a window beside this one. Escape closes any of them, and a press outside closes one that
  only shows something (`watching?/0`) and one with no field to fill in. One with a field stays, so
  nothing typed is lost by a press beside it: it draws a Cancel or an X of its own, a button with
  `phx-click="close_window"`. One that draws none closes by a press outside too.

  Escape, the X and Cancel ask "Discard your changes?" first while something typed would go with
  the window, and so does the History sheet. The page keeps `MishkaCmsCoreWeb.Live.Admin.Windows`:
  mount the form of a window or a sheet tab with `notify_dirty` and it is counted; `leave_window/0`
  is the `phx-click` that sends a field's last letters first. A form in either that has a Cancel of
  its own hands what it does to `Windows.before_loss/3`, which runs it on the page, after the
  question when there is one. A box that asks something inside a window or the sheet, such as why a
  version is rolled back, marks its Cancel button with `data-pb-cancel`: Escape presses it and the
  window stays (`PbShortcuts`). A link off the page and the browser's Back and Forward ask the same
  question (`MishkaCmsCoreWeb.Live.Admin.Leave`), and a tab that is closed asks in the browser's words.

  ## Smaller rules

  Enter in ⌘K (`command_run`) runs the first match for the text as typed, read on the server so a
  list still filtering never runs a stale row. The ••• menu's "Download the code" is the kind's
  `code/2` as a file named after the kind, from any view. Code is written back only by a kind
  that reads it (`editor code write: true` and its callback), on the page that holds the draft.
  After an apply or a discard that answered "Apply your code first?", the view it was going to
  opens.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  import Phoenix.LiveView

  alias MishkaCmsBuilder.AgentAccess
  alias MishkaCmsBuilder.Assistant
  alias MishkaCmsBuilder.DocumentSession
  alias MishkaCmsBuilder.Graph
  alias MishkaCmsBuilder.Graph.Clipboard
  alias MishkaCmsBuilder.Graph.Scene
  alias MishkaCmsBuilder.EditorSession.Keeper
  alias MishkaCmsBuilder.Hold
  alias MishkaCmsBuilder.KindReading
  alias MishkaCmsBuilder.LibraryEntry
  alias MishkaCmsBuilder.EditorSession
  alias MishkaCmsBuilder.Presence
  alias MishkaCmsBuilderWeb.Canvas
  alias MishkaCmsBuilderWeb.Live.KindAudit
  alias MishkaCmsBuilderWeb.Live.KindChrome
  alias MishkaCmsBuilderWeb.Live.KindCode
  alias MishkaCmsBuilderWeb.Live.KindHold
  alias MishkaCmsBuilderWeb.Live.KindParts
  alias MishkaCmsBuilderWeb.Live.KindPreview
  alias MishkaCmsBuilderWeb.Live.KindPublish
  alias MishkaCmsBuilderWeb.Live.KindSheet
  alias MishkaCmsBuilderWeb.Live.PageAgents
  alias MishkaCmsBuilderWeb.Live.Shell
  alias MishkaCmsCore.Builder.Events
  alias MishkaCmsCore.Builder.Kind
  alias MishkaCmsCore.Builder.Kind.Info
  alias MishkaCmsCore.Localized
  alias MishkaCmsCoreWeb.Live.Admin.{Leave, Windows}
  alias Phoenix.LiveView.JS

  @kind_window "pb-kind-window"
  @kind_sheet "pb-kind-sheet"

  @selectable ~w(node container edge)

  @canvas_keys %{
    "copy" => "graph_copy",
    "cut" => "graph_cut",
    "paste" => "graph_paste",
    "duplicate" => "graph_duplicate",
    "select_all" => "graph_select_all"
  }

  # How long the page waits, on its way out, for the last change to be written.
  @keep_patience 2_000

  @doc """
  Shows `message` as a toast of `kind` (`:info` or `:error`) on the builder page this process
  draws. Called from a kind's rail tab, window or form; outside a builder page it does nothing.

  With `undo: true` the toast carries an Undo button that steps back the change it reports, as
  ⌘Z does: say it right after a change made through the session as one undo step, such as a
  removal. The sentence then needs no "Press ⌘Z".

  With `action: {label, answer}` it carries a button of its own, named `label`, beside Undo: a
  press chooses a part (`{:select, {type, id}}`) or chooses it and opens the Inspector with the
  focus in the field whose DOM id is `field` (`{:inspect, {type, id}, field}`), as a context
  action's answer does, and closes the toast. A part no longer there (the change undone) is not
  chosen. Any other answer leaves the toast with no button.
  """
  @spec flash(:info | :error, String.t(), keyword()) :: :ok
  def flash(kind, message, opts \\ []) when kind in [:info, :error] and is_binary(message) do
    send(self(), flash_said(kind, message, opts[:undo] && :undo, opts[:action]))
    :ok
  end

  defp flash_said(kind, message, undo, {label, _answer} = action) when is_binary(label),
    do: {:kind_flash, kind, message, undo || nil, action}

  defp flash_said(kind, message, :undo, _action), do: {:kind_flash, kind, message, :undo}
  defp flash_said(kind, message, _undo, _action), do: {:kind_flash, kind, message}

  @doc """
  Reads the stage's words (the publish button's label and the version pill) again on the builder
  page `pid` draws, this process by default. The page reads them itself after each save, a
  publish and a snapshot put in place; a rail tab, a window or a sheet tab that publishes or rolls
  back in its own way calls this once it has.
  """
  @spec refresh_stage(pid()) :: :ok
  def refresh_stage(pid \\ self()) do
    send(pid, :kind_restage)
    :ok
  end

  @doc """
  Puts `title` in the top bar and the browser tab of the builder page `pid` draws, this process by
  default, as a reload would read it: for a window that renamed the record. A toast said with
  `flash/2` beside it stays, since the page is not opened again.
  """
  @spec retitle(String.t(), pid()) :: :ok
  def retitle(title, pid \\ self()) when is_binary(title) do
    send(pid, {:kind_retitle, title})
    :ok
  end

  @doc "Closes the kind's window or drawer on the builder page this process draws."
  @spec close_window() :: :ok
  def close_window do
    send(self(), :kind_close_window)
    :ok
  end

  @doc """
  What the X and Cancel of the kind's window run: the page's `close_window`, after what the focused
  field holds is sent, if its `phx-debounce` still waits
  (`MishkaCmsCoreWeb.Live.Admin.Windows.send_typing/2`), so the page knows it would be lost.
  """
  @spec leave_window() :: JS.t()
  def leave_window, do: @kind_window |> Windows.send_typing() |> JS.push("close_window")

  @doc """
  Opens the LiveComponent `module` in the kind's window on the builder page this process draws, with
  `params`, as a `{:window, module, params}` answer does: for a button of a rail tab. A page that may
  not change the document opens none and says why.
  """
  @spec open_window(module(), map()) :: :ok
  def open_window(module, params \\ %{}) when is_atom(module) and is_map(params) do
    send(self(), {:kind_open_window, module, params})
    :ok
  end

  @doc """
  Brings the part `id` into view on the canvas of the builder page this process draws, the least
  scroll it takes (`pb:graph-reveal`). Asked after a change, it reaches the browser after the change
  is drawn, so a part the change moved is shown where it went.
  """
  @spec reveal(String.t()) :: :ok
  def reveal(id) when is_binary(id) do
    send(self(), {:kind_reveal, id})
    :ok
  end

  @doc """
  Publishes the document with what the kind's `stage publish` window asked (`params`, such as the
  note of what changed), on the builder page this process draws. The window is closed once it is
  published; a refusal is said as a toast and the window stays.
  """
  @spec publish(map()) :: :ok
  def publish(params) when is_map(params) do
    send(self(), {:kind_publish, params})
    :ok
  end

  @doc """
  Starts the preview with what the kind's `preview form` window asked (`params`, the sample
  input), on the builder page this process draws.
  """
  @spec preview(map()) :: :ok
  def preview(params) when is_map(params) do
    send(self(), {:kind_preview, params})
    :ok
  end

  @doc """
  The snapshot a `ref` names, as the kind's `snapshot/2` takes it: `"draft:<id>"` is
  `{:draft, id}`, `"version:<id>"` is `{:version, id}` and `"live"` is `:live`.
  """
  @spec snapshot_ref(String.t()) :: {:ok, term()} | :error
  def snapshot_ref("live"), do: {:ok, :live}
  def snapshot_ref("draft:" <> id) when id != "", do: {:ok, {:draft, id}}
  def snapshot_ref("version:" <> id) when id != "", do: {:ok, {:version, id}}
  def snapshot_ref(_ref), do: :error

  @doc """
  Opens the kind whose key is `key` on the record `params["id"]` names, or sends the viewer back
  to the dashboard with a sentence: a kind nobody added, one they may not open, one whose canvas no
  plugin brings, a record that is not there. A kind's `load/1` may refuse with
  `{:error, {sentence, back}}` to send the viewer somewhere of its own instead, such as its list
  or the record's read-only page; `back` must be a path on this site (`/...`), else the dashboard
  is used.
  """
  @spec mount(String.t(), map(), Phoenix.LiveView.Socket.t()) ::
          {:ok, Phoenix.LiveView.Socket.t()} | {:ok, Phoenix.LiveView.Socket.t(), keyword()}
  def mount(key, params, socket) do
    actor = socket.assigns[:current_user]

    with {:ok, kind} <- found(Kind.fetch(key)),
         :ok <- allowed(kind, actor),
         {:ok, canvas} <- canvas(kind),
         {:ok, loaded} <- load(kind, actor, params),
         {:ok, session, behind} <- session(socket, kind, canvas, actor, params, loaded) do
      new_socket =
        socket
        |> mounted(kind, canvas, actor, loaded, session)
        |> behind(behind)

      {:ok, new_socket, layout: false}
    else
      {:error, reason} -> {:ok, refuse(socket, reason)}
    end
  end

  @doc """
  The ⌘K commands and the shortcut sheet's rows of a kind's page: every command, less Publish while
  this person may not publish, read from `may_publish?` as the page knows it now, and less the
  top bar actions `hidden` names (`hidden_actions/2`).
  """
  @spec commands([map()], boolean(), [String.t()]) :: [map()]
  def commands(commands, may_publish?, hidden \\ []) do
    Enum.reject(commands, fn
      %{config: %{event: "stage_publish"}} -> not may_publish?
      %{config: %{event: "kind_action", value: %{key: key}}} -> key in hidden
      _command -> false
    end)
  end

  @doc """
  What a `{module, function}` of a top bar control is handed: the editor's ctx (`ctx/3`) with the
  session and the kind's live overlay, read from the page's assigns.
  """
  @spec action_ctx(map()) :: map()
  def action_ctx(%{session: session} = assigns) do
    assigns[:current_user]
    |> ctx(%{"id" => session.resource_id}, session.token)
    |> Map.merge(%{session: session, overlay: assigns[:overlay] || %{}})
  end

  @doc """
  The keys of the kind's top bar actions this person does not see: each one whose `shown` answers
  anything but `true` when asked with `ctx` (`action_ctx/1`). The bar does not draw them, the ⌘K
  palette leaves them out and a press on one is refused. An action without `shown` is always seen.
  """
  @spec hidden_actions([map()], map()) :: [String.t()]
  def hidden_actions(topbar, ctx) do
    for %{config: %{shown: {module, function}}} = action <- topbar,
        apply(module, function, [ctx]) != true,
        do: action.key
  end

  defp found({:ok, kind}), do: {:ok, kind}
  defp found(:error), do: {:error, :unknown}

  defp allowed(kind, actor) do
    case Kind.allowed?(kind, actor) do
      true -> :ok
      false -> {:error, :forbidden}
    end
  end

  defp canvas(kind) do
    case Canvas.fetch(Info.editor_canvas!(kind)) do
      {:ok, canvas} -> {:ok, canvas}
      :error -> {:error, :no_canvas}
    end
  end

  defp load(kind, actor, params),
    do: kind |> Info.editor_document!() |> apply(:load, [ctx(actor, params, nil)])

  @doc "What a kind's document callbacks are handed: the actor, the site, the id, the address, the token."
  @spec ctx(map() | nil, map(), String.t() | nil) :: map()
  def ctx(actor, params, token) do
    %{
      actor: actor,
      site_id: actor && actor.site_id,
      id: params["id"],
      params: params,
      token: token
    }
  end

  defp session(socket, kind, canvas, actor, params, loaded) do
    attrs = %{
      kind: kind,
      document_module: canvas.document_module(),
      resource_id: params["id"],
      site_id: actor.site_id,
      actor_id: actor.id,
      document: loaded.document,
      view: params["view"],
      views: kind |> KindParts.views(actor) |> Enum.map(& &1.key),
      meta: Map.get(loaded, :meta, %{}),
      saved_at: loaded[:saved_at],
      stamp: loaded[:stamp]
    }

    case connected?(socket) do
      false -> opened(DocumentSession.build(attrs))
      true -> resumed(kind, attrs, actor, params)
    end
  end

  defp opened({:ok, session}), do: {:ok, session, nil}
  defp opened({:error, reason}), do: {:error, reason}

  defp resumed(kind, attrs, actor, params) do
    with {:ok, session} <-
           DocumentSession.resume(Info.editor_key!(kind), attrs.resource_id, attrs.actor_id),
         {:newer, token} <- compared(session, attrs) do
      Keeper.turn(token, fn -> read_again(token, kind, attrs, actor, params) end)
    else
      {:same, session} -> {:ok, session, nil}
      :error -> opened(DocumentSession.open(attrs))
    end
  end

  # THE RECORD WAS READ BEFORE THE SESSION, so a save that ended in between makes the older one of
  # the two look newer. Only when they differ are both read again, in the session's own turn, where
  # no save runs: what differs then was written by someone else.
  defp read_again(token, kind, attrs, actor, params) do
    with {:ok, session} <- DocumentSession.fetch(token),
         {:ok, loaded} <- load(kind, actor, params) do
      now = %{document: loaded.document, saved_at: loaded[:saved_at], stamp: loaded[:stamp]}
      caught_up(session, Map.merge(attrs, now), catch_up(actor, params))
    else
      :error -> opened(DocumentSession.open(attrs))
      {:error, reason} -> {:error, reason}
    end
  end

  # What the catch-up's replace is checked with: the admin whose session it is, and `catch_up`,
  # which tells the kind's `check/3` that the document is one the record already holds, so a
  # rule of who may write a part (a script only its writers) does not refuse what is already saved.
  defp catch_up(actor, params),
    do: [actor: actor, params: %{"id" => params["id"]}, catch_up: true]

  # A SESSION LEFT OPEN CATCHES UP WITH THE RECORD. An admin's session outlives their page, so
  # whoever saved the record after this session's last save (another admin, once this one left)
  # wrote a newer draft than the one the session holds. A session with nothing unsaved takes the
  # record's document; one with unsaved changes takes it as one undo step, so Undo brings the
  # admin's own back and nothing is lost either way. The kind says which draft the record holds
  # with `load/1`'s `stamp` (another one than the session's is newer), or when it was written with
  # `saved_at`; without either the session goes on as it was. A catch-up refused anyway leaves the
  # session as it was and answers why, so the page says it instead of refusing every save after.
  defp caught_up(session, attrs, opts) do
    case compared(session, attrs) do
      {:same, session} -> {:ok, session, nil}
      {:newer, _token} -> newer(session, attrs, opts)
    end
  end

  defp compared(%{stamp: kept} = session, %{stamp: written}) when written != nil,
    do: said_newer(written != kept, session)

  defp compared(%{saved_at: %DateTime{} = kept} = session, %{saved_at: %DateTime{} = written}),
    do: said_newer(DateTime.after?(written, kept), session)

  defp compared(session, _attrs), do: {:same, session}

  defp said_newer(true, session), do: {:newer, session.token}
  defp said_newer(false, session), do: {:same, session}

  defp newer(%{dirty?: false} = session, attrs, _opts) do
    with {:ok, document} <- session.document_module.cast(attrs.document) do
      opened(DocumentSession.adopt(session.token, document, written(attrs)))
    end
  end

  # The record's stamp is taken only once its document is in place, so no save between the two
  # writes the older document under the newer stamp.
  defp newer(%{document: %Graph{}} = session, attrs, opts) do
    with {:ok, replaced} <-
           DocumentSession.apply_ops(
             session.token,
             [%{"kind" => "replace", "graph" => attrs.document}],
             gettext("Took the newer saved draft"),
             opts
           ),
         {:ok, stamped} <-
           DocumentSession.adopt(replaced.token, replaced.document, written(attrs)) do
      {:ok, stamped, nil}
    else
      {:error, reason} -> {:ok, session, behind_said(reason)}
    end
  end

  defp newer(session, _attrs, _opts), do: {:ok, session, nil}

  defp behind_said(reason),
    do:
      gettext(
        "Someone saved a newer draft, and it could not be brought in beside your unsaved changes: {$reason} Saving stays refused until it is.",
        reason: refused(reason)
      )

  defp behind(socket, nil), do: socket
  defp behind(socket, said), do: put_flash(socket, :error, said)

  defp written(written), do: [saved_at: written.saved_at, stamp: written.stamp]

  defp mounted(socket, kind, canvas, actor, loaded, session) do
    if connected?(socket) do
      DocumentSession.subscribe(session.token)
      EditorSession.subscribe(record(session))
      Presence.join(record(session), actor)
      Events.session_opened(session)
      follow(kind, ctx(actor, %{"id" => session.resource_id}, session.token))
    end

    single? = Info.editor_editing!(kind) == :single

    rails = KindParts.rails(kind, actor, DocumentSession.record_site(session))

    {stage, may_publish?} =
      KindPublish.staged(kind, ctx(actor, %{"id" => session.resource_id}, session.token))

    socket
    |> assign(:kind_host, %{
      kind: kind,
      canvas: canvas,
      loaded: loaded,
      path: nil,
      rails: rails,
      commands: KindParts.commands(kind, actor),
      toolbar: KindParts.toolbar(kind, actor),
      topbar: KindParts.topbar(kind),
      palette: KindParts.palette(kind, ctx(actor, %{"id" => session.resource_id}, nil)),
      views: KindParts.views(kind, actor),
      sheet_tabs: KindParts.sheet_tabs(kind, actor),
      context_actions: KindParts.context_actions(kind, actor),
      goto: Shell.goto_targets(actor)
    })
    |> assign(:page_title, loaded.title)
    |> assign(:editors, [])
    |> assign(agent_working: %{}, agent_seen: %{}, agent_clock?: false)
    |> assign(agent_idle: %{}, agent_recent: [], agent_about: nil)
    |> assign(:agent_now, DateTime.utc_now())
    |> assign(:findings, [])
    |> assign(:rail, %{tab: first_tab(rails.right), hidden?: rails.right == [], width: 300})
    |> assign(:command_open, false)
    |> assign(:command_query, "")
    |> assign(:window, nil)
    |> assign(:focus_field, nil)
    |> assign(toast_undo: nil, toast_action: nil)
    |> assign(:keeping?, false)
    |> assign(:save_error, nil)
    |> assign(
      :hold,
      Map.merge(KindHold.fresh(), %{
        single?: single?,
        holder: nil,
        mine?: not single? or not connected?(socket),
        idle: nil,
        yielded?: false
      })
    )
    |> assign(:who_open?, false)
    |> assign(:picked, nil)
    |> assign(:clip, nil)
    |> assign(:overlay, %{shown?: true})
    |> assign(:palette_tab, nil)
    |> assign(:palette_query, "")
    |> assign(sheet: nil, sheet_entry: nil)
    |> assign(:tree, %{filter: "", collapsed: []})
    |> assign(:code_drawer?, false)
    |> assign(:looking, nil)
    |> assign(:preview, nil)
    |> assign(:shortcuts?, false)
    |> assign(:frozen, nil)
    |> assign(:left_tab, nil)
    |> assign(:left_hidden?, false)
    |> assign(:left_width, Info.chrome_left_width!(kind) |> pane_width())
    |> assign(:inspector_dot?, false)
    |> assign(:code_state, %{findings: [], said: nil, leave: nil, round: 0, typed_in: nil})
    |> assign(:part_state, %{findings: [], round: 0, said: nil})
    |> assign(:address_choice, nil)
    |> assign(:stage, stage)
    |> assign(:may_publish?, may_publish?)
    |> assign(:own, %{
      selection: session.selection,
      view: session.view,
      zoom: session.zoom,
      chosen_at: nil
    })
    |> put_session(session)
    |> assign(:readdress?, false)
    |> Windows.attach(closed: &window_closed/2)
    |> Leave.attach()
    |> attach_hook(:kind_host, :handle_params, &readdressed(handle_params(&1, &2, &3)))
    |> attach_hook(:kind_host, :handle_event, &readdressed(handle_event(&1, &2, &3)))
    |> attach_hook(:kind_host, :handle_info, &readdressed(handle_info(&1, &2)))
    |> attach_hook(:kind_host, :handle_async, &readdressed(handle_async(&1, &2, &3)))
    |> attach_hook(:kind_host, :after_render, &relocked/1)
    |> agents(actor)
    |> held()
    |> relocked()
  end

  # THE ASSISTANT TAB'S SWITCH for the record (`MishkaCmsBuilder.AgentAccess`), redrawn when anyone
  # turns it, and the agents connected now among everyone with the record open. The record's site is
  # the one the kind's `load/1` names in its meta, so a master on another site's record turns the
  # switch on for that site and reads that site's connect entries.
  defp agents(%{assigns: %{session: session}} = socket, actor) do
    if connected?(socket),
      do: Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, AgentAccess.topic(session.resource_id))

    PageAgents.assign_card(socket, agent_section(session), agent_record(session), actor)
  end

  defp agent_section(session), do: {:kind, session.section}

  defp agent_record(session),
    do: %{id: session.resource_id, site_id: DocumentSession.record_site(session)}

  # The kind's own topics, and the first overlay message once the page is connected.
  defp follow(kind, ctx) do
    document = Info.editor_document!(kind)

    if function_exported?(document, :topics, 1),
      do: Enum.each(document.topics(ctx), &Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, &1))

    if function_exported?(document, :overlay, 3), do: send(self(), {:kind_overlay, :opened})
  end

  # A `:single` kind: the first editor to arrive holds the record, the rest watch the holder's
  # session and take it over when the holder leaves or goes idle.
  defp held(%{assigns: %{hold: %{single?: false}}} = socket), do: socket

  defp held(socket) do
    case connected?(socket) do
      true ->
        session = socket.assigns.session

        Phoenix.PubSub.subscribe(
          MishkaCmsCore.PubSub,
          Hold.topic(session.section, session.resource_id)
        )

        claim(socket)

      false ->
        socket
    end
  end

  defp claim(%{assigns: %{session: session}} = socket) do
    actor = socket.assigns[:current_user]

    case Hold.claim(
           session.section,
           session.resource_id,
           %{actor_id: actor.id, token: session.token, since: System.system_time(:second)},
           session.site_id
         ) do
      :ok ->
        socket
        |> adopt_from(socket.assigns.hold.holder, :settled)
        |> update(
          :hold,
          &%{&1 | holder: nil, mine?: true, yielded?: false, asking: nil, offer: nil}
        )
        |> hold_since()
        |> reselected()
        |> written_here()
        |> idle_soon()
        |> relocked()

      {:held, pid, holder} ->
        Process.monitor(pid)
        DocumentSession.subscribe(holder.token)
        take_back(pid, holder, actor, socket.assigns.hold)

        socket
        |> update(:hold, &%{&1 | holder: holder, mine?: false, asked: nil})
        |> unwindowed()
        |> adopt_from(holder)
        |> relocked()
    end
  end

  # THE CODE OF A PAGE THAT TAKES THE HOLD IS WRITTEN IN. A page opened on `view=code` drew its box
  # read-only, before it held the draft, and a drawn box keeps what it was made with
  # (`phx-update="ignore"`), so its round goes up and a new one is drawn. The drawer of one part's
  # code likewise. A box already written in stays, with what is typed in it.
  defp written_here(socket) do
    socket
    |> new_box(:code_view, :code_state, {:from_code, 3})
    |> new_box(:part_code, :part_state, {:from_part_code, 4})
    |> coded()
  end

  defp new_box(socket, view, state, {callback, arity}) do
    case Map.get(socket.assigns[view], :writable?) == false and
           writes_code?(socket, callback, arity) and
           is_nil(socket.assigns[state][:typed_in]) do
      true -> update(socket, state, &%{&1 | round: &1.round + 1})
      false -> socket
    end
  end

  # The page that holds the draft has held it since it claimed it; a claim it already held keeps
  # the time the registry has.
  defp hold_since(%{assigns: %{session: session}} = socket) do
    case Hold.holder(session.section, session.resource_id) do
      {_pid, %{since: since}} -> update(socket, :hold, &%{&1 | since: since})
      _other -> socket
    end
  end

  # A PAGE THAT TAKES THE HOLD EDITS WHAT IT SHOWS. An admin's pages of one record share one
  # session, so another page of theirs choosing something (or nothing) changed this page's choice
  # while it watched; taking the hold ("Edit here") chooses again what this page's address names.
  defp reselected(%{assigns: %{hold: %{mine?: true}, address_choice: choice}} = socket)
       when choice != nil do
    case socket.assigns.session.selection do
      ^choice ->
        socket

      _other ->
        chose(socket, selection: choice)
    end
  end

  defp reselected(socket), do: socket

  # THE SAME ADMIN TAKES THEIR OWN HOLD BACK, SILENTLY: a reload, or a page that came back after the
  # server restarted, finds the record held by this admin's own older page. That page is asked to
  # let go (`:kind_hold_yield`) and answers `:kind_hold_yielded` once it has; this page then claims
  # it and edits on from the older page's document. A page that let go stays watching until its
  # admin presses "Edit here", so two tabs never pass the hold back and forth.
  defp take_back(pid, %{actor_id: id}, %{id: id}, %{yielded?: false}),
    do: send(pid, {:kind_hold_yield, self()})

  defp take_back(_pid, _holder, _actor, _hold), do: :ok

  # TAKING OVER STARTS FROM WHAT THE HOLDER LEFT: its session's document becomes this one's, with
  # its draft stamp, so the first save here descends from the holder's last. A watcher follows the
  # holder as it is now; the page taking over (`:settled`) first waits for the holder's write still
  # running, so it takes the stamp that write settled.
  defp adopt_from(socket, holder, read \\ :now)

  defp adopt_from(socket, %{token: token}, read) do
    with {:ok, held} <- held_session(token, read),
         {:ok, session} <-
           DocumentSession.adopt(socket.assigns.session.token, held.document, written(held)) do
      put_session(socket, session)
    else
      _gone -> socket
    end
  end

  defp adopt_from(socket, nil, _read), do: socket

  defp held_session(token, :now), do: DocumentSession.fetch(token)
  defp held_session(token, :settled), do: Keeper.fetch(token, DocumentSession)

  # THE HOLDER GOES IDLE AFTER THE KIND'S `hold_idle`: each change starts the clock again.
  defp idle_soon(%{assigns: %{hold: %{single?: true, mine?: true}, session: session}} = socket) do
    ref = make_ref()
    Process.send_after(self(), {:kind_hold_idle, ref}, Info.editor_hold_idle!(session.kind))
    update(socket, :hold, &%{&1 | idle: ref})
  end

  defp idle_soon(socket), do: socket

  # Everyone with the record open meets on one presence topic, whichever session each one has.
  defp record(session), do: DocumentSession.record_key(session)

  defp refuse(socket, :forbidden) do
    socket
    |> put_flash(:error, gettext("You do not have permission to open this editor."))
    |> redirect(to: "/admin/dashboard")
  end

  defp refuse(socket, {reason, back}) when is_binary(reason) and is_binary(back) do
    socket
    |> put_flash(:error, reason)
    |> redirect(to: local(back))
  end

  defp refuse(socket, reason) do
    socket
    |> put_flash(:error, refusal(reason))
    |> redirect(to: "/admin/dashboard")
  end

  defp local("//" <> _host), do: "/admin/dashboard"
  defp local("/\\" <> _host), do: "/admin/dashboard"
  defp local("/" <> _rest = path), do: path
  defp local(_elsewhere), do: "/admin/dashboard"

  defp refusal(:unknown), do: gettext("There is no editor at that address.")
  defp refusal(:no_canvas), do: gettext("This editor's canvas is not installed.")
  defp refusal(:not_found), do: gettext("That could not be opened — it may have been deleted.")
  defp refusal(reason) when is_binary(reason), do: reason
  defp refusal(_reason), do: gettext("That could not be opened.")

  defp first_tab([%{key: key} | _rest]), do: key
  defp first_tab([]), do: nil

  defp put_session(socket, stored) do
    {own, mine} = owned(socket, stored)
    session = shown(socket, mine)
    scene = scene(socket, session)

    socket
    |> assign(:own, own)
    |> assign(:scene, scene)
    |> assign(:session, session)
    |> assign(:editors, editors(socket, session))
    |> assign(:findings, kept_findings(socket, session, scene))
    |> assign(:marks, kept_marks(socket, session))
    |> keep()
    |> assign(:code, code(socket, session))
    |> coded()
  end

  # WHAT IS CHOSEN, THE VIEW AND THE ZOOM ARE THE PAGE'S OWN (`@own`). An admin's pages of one
  # record share one session, so the session keeps the document and its history, and each page
  # keeps what it shows: a press, a view switch or a zoom in one tab never moves another. A page
  # takes the session's choice only when it made it (`chosen.page`): a change of its own that chose
  # what it made, or `DocumentSession.select/3` from its process (a kind's form). Its own choice
  # is dropped when a change took the part away.
  defp owned(%{assigns: %{own: own}}, stored) do
    {selection, at} =
      case stored.chosen do
        %{page: page, selection: chosen, at: at} when page == self() and at != own.chosen_at ->
          {chosen, at}

        _other ->
          {valid(stored, own.selection), own.chosen_at}
      end

    own = %{own | selection: selection, chosen_at: at}
    {own, %{stored | selection: selection, view: own.view, zoom: own.zoom}}
  end

  defp chose(%{assigns: %{own: own, session: session}} = socket, changes) do
    next = assign(socket, :own, Enum.into(changes, own))

    case DocumentSession.fetch(session.token) do
      {:ok, stored} -> put_session(next, stored)
      :error -> put_session(next, session)
    end
  end

  defp shown(%{assigns: %{looking: %{document: document}}}, session),
    do: %{session | document: document}

  defp shown(_socket, session), do: session

  # A box that is gone with its view holds nothing typed any more.
  defp coded(%{assigns: %{session: %{view: view}, code_state: %{typed_in: text}}} = socket)
       when view != :code and is_binary(text),
       do: code_typed(socket, false)

  defp coded(%{assigns: %{session: session, kind_host: %{kind: kind}}} = socket) do
    language = Info.editor_code!(kind)[:language] || "text"

    socket
    |> assign(:code_view, %{
      text: socket.assigns.code || "",
      typed_in: socket.assigns.code_state.typed_in,
      language: language,
      writable?: writes_code?(socket, :from_code, 3),
      findings: socket.assigns.code_state.findings,
      said: socket.assigns.code_state.said,
      round: socket.assigns.code_state.round,
      name: Info.editor_key!(kind)
    })
    |> assign(:part_code, part_code(socket, session, language))
  end

  defp part_code(%{assigns: %{code_drawer?: false}}, _session, language),
    do: %{open?: false, target: nil, text: nil, language: language}

  defp part_code(socket, %{selection: target} = session, language) do
    document = Info.editor_document!(session.kind)

    text =
      with {_type, _id} <- target,
           true <- function_exported?(document, :part_code, 3),
           {:ok, text} <- document.part_code(target, plain(session), session_ctx(socket, session)) do
        text
      else
        _none -> nil
      end

    %{
      open?: true,
      target: target,
      text: text,
      language: language,
      writable?: writes_code?(socket, :from_part_code, 4),
      findings: socket.assigns.part_state.findings,
      round: socket.assigns.part_state.round,
      label: part_label(session, target),
      said: said_of(socket.assigns.part_state.said, target)
    }
  end

  defp part_label(%{document_module: module, document: document}, {_type, id}),
    do: module.label(document, id)

  defp part_label(_session, nil), do: nil

  defp said_of({target, said}, target), do: said
  defp said_of(_said, _target), do: nil

  defp writes_code?(%{assigns: assigns}, callback, arity) do
    document = Info.editor_document!(assigns.kind_host.kind)

    Info.editor_code!(assigns.kind_host.kind)[:write] == true and
      function_exported?(document, callback, arity) and assigns.hold.mine? and
      is_nil(assigns.looking) and is_nil(assigns.preview)
  end

  # What the canvas draws from, worked out again only when the document changed.
  defp scene(%{assigns: %{session: %{document: document}, scene: scene}}, %{document: document}),
    do: scene

  defp scene(%{assigns: %{kind_host: %{canvas: canvas}}}, session) do
    case function_exported?(canvas, :scene, 2) do
      true -> canvas.scene(session.document, session.kind)
      false -> nil
    end
  end

  defp code(socket, %{view: :code, kind: kind} = session),
    do:
      kind
      |> Info.editor_document!()
      |> apply(:code, [plain(session), session_ctx(socket, session)])

  defp code(_socket, _session), do: nil

  defp session_ctx(socket, session),
    do: ctx(socket.assigns[:current_user], %{"id" => session.resource_id}, session.token)

  # What is wrong: the kind's own problems, then what the canvas could not draw (an edge with an
  # end that has no box, `MishkaCmsBuilder.Graph.Scene.problems/2`).
  defp findings(socket, %{kind: kind} = session, scene) do
    document = plain(session)
    ctx = session_ctx(socket, session)

    case KindReading.problems(kind, document, ctx) do
      {:ok, problems} ->
        KindAudit.findings(
          kind,
          problems ++ drawn_problems(scene, session.document),
          document,
          ctx
        )

      :error ->
        [KindReading.finding()]
    end
  end

  # THE AUDIT IS WORKED OUT AGAIN ONLY WHEN WHAT IT LOOKS AT CHANGED: the document, or a save
  # (whose problems the kind answered). A press that chooses a part, a zoom, a view switch or
  # another page's message keeps the findings as they are.
  defp kept_findings(
         %{assigns: %{session: %{document: document, saved_at: at}, findings: findings}},
         %{document: document, saved_at: at},
         _scene
       ),
       do: findings

  defp kept_findings(socket, session, scene), do: findings(socket, session, scene)

  defp drawn_problems(%Scene{} = scene, %Graph{} = graph), do: Scene.problems(scene, graph)
  defp drawn_problems(_scene, _document), do: []

  # The kind's marks are asked again only when the document changed, as the scene is: a press that
  # chooses a part, a zoom, a pan or a view switch keeps them.
  defp kept_marks(
         %{assigns: %{session: %{document: document}, marks: marks}},
         %{document: document}
       ),
       do: marks

  defp kept_marks(socket, %{kind: kind} = session),
    do: KindReading.marks(kind, plain(session), session_ctx(socket, session))

  defp editors(socket, session) do
    case connected?(socket) do
      true ->
        Presence.others(
          record(session),
          socket.assigns[:current_user],
          socket.assigns[:editors] || []
        )

      false ->
        []
    end
  end

  @doc false
  def handle_params(params, uri, socket) do
    first? = is_nil(socket.assigns.kind_host.path)

    next =
      socket
      |> update(:kind_host, &%{&1 | path: URI.parse(uri).path})
      |> assign(:address_choice, from_address(socket.assigns.session.kind, params))
      |> viewed(params)
      |> selected(params, first?)
      |> left_from_address(params["left"])

    {:halt, next}
  end

  defp view_keys(socket), do: Enum.map(socket.assigns.kind_host.views, & &1.key)

  defp viewed(%{assigns: %{session: session}} = socket, params) do
    view = DocumentSession.view(session.kind, params["view"], view_keys(socket))

    case view == session.view do
      false -> chose(socket, view: view)
      true -> socket
    end
  end

  # An address that names what is chosen opens the rail tab for it, on the page's first load as
  # when the address changes.
  defp selected(%{assigns: %{session: session}} = socket, params, first?) do
    selection = from_address(session.kind, params)

    chosen =
      case selection == session.selection do
        false -> chose(socket, selection: valid(session, selection))
        true -> socket
      end

    case first? or selection != session.selection do
      true -> inspected(chosen, chosen.assigns.session.selection)
      false -> chosen
    end
  end

  # The left tab the address names, when the panel has it; else the one already open, else the
  # panel's first (the Library, or the Inspector when the kind has no library).
  defp left_from_address(socket, named) do
    keys = KindParts.left_keys(socket.assigns.kind_host.palette, socket.assigns.kind_host.rails)

    tab =
      cond do
        named in keys -> named
        socket.assigns.left_tab in keys -> socket.assigns.left_tab
        true -> List.first(keys)
      end

    assign(socket, :left_tab, tab)
  end

  defp valid(_session, nil), do: nil

  defp valid(%{document_module: module, document: document}, {_type, id} = selection) do
    case module.selection(document, id) do
      ^selection -> selection
      _other -> nil
    end
  end

  # What is chosen, read from the address under the kind's own names for it.
  defp from_address(kind, params) do
    names = Info.editor_selection_params!(kind)

    Enum.find_value([:node, :container, :edge], fn type ->
      case params[names[type]] do
        id when is_binary(id) and id != "" -> {type, id}
        _none -> nil
      end
    end)
  end

  @doc false
  def handle_event("select", %{"type" => type, "id" => id} = params, socket)
      when type in @selectable do
    {:halt, next} = select(socket, {String.to_existing_atom(type), id})
    {:halt, focused(next, params["field"])}
  end

  def handle_event("select", %{"on" => "canvas"}, socket) do
    {:halt, next} = select(socket, nil)
    {:halt, library_opened(next)}
  end

  def handle_event("select", _params, socket), do: select(socket, nil)

  def handle_event("set_view", %{"view" => view}, socket) do
    next =
      socket
      |> chose(view: DocumentSession.view(socket.assigns.session.kind, view, view_keys(socket)))
      |> patched()

    {:halt, next}
  end

  def handle_event("set_view", %{"value" => view}, socket) when view != "",
    do: handle_event("set_view", %{"view" => view}, socket)

  def handle_event("set_rail_tab", %{"tab" => tab}, socket),
    do: {:halt, socket |> update(:rail, &%{&1 | tab: tab, hidden?: false}) |> kept_panes()}

  def handle_event("toggle_rail", _params, socket),
    do: {:halt, socket |> update(:rail, &%{&1 | hidden?: not &1.hidden?}) |> kept_panes()}

  def handle_event("resize", %{"panel" => "kind-drawer"}, socket), do: {:halt, socket}

  def handle_event("resize", %{"panel" => "left", "value" => value}, socket)
      when is_integer(value),
      do: {:halt, socket |> assign(:left_width, pane_width(value)) |> kept_panes()}

  def handle_event("resize", %{"value" => value}, socket) when is_integer(value),
    do: {:halt, socket |> update(:rail, &%{&1 | width: pane_width(value)}) |> kept_panes()}

  def handle_event("clip_restore", %{"token" => token}, socket),
    do: {:halt, kept_clip(socket, token)}

  def handle_event("panes", params, socket) when is_map(params),
    do: {:halt, restore_panes(socket, params)}

  def handle_event("toggle_command", %{"open" => false}, socket),
    do: {:halt, assign(socket, :command_open, false)}

  def handle_event("toggle_command", _params, socket),
    do: {:halt, assign(socket, command_open: not socket.assigns.command_open, command_query: "")}

  def handle_event("command_query", %{"value" => value}, socket),
    do: {:halt, assign(socket, :command_query, value)}

  def handle_event("command_run", %{"value" => query}, socket) when is_binary(query) do
    %{commands: commands, goto: goto} = socket.assigns.kind_host
    hidden = hidden_actions(socket.assigns.kind_host.topbar, action_ctx(socket.assigns))
    shown = commands(commands, socket.assigns.may_publish?, hidden)
    {:halt, run_first(socket, Shell.first_match(shown, goto, String.trim(query)))}
  end

  def handle_event("shortcut", %{"key" => "command"}, socket),
    do: {:halt, assign(socket, command_open: true, command_query: "")}

  def handle_event("shortcut", %{"key" => "escape"} = params, socket),
    do: {:halt, socket |> assign(:command_open, false) |> leaving(params, &drop_window/1)}

  def handle_event("shortcut", %{"key" => key}, socket) when key in ~w(undo redo),
    do: step(socket, key)

  def handle_event("shortcut", %{"key" => "delete"}, socket),
    do: canvas_event(socket, "remove", %{})

  def handle_event("shortcut", %{"key" => "fit"}, socket),
    do: {:halt, press(socket, %{run: :fit})}

  def handle_event("shortcut", %{"key" => "save"}, socket),
    do: handle_event("draft_save_as", %{}, socket)

  def handle_event("shortcut", %{"key" => "code"}, socket),
    do: handle_event("toggle_code", %{}, socket)

  def handle_event("shortcut", %{"key" => "preview"}, socket),
    do: handle_event("preview_toggle", %{}, socket)

  def handle_event("shortcut", %{"key" => "help"}, socket),
    do: {:halt, assign(socket, shortcuts?: true, command_open: false)}

  def handle_event("shortcut", %{"key" => "find"}, socket) do
    next =
      socket
      |> update(:rail, &%{&1 | tab: "layers", hidden?: false})
      |> kept_panes()
      |> push_event("pb:focus", %{to: "[data-kind-find]"})

    {:halt, next}
  end

  def handle_event("shortcut", %{"key" => "paste", "clip_token" => token} = params, socket),
    do: canvas_event(kept_clip(socket, token), "graph_paste", Map.delete(params, "clip_token"))

  def handle_event("shortcut", %{"key" => key} = params, socket)
      when is_map_key(@canvas_keys, key),
      do: canvas_event(socket, @canvas_keys[key], params)

  def handle_event("shortcut", _params, socket), do: {:halt, socket}

  def handle_event("close_shortcuts", _params, socket),
    do: {:halt, assign(socket, :shortcuts?, false)}

  def handle_event("set_left_tab", %{"tab" => tab}, socket) when is_binary(tab) do
    next =
      socket
      |> left_from_address(tab)
      |> assign(:left_hidden?, false)
      |> seen_inspector()
      |> kept_panes()
      |> patched()

    {:halt, next}
  end

  def handle_event("toggle_left", _params, socket),
    do: {:halt, socket |> update(:left_hidden?, &(not &1)) |> kept_panes()}

  def handle_event(direction, _params, socket) when direction in ~w(undo redo),
    do: step(assign(socket, :command_open, false), direction)

  def handle_event("view_" <> view, _params, socket),
    do: handle_event("set_view", %{"view" => view}, assign(socket, :command_open, false))

  def handle_event("kind_action", %{"key" => key}, socket) do
    %{toolbar: toolbar, topbar: topbar} = socket.assigns.kind_host
    hidden = hidden_actions(topbar, action_ctx(socket.assigns))

    case Enum.find(toolbar ++ topbar, &(&1.key == key and &1.key not in hidden)) do
      nil -> {:halt, socket}
      action -> {:halt, press(socket, action)}
    end
  end

  def handle_event("close_window", params, socket),
    do: {:halt, leaving(socket, params, &drop_window/1)}

  def handle_event("toast_action", _params, %{assigns: %{toast_action: %{} = action}} = socket) do
    next =
      socket
      |> assign(:toast_action, nil)
      |> clear_flash(elem(action.toast, 0))
      |> outcome(action.answer)

    {:halt, next}
  end

  def handle_event("toast_action", _params, socket), do: {:halt, socket}

  def handle_event("hold_who", _params, socket), do: {:halt, assign(socket, :who_open?, true)}

  def handle_event("hold_who_close", _params, socket),
    do: {:halt, assign(socket, :who_open?, false)}

  def handle_event("hold_hand", %{"id" => id}, socket), do: {:halt, KindHold.hand(socket, id)}
  def handle_event("hold_ask", _params, socket), do: {:halt, KindHold.ask(socket)}
  def handle_event("hold_keep", _params, socket), do: {:halt, KindHold.keep(socket)}
  def handle_event("hold_take", _params, socket), do: {:halt, KindHold.take(socket)}
  def handle_event("hold_refuse", _params, socket), do: {:halt, KindHold.refuse(socket)}

  def handle_event("claim_hold", _params, socket) do
    before = socket.assigns.session.selection

    next =
      socket
      |> update(:hold, &%{&1 | yielded?: false})
      |> claim()
      |> addressed(before)

    {:halt, next}
  end

  def handle_event("toggle_agents", _params, %{assigns: %{session: session}} = socket) do
    case may_change(socket) do
      :ok -> {:halt, PageAgents.toggle(socket, agent_section(session), agent_record(session))}
      {:error, refused} -> {:halt, refused}
    end
  end

  def handle_event("agent_connect", params, socket),
    do: {:halt, PageAgents.connect_event(socket, params)}

  def handle_event("agent_card_answer", params, socket),
    do: {:halt, PageAgents.answer_card(socket, params)}

  def handle_event("agent_card_note", params, socket),
    do: {:halt, PageAgents.note_card(socket, params)}

  def handle_event("agent_about", params, socket),
    do: {:halt, PageAgents.about(socket, params)}

  def handle_event(event, _params, %{assigns: %{hold: %{mine?: false}}} = socket)
      when event in ~w(pick_entry add_entry),
      do: {:halt, watching(socket)}

  # PICK AND DROP: a press on a library entry picks it, a press on a container puts it there, and
  # a second press on the entry puts it down again. Dragging it onto a container does both at once.
  # With no container on the canvas yet there is none to press, so the entry is added at once,
  # where the kind puts it.
  def handle_event(
        "pick_entry",
        %{"key" => key},
        %{assigns: %{session: %{document: %{containers: []}}}} = socket
      ),
      do: {:halt, socket |> add(key, nil) |> assign(:picked, nil)}

  def handle_event("pick_entry", %{"key" => key}, socket),
    do: {:halt, update(socket, :picked, &if(&1 == key, do: nil, else: key))}

  def handle_event("graph_place_picked", %{"container" => container}, socket),
    do: {:halt, socket |> add(socket.assigns.picked, container) |> assign(:picked, nil)}

  def handle_event("graph_drop", %{"entry" => key} = params, socket),
    do: {:halt, socket |> add(key, Map.delete(params, "entry")) |> assign(:picked, nil)}

  def handle_event("unpick_entry", _params, socket), do: {:halt, assign(socket, :picked, nil)}

  def handle_event("add_entry", %{"key" => key}, socket), do: {:halt, add(socket, key, nil)}

  def handle_event("graph_zoom", %{"step" => step}, socket) when step in ["1", "-1"],
    do: {:halt, zoomed(socket, String.to_integer(step))}

  def handle_event("graph_zoom", %{"step" => _made_up}, socket), do: {:halt, socket}

  def handle_event("graph_zoom", %{"zoom" => zoom}, socket) when is_integer(zoom),
    do: {:halt, chose(socket, zoom: in_range(socket.assigns.session.kind, zoom))}

  def handle_event("graph_fit", _params, socket), do: {:halt, press(socket, %{run: :fit})}

  def handle_event("open_sheet", %{"tab" => tab} = params, socket)
      when is_binary(tab) and tab != "",
      do: {:halt, open_sheet(socket, tab, params["entry"])}

  def handle_event("open_sheet", _params, socket),
    do: {:halt, open_sheet(socket, "history", nil)}

  def handle_event("close_sheet", params, socket),
    do: {:halt, leaving(socket, params, &drop_sheet/1)}

  def handle_event("toggle_code", _params, socket) do
    next =
      socket
      |> update(:code_drawer?, &(not &1))
      |> assign(:part_state, %{
        findings: [],
        round: socket.assigns.part_state.round + 1,
        said: nil
      })
      |> coded()

    {:halt, next}
  end

  def handle_event("history_go", %{"index" => index}, socket) do
    case Integer.parse(to_string(index)) do
      {at, ""} when at >= 0 -> {:halt, history_go(socket, at)}
      _bad -> {:halt, socket}
    end
  end

  def handle_event("history_go", _params, socket), do: {:halt, socket}

  def handle_event("code_download", _params, socket), do: {:halt, code_download(socket)}

  def handle_event("code_apply", %{"text" => text} = params, socket) when is_binary(text),
    do: {:halt, code_apply(socket, text, params["then"])}

  def handle_event("code_apply", _params, socket), do: {:halt, socket}

  def handle_event("code_discard", params, socket) do
    next =
      socket
      |> assign(:code_state, %{
        socket.assigns.code_state
        | findings: [],
          said: nil,
          leave: nil,
          typed_in: nil,
          round: socket.assigns.code_state.round + 1
      })
      |> coded()

    {:halt, then_view(next, params["then"])}
  end

  def handle_event("code_typed", %{"typed" => typed?}, socket) when is_boolean(typed?),
    do: {:halt, code_typed(socket, typed?)}

  def handle_event("code_typed", _params, socket), do: {:halt, socket}

  def handle_event("code_leave", %{"to" => to}, socket) when is_binary(to),
    do: {:halt, update(socket, :code_state, &%{&1 | leave: to})}

  def handle_event("code_stay", _params, socket),
    do: {:halt, update(socket, :code_state, &%{&1 | leave: nil})}

  def handle_event(
        "part_code_apply",
        %{"part_type" => type, "part_id" => id, "text" => text},
        socket
      )
      when type in @selectable and is_binary(text),
      do: {:halt, part_apply(socket, {String.to_existing_atom(type), id}, text)}

  def handle_event("part_code_apply", _params, socket), do: {:halt, socket}

  def handle_event("draft_save_as", %{"name" => name} = params, socket) when is_binary(name),
    do: {:halt, save_draft(socket, name, params["replace"])}

  def handle_event("draft_save_as", _params, socket), do: {:halt, draft_window(socket)}

  def handle_event("snapshot_look", %{"ref" => ref}, socket),
    do: {:halt, look(socket, ref)}

  def handle_event("snapshot_use", %{"ref" => ref}, socket),
    do: {:halt, use_snapshot(socket, ref)}

  def handle_event("snapshot_leave", _params, socket), do: {:halt, leave_snapshot(socket)}

  def handle_event(event, _params, socket) when event in ~w(snapshot_look snapshot_use),
    do: {:halt, socket}

  def handle_event("stage_publish", _params, socket), do: {:halt, stage_publish(socket)}

  def handle_event("preview_toggle", _params, socket), do: {:halt, preview_toggle(socket)}
  def handle_event("preview_leave", _params, socket), do: {:halt, preview_leave(socket)}

  def handle_event("tree_select", %{"type" => type, "id" => id}, socket)
      when type in @selectable,
      do: select(socket, {String.to_existing_atom(type), id})

  def handle_event("tree_filter", %{"value" => value}, socket),
    do: {:halt, update(socket, :tree, &%{&1 | filter: value})}

  def handle_event("tree_fold_all", %{"fold" => fold}, socket) when fold in ~w(fold unfold),
    do: {:halt, update(socket, :tree, &%{&1 | collapsed: folded(socket, fold)})}

  def handle_event("tree_toggle", %{"id" => id}, socket),
    do: {:halt, update(socket, :tree, &%{&1 | collapsed: toggled(&1.collapsed, id)})}

  def handle_event("audit_fix", params, socket) do
    case KindAudit.assistant_fix?(params) do
      true ->
        {:halt, assistant_shown(socket, KindAudit.ask(params, socket.assigns))}

      false ->
        {:halt, outcome(socket, context_outcome(KindAudit.fix(params, socket.assigns)))}
    end
  end

  def handle_event("ctx", %{"action" => action} = params, socket) do
    found = Enum.find(socket.assigns.kind_host.context_actions, &(&1.key == action))

    case found && offered?(socket, found, params) do
      true when is_tuple(found.run) ->
        {module, function} = found.run
        {:halt, context_run(socket, module, function, params)}

      true ->
        canvas_event(socket, "ctx", params)

      _hidden_or_unknown ->
        {:halt, socket}
    end
  end

  def handle_event(event, params, socket) do
    case Enum.find(socket.assigns.kind_host.commands, &(&1.key == event)) do
      %{run: {module, function}} ->
        apply(module, function, [host_ctx(socket)])
        {:halt, assign(socket, :command_open, false)}

      _none ->
        canvas_event(socket, event, params)
    end
  end

  defp assistant_shown(socket, :refused), do: socket

  defp assistant_shown(socket, :ok),
    do: socket |> update(:rail, &%{&1 | tab: "assistant", hidden?: false}) |> kept_panes()

  defp pane_width(value), do: value |> max(260) |> min(560)

  defp kept_panes(%{assigns: %{rail: rail} = assigns} = socket),
    do:
      push_event(socket, "pb:panes", %{
        rail_width: rail.width,
        rail_hidden: rail.hidden?,
        rail_tab: rail.tab,
        left_width: assigns.left_width,
        left_hidden: assigns.left_hidden?
      })

  defp restore_panes(%{assigns: %{rail: rail} = assigns} = socket, params) do
    right = assigns.kind_host.rails.right

    rail = %{
      rail
      | width: kept_width(params["rail_width"], rail.width),
        hidden?: kept_flag(params["rail_hidden"], rail.hidden?),
        tab: kept_tab(right, params["rail_tab"], rail.tab)
    }

    assign(socket,
      rail: rail,
      left_width: kept_width(params["left_width"], assigns.left_width),
      left_hidden?: kept_flag(params["left_hidden"], assigns.left_hidden?)
    )
  end

  defp kept_width(value, _now) when is_integer(value), do: pane_width(value)
  defp kept_width(_value, now), do: now

  defp kept_flag(value, _now) when is_boolean(value), do: value
  defp kept_flag(_value, now), do: now

  defp kept_tab(tabs, key, now) do
    case Enum.find(tabs, &(&1.key == key)) do
      %{key: key} -> key
      nil -> now
    end
  end

  defp run_first(socket, {:command, command}) do
    {event, value} = command_event(command)
    closed = assign(socket, command_open: false, command_query: "")

    case handle_event(event, value, closed) do
      {:halt, next} -> assign(next, :command_open, false)
      {:halt, _reply, next} -> assign(next, :command_open, false)
    end
  end

  defp run_first(socket, {:goto, %{path: path}}), do: redirect(socket, to: path)
  defp run_first(socket, nil), do: socket

  defp command_event(%{config: %{event: event} = config}) when is_binary(event),
    do: {event, Map.new(config[:value] || %{}, fn {key, value} -> {to_string(key), value} end)}

  defp command_event(%{key: key}), do: {key, %{}}

  # An event the canvas type's own markup or hook pushed (`MishkaCmsBuilderWeb.Canvas.event/5`),
  # answered: the canvas's own reply, or whether its change was made.
  defp canvas_event(%{assigns: %{kind_host: %{canvas: canvas}}} = socket, event, params) do
    %{session: session, scene: scene, clip: clip} = socket.assigns
    ctx = socket |> session_ctx(session) |> Map.put(:clip, clip)

    outcome =
      function_exported?(canvas, :event, 5) && canvas.event(event, params, session, scene, ctx)

    socket
    |> answered(outcome)
    |> told_paste(event, outcome, socket)
  end

  defp told_paste({:halt, %{ok: made?}, _next} = answer, "graph_paste", outcome, socket) do
    ops =
      case outcome do
        {:all, [{:apply_all, ops, _label} | _rest]} -> ops
        {:apply_all, ops, _label} -> ops
        _refused -> []
      end

    added = Enum.frequencies_by(ops, & &1[:kind])

    :telemetry.execute(
      [:mishka_cms, :builder, :graph, :pasted],
      %{
        containers: Map.get(added, :add_container, 0),
        nodes: Map.get(added, :add_node, 0),
        edges: Map.get(added, :add_edge, 0)
      },
      Map.put(told(socket), :outcome, (made? && :pasted) || :refused)
    )

    answer
  end

  defp told_paste(answer, _event, _outcome, _socket), do: answer

  defp clip_owner(%{assigns: %{session: session} = assigns}),
    do: %{
      user_id: assigns[:current_user] && assigns.current_user.id,
      kind: session.section,
      site_id: DocumentSession.record_site(session)
    }

  defp kept_clip(socket, token) do
    case Clipboard.verify(socket.endpoint, token, clip_owner(socket)) do
      {:ok, kept} -> assign(socket, :clip, kept)
      :error -> socket
    end
  end

  defp answered(socket, outcome) when outcome in [false, :unhandled], do: {:halt, socket}

  defp answered(socket, {:clip, kept, outcome}) do
    signed = Clipboard.sign(socket.endpoint, kept, clip_owner(socket))

    socket
    |> assign(:clip, kept)
    |> kept_in_browser(signed)
    |> answered(outcome)
  end

  defp answered(socket, {:reply, reply}), do: {:halt, reply, socket}

  defp answered(socket, outcome) do
    {made?, next} = made(socket, outcome)
    {:halt, %{ok: made?}, next}
  end

  defp kept_in_browser(socket, signed) do
    case Clipboard.keepable?(signed) do
      true -> push_event(socket, "pb:clip", %{token: signed})
      false -> socket
    end
  end

  # A PRESS RUNS ONLY WHAT THE MENU OFFERED THERE: the item shows on that kind of part
  # (`KindParts.on?/2`) and its `config.shown` lets it (`KindParts.shown_for?/2`), asked again
  # here, so a made-up press never runs an item where its menu hides it.
  # Whether the item shows on the part pressed, offers there the `choice` the page sent, and the
  # `name` or `colour` the page sent is one it may run with.
  defp offered?(socket, action, params) do
    session = socket.assigns.session
    {where, id} = pressed_on(params)
    target = %{type: where, id: id, document: plain(session), ctx: session_ctx(socket, session)}

    KindParts.on?(action, where) and KindParts.shown_for?(action, target) and
      chosen?(action, target, params) and typed?(params)
  end

  # Words typed into a menu's text field are 1 to 200 characters once trimmed, and a colour
  # picked in its colour field is a `"#rrggbb"` hex value; anything else runs nothing.
  defp typed?(params) do
    Enum.all?([{"name", &named/1}, {"colour", &coloured/1}], fn {key, valid} ->
      not is_map_key(params, key) or valid.(params[key]) != nil
    end)
  end

  defp named(name) when is_binary(name) do
    case String.trim(name) do
      "" -> nil
      trimmed -> (String.length(trimmed) <= 200 && trimmed) || nil
    end
  end

  defp named(_name), do: nil

  defp coloured(colour) when is_binary(colour) do
    case MishkaCmsBuilder.Graph.Edge.hex?(String.downcase(colour)) do
      true -> String.downcase(colour)
      false -> nil
    end
  end

  defp coloured(_colour), do: nil

  defp chosen?(action, target, %{"choice" => choice}),
    do: Enum.any?(KindParts.choices(action, target), &(&1.id == choice))

  defp chosen?(_action, _target, _params), do: true

  defp pressed_on(%{"type" => type, "id" => id}) when type in @selectable,
    do: {String.to_existing_atom(type), id}

  defp pressed_on(_params), do: {:canvas, nil}

  defp context_run(socket, module, function, params) do
    session = socket.assigns.session

    answer =
      apply(module, function, [
        %{
          action: params["action"],
          target: target(params),
          choice: params["choice"],
          name: named(params["name"]),
          colour: coloured(params["colour"]),
          document: plain(session),
          ctx: session_ctx(socket, session)
        }
      ])

    outcome(socket, context_outcome(answer))
  end

  defp target(%{"type" => type, "id" => id}) when type in @selectable,
    do: {String.to_existing_atom(type), id}

  defp target(_params), do: nil

  defp context_outcome({:ops, ops, label}) when is_list(ops), do: {:apply_all, ops, label}

  defp context_outcome({:ops, ops, label, {:inspect, _part, _field} = inspect})
       when is_list(ops) do
    case context_outcome(inspect) do
      :none -> {:apply_all, ops, label}
      inspected -> {:all, [{:apply_all, ops, label}, inspected]}
    end
  end

  defp context_outcome({:window, module}), do: {:window, module}

  defp context_outcome({:window, module, params}) when is_atom(module) and is_map(params),
    do: {:window, module, params}

  defp context_outcome({:select, {type, id}} = select)
       when type in [:node, :container, :edge] and is_binary(id),
       do: select

  defp context_outcome({:inspect, {type, id}, field} = inspect)
       when type in [:node, :container, :edge] and is_binary(id) and is_binary(field) do
    case Regex.match?(~r/\A[A-Za-z][A-Za-z0-9_-]{0,119}\z/, field) do
      true -> inspect
      false -> :none
    end
  end

  defp context_outcome({:error, reason}), do: {:error, reason}
  defp context_outcome(_ok), do: :none

  defp folded(%{assigns: %{session: %{document: %Graph{containers: containers}}}}, "fold"),
    do: Enum.map(containers, & &1.id)

  defp folded(_socket, _unfold), do: []

  defp toggled(ids, id) do
    case id in ids do
      true -> List.delete(ids, id)
      false -> [id | ids]
    end
  end

  # A library entry, made into a node by the kind's `new_node/3`, put where the canvas says; or
  # the ops it answers instead, for an entry that sets something the document holds. Its ctx
  # carries the page's own choice (`:selection`), which another page's choice never replaces.
  defp add(socket, key, target) do
    %{kind_host: %{kind: kind, canvas: canvas, palette: palette}, session: session} =
      socket.assigns

    ctx = socket |> session_ctx(session) |> Map.put(:selection, session.selection)

    with %{config: entry} <- find_entry(palette, key),
         {:ok, node} <-
           kind
           |> Info.editor_document!()
           |> apply(:new_node, [entry, plain(session), ctx]) do
      outcome(socket, canvas.run({:add, node, target}, session))
    else
      {:ops, ops, label} -> outcome(socket, {:apply_all, ops, label})
      {:error, reason} -> put_flash(socket, :error, refused(reason))
      _none -> socket
    end
  end

  defp find_entry(palette, key),
    do:
      Enum.find_value(palette, fn {_tab, _label, entries} ->
        Enum.find(entries, &(&1.key == key))
      end)

  defp step(%{assigns: %{hold: %{mine?: false}}} = socket, _direction),
    do: {:halt, watching(socket)}

  defp step(%{assigns: %{frozen: why}} = socket, _direction) when is_binary(why),
    do: {:halt, put_flash(socket, :error, why)}

  defp step(socket, "undo"), do: {:halt, stepped(socket, &DocumentSession.undo/1)}

  defp step(socket, "redo"), do: {:halt, stepped(socket, &DocumentSession.redo/1)}

  defp stepped(socket, step) do
    before = socket.assigns.session.selection

    socket
    |> stored(step.(socket.assigns.session.token))
    |> addressed(before)
  end

  # A step that took away the chosen part (an undo, a step of History, taking the draft over)
  # leaves nothing chosen: the address then stops naming it.
  defp addressed(%{assigns: %{session: %{selection: selection}}} = socket, selection),
    do: socket

  defp addressed(%{assigns: %{session: %{selection: nil}}} = socket, _before),
    do: socket |> assign(:inspector_dot?, false) |> patched()

  defp addressed(socket, _before), do: patched(socket)

  # WHAT A BUTTON DOES. The zoom and the windows are the host's; what touches the document is the
  # canvas type's (`MishkaCmsBuilderWeb.Canvas.run/2`); a button a plugin added to the toolbar
  # announces `builder:canvas:toolbar:invoked`, and the plugin does its work through the token.
  defp press(socket, %{run: :toggle_overlay}),
    do: update(socket, :overlay, &Map.put(&1, :shown?, not Map.get(&1, :shown?, true)))

  defp press(socket, %{run: :zoom_in}), do: zoomed(socket, 1)
  defp press(socket, %{run: :zoom_out}), do: zoomed(socket, -1)

  defp press(socket, %{run: {kind, module}}) when kind in [:window, :drawer] do
    {_opened?, next} = opened(socket, %{module: module, as: kind})
    next
  end

  defp press(socket, %{run: nil} = action) do
    Events.toolbar_invoked(%{
      action: action.key,
      node_id: selected_id(socket.assigns.session.selection),
      token: socket.assigns.session.token
    })

    socket
  end

  defp press(socket, %{run: run}) do
    %{kind_host: %{canvas: canvas}, session: session} = socket.assigns

    case function_exported?(canvas, :run, 2) && canvas.run(run, session) do
      false -> socket
      outcome -> outcome(socket, outcome)
    end
  end

  # WHAT A CANVAS TYPE ANSWERS, made: one op or a run of them through the session's funnel, an
  # event for its hook, a refusal said in a flash, or nothing.
  defp outcome(socket, outcome) do
    {_made?, next} = made(socket, outcome)
    next
  end

  # The outcome made, and whether it was: an op refused, an error or a page that only watches is not.
  defp made(%{assigns: %{frozen: why}} = socket, {:apply, _params}) when is_binary(why),
    do: {false, put_flash(socket, :error, why)}

  defp made(%{assigns: %{frozen: why}} = socket, {:apply_all, _list, _label})
       when is_binary(why),
       do: {false, put_flash(socket, :error, why)}

  defp made(%{assigns: %{hold: %{mine?: false}}} = socket, {:apply, _params}),
    do: {false, watching(socket)}

  defp made(%{assigns: %{hold: %{mine?: false}}} = socket, {:apply_all, _list, _label}),
    do: {false, watching(socket)}

  defp made(socket, {:apply, params}),
    do:
      funnelled(
        socket,
        DocumentSession.apply_op(socket.assigns.session.token, params, op_opts(socket))
      )

  defp made(socket, {:apply_all, list, label}),
    do:
      funnelled(
        socket,
        DocumentSession.apply_ops(socket.assigns.session.token, list, label, op_opts(socket))
      )

  defp made(socket, {:push, event, payload}), do: {true, push_event(socket, event, payload)}

  defp made(socket, {:then, after_made}) when is_function(after_made, 0) do
    after_made.()
    {true, socket}
  end

  defp made(socket, {:window, module}), do: made(socket, {:window, module, %{}})

  defp made(socket, {:all, outcomes}) do
    Enum.reduce_while(outcomes, {true, socket}, fn outcome, {true, acc} ->
      case made(acc, outcome) do
        {true, next} -> {:cont, {true, next}}
        {false, next} -> {:halt, {false, next}}
      end
    end)
  end

  defp made(socket, {:window, module, params}),
    do: opened(socket, %{module: module, as: :window, params: params})

  defp made(socket, {:select, selection}) do
    before = socket.assigns.session.selection

    next =
      socket
      |> chose(selection: valid(socket.assigns.session, selection))
      |> chosen_after(before)

    {true, next}
  end

  defp made(socket, {:inspect, selection, field}) do
    next =
      socket
      |> chose(selection: valid(socket.assigns.session, selection))
      |> then(&inspected(&1, &1.assigns.session.selection))
      |> patched()
      |> assign(:focus_field, %{to: "#" <> field, at: System.unique_integer([:positive])})

    {true, next}
  end

  defp made(socket, {:error, reason}), do: {false, put_flash(socket, :error, refused(reason))}
  defp made(socket, :none), do: {true, socket}

  # A WINDOW SAVES WHAT IT HOLDS, at once or through the session, so a page that may not change the
  # document opens none and says why, but one that only shows (`watching?/0`).
  defp opened(socket, %{module: module} = window) do
    case watching?(module) or may_change(socket) do
      {:error, refused} -> {false, refused}
      _may -> {true, put_window(socket, window)}
    end
  end

  @doc false
  @spec watching?(module()) :: boolean()
  def watching?(module),
    do:
      Code.ensure_loaded?(module) and function_exported?(module, :watching?, 0) and
        module.watching?()

  defp put_window(socket, window),
    do:
      socket
      |> drop_window()
      |> assign(window: window, command_open: false)
      |> Windows.open(@kind_window, :drawn)

  defp drop_window(%{assigns: %{window: nil}} = socket), do: socket
  defp drop_window(socket), do: Windows.close(socket, @kind_window)

  defp window_closed(socket, @kind_window), do: assign(socket, :window, nil)
  defp window_closed(socket, @kind_sheet), do: assign(socket, :sheet, nil)
  defp window_closed(socket, _another), do: socket

  # Another tab of the open sheet drops the form of the one before.
  defp open_sheet(%{assigns: %{sheet: open}} = socket, tab, entry) when open in [nil, tab],
    do: put_sheet(socket, tab, entry)

  defp open_sheet(socket, tab, entry),
    do: leaving(socket, %{}, &(&1 |> drop_sheet() |> put_sheet(tab, entry)))

  defp put_sheet(socket, tab, entry),
    do:
      socket
      |> assign(sheet: tab, sheet_entry: entry, command_open: false)
      |> Windows.open(@kind_sheet, :drawn)

  defp drop_sheet(%{assigns: %{sheet: nil}} = socket), do: socket
  defp drop_sheet(socket), do: Windows.close(socket, @kind_sheet)

  # What closes a window or the sheet takes what is typed in it. The window keeps its own Escape
  # under the question, so that press belongs to the question.
  defp leaving(%{assigns: %{question: %{}}} = socket, %{"key" => _escape}, _run), do: socket

  defp leaving(socket, _params, run),
    do: Windows.before_loss(socket, gettext("What you typed in this window is lost."), run)

  # Another page has the draft now: a window left open here would later save over what is done there.
  defp unwindowed(%{assigns: %{window: %{module: module}}} = socket) do
    case watching?(module) do
      true -> socket
      false -> drop_window(socket)
    end
  end

  defp unwindowed(socket), do: socket

  defp funnelled(socket, result), do: {match?({:ok, _session}, result), applied(socket, result)}

  defp watching(socket), do: put_flash(socket, :error, watching_said(socket.assigns))

  @doc """
  The sentence said to a person whose page only watches when they try to change something: who
  holds the draft, and that they ask them to finish. It is the toast of a refused change and the
  canvas's own note over a drag it will not start. `assigns` are the host's: its `hold`,
  `editors` and `current_user`.
  """
  @spec watching_said(map()) :: String.t()
  def watching_said(%{hold: %{holder: %{actor_id: id}}, current_user: %{id: id}}),
    do: gettext("You are editing this in another tab. Press Edit here to edit it in this one.")

  def watching_said(%{hold: %{holder: nil}}),
    do: gettext("Nobody is editing this now. Press Edit it, at the top, to edit it.")

  def watching_said(%{hold: hold} = assigns) do
    case holder_name(hold, Map.get(assigns, :editors, [])) do
      nil ->
        gettext(
          "Someone else is editing this. You are watching: ask them to finish before you change anything."
        )

      name ->
        gettext(
          "{$name} is editing this. You are watching: ask them to finish before you change anything.",
          name: name
        )
    end
  end

  def watching_said(_assigns),
    do:
      gettext(
        "Someone else is editing this. You are watching: ask them to finish before you change anything."
      )

  @doc """
  The name of whoever holds the draft among the `editors` on this page (`Presence.others/2`), or
  `nil` when the holder is nobody or not among them.
  """
  @spec holder_name(map(), [map()]) :: String.t() | nil
  def holder_name(%{holder: %{actor_id: id}}, editors) do
    case Enum.find(editors, &(&1.id == id)) do
      %{name: name} -> name
      nil -> nil
    end
  end

  def holder_name(_hold, _editors), do: nil

  # WHAT THIS PAGE MAY NOT CHANGE IS THE FUNNEL'S RULE TOO. The page keeps its reason in
  # `DocumentSession.lock/2` after each render, and at once when the hold moves or a snapshot or a
  # preview starts or ends, so what is drawn then reads it, and a kind's rail form, a window or a
  # plugin that applies through the session from this page is refused with the same sentence as the
  # canvas. The page says whose it is with it, which is what lets its person ask the site's
  # assistant (`Assistant.ask/3`).
  defp relocked(%{assigns: %{session: %{token: token}}} = socket) do
    if connected?(socket) do
      DocumentSession.lock(token, locked_said(socket.assigns))
      Assistant.seat(token, socket.assigns[:current_user])
    end

    socket
  end

  @doc """
  Why the page with these `assigns` may not change the draft now: the version it looks at or the
  preview it runs, else who holds it (`watching_said/1`); `nil` while it may.
  """
  @spec locked_said(map()) :: String.t() | nil
  def locked_said(%{frozen: why}) when is_binary(why), do: why
  def locked_said(%{hold: %{mine?: false}} = assigns), do: watching_said(assigns)
  def locked_said(_assigns), do: nil

  @doc false
  def applied(socket, {:ok, session}) do
    before = socket.assigns.session.selection
    next = socket |> put_session(session) |> idle_soon()

    case session.selection == before do
      true -> next
      false -> next |> marked(session.selection) |> patched()
    end
  end

  def applied(socket, {:error, reason}), do: put_flash(socket, :error, refused(reason))

  defp refused(reason) when is_binary(reason), do: reason
  defp refused(_reason), do: gettext("That change could not be made.")

  defp op_opts(socket),
    do: [
      actor: socket.assigns[:current_user],
      params: %{"id" => socket.assigns.session.resource_id}
    ]

  defp selected_id({_type, id}), do: id
  defp selected_id(nil), do: nil

  # What a plugin's command is called with: who pressed it, and the session it acts through.
  defp host_ctx(socket) do
    session = socket.assigns.session

    %{
      actor: socket.assigns[:current_user],
      site_id: session.site_id,
      id: session.resource_id,
      section: session.section,
      token: session.token,
      selection: session.selection
    }
  end

  # A press that names a field (an Audit row) puts the cursor in it once the Inspector shows the
  # part: the field's gervaz cell id ends in `-field-<name>`.
  defp focused(socket, field) when is_binary(field) and field != "" do
    case Regex.match?(~r/\A[a-zA-Z0-9_]+\z/, field) do
      true ->
        push_event(socket, "pb:focus", %{to: ~s(#pb-kind-inspector [id$="-field-#{field}"])})

      false ->
        socket
    end
  end

  defp focused(socket, _field), do: socket

  defp select(socket, selection) do
    next =
      socket
      |> chose(selection: valid(socket.assigns.session, selection))
      |> pressed(selection)
      |> revealed()
      |> patched()

    {:halt, next}
  end

  # What is chosen is shown in Layers too, as the page editor's Layers does: the groups it sits in
  # are unfolded (never folded) and the browser is asked to scroll its row into view.
  defp revealed(
         %{assigns: %{session: %{selection: {_type, id}, document: %Graph{} = graph}}} = socket
       ) do
    ancestors = graph |> Graph.get(id) |> ancestors(graph)

    socket
    |> update(:tree, &%{&1 | collapsed: &1.collapsed -- ancestors})
    |> push_event("pb:graph-tree-reveal", %{id: id})
  end

  defp revealed(socket), do: socket

  defp ancestors(%Graph.Node{container: id}, graph) when is_binary(id),
    do: [id | graph |> Graph.get(id) |> ancestors(graph)]

  defp ancestors(%Graph.Container{parent: id}, graph) when is_binary(id),
    do: [id | graph |> Graph.get(id) |> ancestors(graph)]

  defp ancestors(%Graph.Edge{from: id}, graph) when is_binary(id),
    do: [id | graph |> Graph.get(id) |> ancestors(graph)]

  defp ancestors(_item, _graph), do: []

  # Choosing a node, a container or an edge on the canvas, in Layers or in Audit opens the
  # Inspector on the left; the right rail stays as it is, so the finding stays beside its fix.
  defp inspected(socket, {_type, _id}) do
    case "inspector" in KindParts.left_keys(
           socket.assigns.kind_host.palette,
           socket.assigns.kind_host.rails
         ) do
      true -> socket |> assign(left_tab: "inspector", left_hidden?: false) |> seen_inspector()
      false -> socket
    end
  end

  defp inspected(socket, nil), do: socket

  # A press on the bare canvas opens the Library, when the left panel has one; a folded panel stays
  # folded.
  defp library_opened(socket) do
    case "library" in KindParts.left_keys(
           socket.assigns.kind_host.palette,
           socket.assigns.kind_host.rails
         ) do
      true -> assign(socket, :left_tab, "library")
      false -> socket
    end
  end

  # A press on a group while a library entry is picked puts the entry there: it is an add, so the
  # Library stays open.
  defp pressed(%{assigns: %{picked: picked}} = socket, _selection) when is_binary(picked),
    do: socket

  defp pressed(socket, selection), do: inspected(socket, selection)

  # A change that chooses what it made (a library entry dropped or added, a quick add) keeps the
  # tab that is open, so several parts are added in a row; the Inspector's tab shows a dot until it
  # is opened.
  # A change that chose another part afterwards (`{:select, selection}`, a group a splice made)
  # marks the Inspector and names it in the address, as a change that chose what it made does.
  defp chosen_after(%{assigns: %{session: %{selection: selection}}} = socket, selection),
    do: socket

  defp chosen_after(socket, _before),
    do: socket |> marked(socket.assigns.session.selection) |> patched()

  defp marked(%{assigns: %{left_tab: "inspector"}} = socket, _selection), do: socket
  defp marked(socket, nil), do: socket
  defp marked(socket, _selection), do: assign(socket, :inspector_dot?, true)

  defp seen_inspector(%{assigns: %{left_tab: "inspector"}} = socket),
    do: assign(socket, :inspector_dot?, false)

  defp seen_inspector(socket), do: socket

  defp stored(socket, {:ok, session}), do: put_session(socket, session)
  defp stored(socket, _gone), do: socket

  # The address follows the session: the view, and what is selected. One event may name the
  # address twice (a change chose one part, then the outcome chose another, as after a splice), so
  # a change only marks it, and `readdressed/1` patches once when the event is over, to the
  # address the session names then.
  defp patched(socket), do: assign(socket, :readdress?, true)

  defp readdressed({verdict, %{assigns: %{readdress?: true}} = socket}),
    do: {verdict, readdress(socket)}

  defp readdressed({:halt, reply, %{assigns: %{readdress?: true}} = socket}),
    do: {:halt, reply, readdress(socket)}

  defp readdressed(answer), do: answer

  defp readdress(%{assigns: %{session: session, kind_host: %{path: path}}} = socket) do
    query =
      %{"view" => to_string(session.view)}
      |> Map.merge(selection_query(session.kind, session.selection))
      |> Map.merge(left_query(socket))

    socket
    |> assign(:readdress?, false)
    |> kept_notices()
    |> push_patch(to: path <> "?" <> URI.encode_query(query), replace: true)
  end

  # A toast, and whether it offers Undo: only the one said with `undo: true`, and only while it is
  # the toast on screen.
  defp toasted(socket, kind, message, undo, action \\ nil) do
    socket
    |> put_flash(kind, message)
    |> assign(toast_undo: undo, toast_action: toast_action(kind, message, action))
  end

  # The button of a toast's own: only a choice of a part, or a choice with the Inspector focused.
  defp toast_action(kind, message, {label, answer}) when is_binary(label) do
    case context_outcome(answer) do
      {:select, _part} = made -> %{toast: {kind, message}, label: label, answer: made}
      {:inspect, _part, _field} = made -> %{toast: {kind, message}, label: label, answer: made}
      _other -> nil
    end
  end

  defp toast_action(_kind, _message, _action), do: nil

  # A patch from the server keeps only the notices said in the same event, so every notice on
  # the page is said again: a refusal still shows after the card it was about is chosen.
  defp kept_notices(%{assigns: %{flash: flash}} = socket),
    do: Enum.reduce(flash, socket, fn {kind, message}, acc -> put_flash(acc, kind, message) end)

  defp selection_query(kind, {type, id}),
    do: %{Info.editor_selection_params!(kind)[type] => id}

  defp selection_query(_kind, nil), do: %{}

  # The left tab is named in the address unless it is the panel's first, its default.
  defp left_query(%{assigns: %{left_tab: tab, kind_host: kind_host}}) do
    case KindParts.left_keys(kind_host.palette, kind_host.rails) do
      [^tab | _rest] -> %{}
      _other when is_binary(tab) -> %{"left" => tab}
      _other -> %{}
    end
  end

  # THE HOLDER LETS THE DRAFT GO TO ANOTHER PAGE: its last change is written, the hold let go without
  # a word to the others, and the page `to` told (`:kind_hold_yielded`), which claims it and says
  # so to everyone. This page watches on and does not take it back by itself.
  defp hand_over(socket, to) do
    %{session: session} = socket.assigns

    if session.dirty?,
      do: Keeper.keep(session.token, writer(socket), @keep_patience, DocumentSession)

    Hold.yield(session.section, session.resource_id)
    send(to, :kind_hold_yielded)

    socket
    |> update(:hold, &%{&1 | mine?: false, idle: nil, yielded?: true, asked: nil})
    |> relocked()
  end

  @doc false
  def handle_info(
        {:builder_session, token, _message},
        %{assigns: %{session: %{token: token}}} = socket
      ) do
    case DocumentSession.fetch(token) do
      {:ok, session} -> {:halt, put_session(socket, session)}
      :error -> {:halt, socket}
    end
  end

  # A WATCHER SEES THE HOLDER'S CHANGES AS THEY ARE MADE: its own session takes the holder's
  # document, so taking over later starts from it.
  def handle_info(
        {:builder_session, token, _message},
        %{assigns: %{hold: %{holder: %{token: token}}}} = socket
      ),
      do: {:halt, adopt_from(socket, socket.assigns.hold.holder)}

  def handle_info(
        {:builder_hold, %{holder_id: nil}},
        %{assigns: %{hold: %{mine?: false}}} = socket
      ),
      do: {:halt, claim(socket)}

  # Someone claimed it: a watcher follows the new holder, whose page and session may be new.
  def handle_info(
        {:builder_hold, %{reason: :claimed}},
        %{assigns: %{hold: %{mine?: false}}} = socket
      ),
      do: {:halt, claim(socket)}

  def handle_info({:builder_hold, _summary}, socket), do: {:halt, socket}

  # This admin's newer page asks for the hold: the last change is written, the hold let go without
  # a word to the others, and the newer page told, which claims it and says so to everyone.
  def handle_info({:kind_hold_yield, to}, %{assigns: %{hold: %{mine?: true}}} = socket),
    do: {:halt, hand_over(socket, to)}

  def handle_info({:kind_hold_yield, _to}, socket), do: {:halt, socket}

  # ANOTHER PERSON TAKES THE DRAFT (`MishkaCmsBuilderWeb.Live.KindHold`): the person offered it took
  # it, or the one who asked was not told no in time. It is handed over as to the admin's own
  # newer page, to a page that is still there.
  def handle_info({:kind_hold_take, to, actor_id}, %{assigns: %{hold: %{mine?: true}}} = socket),
    do: {:halt, socket |> KindHold.moved(actor_id) |> hand_over(to)}

  def handle_info({:kind_hold_take, _to, _actor_id}, socket), do: {:halt, socket}

  def handle_info({:kind_hold_asked, from, actor_id}, socket),
    do: {:halt, KindHold.asked(socket, from, actor_id)}

  def handle_info(
        {:kind_hold_answer_due, ref},
        %{assigns: %{hold: %{mine?: true, asked: %{ref: ref} = asked}}} = socket
      ) do
    case Process.alive?(asked.from) do
      true -> {:halt, socket |> KindHold.moved(asked.actor_id) |> hand_over(asked.from)}
      false -> {:halt, update(socket, :hold, &%{&1 | asked: nil})}
    end
  end

  def handle_info({:kind_hold_answer_due, _ref}, socket), do: {:halt, socket}

  def handle_info({:kind_hold_kept, actor_id}, socket),
    do: {:halt, KindHold.kept(socket, actor_id)}

  def handle_info({:builder_hold_offer, offer}, socket),
    do: {:halt, KindHold.offered(socket, offer)}

  def handle_info({:kind_hold_refused, actor_id}, socket),
    do: {:halt, KindHold.refused(socket, actor_id)}

  def handle_info(:kind_hold_yielded, %{assigns: %{hold: %{mine?: false}}} = socket),
    do: {:halt, claim(socket)}

  def handle_info(:kind_hold_yielded, socket), do: {:halt, socket}

  def handle_info(
        {:DOWN, _ref, :process, _pid, _reason},
        %{assigns: %{hold: %{mine?: false}}} = socket
      ),
      do: {:halt, claim(socket)}

  def handle_info({:kind_hold_idle, ref}, %{assigns: %{hold: %{idle: ref, mine?: true}}} = socket) do
    %{session: session} = socket.assigns

    Hold.release(
      session.section,
      session.resource_id,
      session.actor_id,
      :expired,
      session.site_id
    )

    {:halt, socket |> update(:hold, &%{&1 | mine?: false, idle: nil}) |> relocked()}
  end

  def handle_info({:agent_activity, _what} = message, socket),
    do: {:halt, PageAgents.activity_message(socket, message)}

  def handle_info({:agent_card_settled, card_id}, socket),
    do: {:halt, PageAgents.settled(socket, card_id)}

  def handle_info(%Phoenix.Socket.Broadcast{event: "presence_diff"}, socket) do
    editors = editors(socket, socket.assigns.session)

    new_socket =
      socket
      |> assign(:editors, editors)
      |> PageAgents.refresh_agents(editors)

    {:halt, new_socket}
  end

  def handle_info(
        %Phoenix.Socket.Broadcast{topic: "builder_agent_access:" <> _id},
        %{assigns: %{session: session}} = socket
      ) do
    new_socket =
      PageAgents.assign_card(
        socket,
        agent_section(session),
        agent_record(session),
        socket.assigns[:current_user]
      )

    {:halt, new_socket}
  end

  def handle_info(
        %Phoenix.Socket.Broadcast{payload: %Ash.Notifier.Notification{}} = broadcast,
        %{assigns: %{agent_card: %{guide: %{watch: watch}}}} = socket
      )
      when is_map(watch) do
    case broadcast.topic in watch.cards or broadcast.topic in watch.connect do
      true -> {:halt, PageAgents.watched(socket, broadcast)}
      false -> {:halt, overlaid(socket, broadcast)}
    end
  end

  def handle_info({:form_saved, :create, %MishkaCmsBuilder.KindDraftName{name: name}}, socket),
    do: {:halt, save_draft(socket, name, nil)}

  def handle_info({:kind_publish, params}, socket), do: {:halt, publish_now(socket, params)}
  def handle_info({:kind_preview, params}, socket), do: {:halt, preview_start(socket, params)}

  def handle_info({:kind_flash, kind, message}, socket),
    do: {:halt, toasted(socket, kind, message, nil)}

  def handle_info({:kind_flash, kind, message, :undo}, socket),
    do: {:halt, toasted(socket, kind, message, {kind, message})}

  def handle_info({:kind_flash, kind, message, undo, action}, socket),
    do: {:halt, toasted(socket, kind, message, undo && {kind, message}, action)}

  def handle_info(:kind_close_window, socket), do: {:halt, drop_window(socket)}

  def handle_info({:kind_open_window, module, params}, socket),
    do: {:halt, socket |> made({:window, module, params}) |> elem(1)}

  def handle_info({:kind_reveal, id}, socket),
    do: {:halt, push_event(socket, "pb:graph-reveal", %{id: id})}

  def handle_info(:kind_restage, socket), do: {:halt, restaged(socket)}

  def handle_info({:kind_retitle, title}, socket) do
    next =
      socket
      |> update(:kind_host, &put_in(&1, [:loaded, :title], title))
      |> assign(:page_title, title)

    {:halt, next}
  end

  def handle_info({:kind_overlay, :opened}, socket), do: {:halt, overlaid(socket, :opened)}

  def handle_info({LibraryEntry, :filtered, values}, socket),
    do: {:halt, assign(socket, palette_tab: values[:tab], palette_query: values[:search] || "")}

  def handle_info(message, socket), do: {:halt, overlaid(socket, message)}

  # A message the host does not know, handed to the kind's `overlay/3`. `{:ok, next, :audit}` also
  # works the Audit out again and counts it in the overlay's `audited`, so its insight cards read
  # again too.
  defp overlaid(
         %{assigns: %{session: %{kind: kind} = session, overlay: overlay}} = socket,
         message
       ) do
    document = Info.editor_document!(kind)

    with true <- function_exported?(document, :overlay, 3),
         answer when answer != :ignore <-
           document.overlay(message, overlay, session_ctx(socket, session)) do
      overlaid_with(socket, overlay, answer)
    else
      _ignored -> socket
    end
  end

  defp overlaid_with(socket, overlay, {:ok, next}),
    do: assign(socket, :overlay, kept_overlay(next, overlay))

  defp overlaid_with(
         %{assigns: %{session: session, scene: scene}} = socket,
         overlay,
         {:ok, next, :audit}
       ) do
    next_overlay =
      next
      |> kept_overlay(overlay)
      |> Map.put(:audited, Map.get(overlay, :audited, 0) + 1)

    socket
    |> assign(:overlay, next_overlay)
    |> assign(:findings, findings(socket, session, scene))
  end

  defp overlaid_with(socket, _overlay, _unknown), do: socket

  defp kept_overlay(next, overlay),
    do:
      next
      |> Map.put(:shown?, Map.get(overlay, :shown?, true))
      |> Map.put(:audited, Map.get(overlay, :audited, 0))

  @doc "Announces `builder:session:after_close` when the page goes."
  @spec terminate(term(), Phoenix.LiveView.Socket.t()) :: :ok
  def terminate(_reason, %{assigns: %{session: session}} = socket) do
    if session.dirty? and mine?(socket),
      do: Keeper.keep(session.token, writer(socket), @keep_patience, DocumentSession)

    Hold.release(
      session.section,
      session.resource_id,
      session.actor_id,
      :released,
      session.site_id
    )

    Events.session_closed(session)
    :ok
  end

  defp mine?(%{assigns: %{hold: %{mine?: mine?}}}), do: mine?

  # AUTOSAVE, ONE WRITE AT A TIME. Each change the session stores starts a save through
  # `MishkaCmsBuilder.EditorSession.Keeper` when none is running; Keeper writes only what the last
  # write did not carry, and `handle_async` starts the next one when changes came in meanwhile.
  # A watcher never writes, and a `:staged` kind saves when its own button says so.
  defp keep(%{assigns: %{keeping?: true}} = socket), do: socket
  defp keep(%{assigns: %{session: %{dirty?: false}}} = socket), do: socket
  defp keep(%{assigns: %{hold: %{mine?: false}}} = socket), do: socket

  defp keep(%{assigns: %{session: session}} = socket) do
    case connected?(socket) and Info.editor_autosave!(session.kind) == :each_change do
      true ->
        write = writer(socket)
        token = session.token

        socket
        |> assign(:keeping?, true)
        |> MishkaGervaz.Messages.start_async(:kind_keep, fn ->
          Keeper.keep(token, write, :infinity, DocumentSession)
        end)

      false ->
        socket
    end
  end

  defp writer(%{assigns: %{session: session}} = socket) do
    ctx = session_ctx(socket, session)
    &DocumentSession.save(&1, ctx)
  end

  defp meta(session) do
    %{
      section: session.section,
      resource_id: session.resource_id,
      site_id: session.site_id,
      actor_id: session.actor_id
    }
  end

  # EVERY KIND CALLBACK GETS THE DOCUMENT AS PLAIN DATA, the shape its `load/1` answered, never the
  # canvas type's own structs (`MishkaCmsCore.Builder.Kind.Document`).
  defp plain(%{document_module: module, document: document}), do: module.dump(document)

  # The session is read as stored, not as the write left it: a change made while the write's word
  # was on its way is already in it, and an older one put in its place would read as saved.
  @doc false
  def handle_async(:kind_keep, {:ok, {:ok, _saved, _session}}, socket),
    do: {:halt, socket |> assign(keeping?: false, save_error: nil) |> refreshed() |> restaged()}

  def handle_async(:kind_keep, {:ok, {:clean, _session}}, socket),
    do: {:halt, socket |> assign(:keeping?, false) |> refreshed()}

  def handle_async(:kind_keep, {:ok, {:error, reason}}, socket) when is_binary(reason),
    do: {:halt, assign(socket, keeping?: false, save_error: reason)}

  def handle_async(:kind_stage, {:ok, {stage, may_publish?}}, socket),
    do: {:halt, assign(socket, stage: stage, may_publish?: may_publish?)}

  def handle_async(:kind_stage, _failed, socket), do: {:halt, socket}

  def handle_async(:kind_keep, _failed, socket),
    do:
      {:halt,
       assign(socket, keeping?: false, save_error: gettext("The last change could not be saved."))}

  def handle_async(_name, _result, socket), do: {:cont, socket}

  @doc """
  The page: `MishkaCmsBuilderWeb.Live.KindChrome` (which draws the bar of a snapshot looked at or
  of a preview at the head of the canvas), and over it what the host opens: the History sheet, the
  sheet of shortcuts and the question asked before unapplied code is left.

  While a snapshot is looked at or a preview runs, the canvas is drawn as a watcher's is: it takes
  no drag.
  """
  def render(assigns) do
    assigns = assign(assigns, :chrome, chrome(assigns))

    ~H"""
    <Shell.theme dark={:tokens}>
      {KindChrome.page(@chrome)}
      <KindSheet.sheet
        tab={@sheet}
        marked={@sheet_entry}
        tabs={@kind_host.sheet_tabs}
        entries={(@sheet && DocumentSession.entries(@session)) || []}
        ctx={ctx(@current_user, %{"id" => @session.resource_id}, @session.token)}
        document={(@sheet && plain(@session)) || %{}}
        kind={@kind_host.kind}
        editable?={@hold.mine? and is_nil(@frozen)}
        session={@session}
        current_user={@current_user}
        zone={@kind_host.loaded[:zone]}
      />
      <KindSheet.shortcuts
        open?={@shortcuts?}
        commands={
          commands(
            @kind_host.commands,
            @may_publish?,
            (@shortcuts? &&
               hidden_actions(
                 @kind_host.topbar,
                 action_ctx(%{session: @session, current_user: @current_user, overlay: @overlay})
               )) || []
          )
        }
      />
      <KindCode.ask to={@code_state.leave} />
      <KindHold.question hold={@hold} editors={@editors} />
      <KindHold.drawer
        open?={@who_open?}
        hold={@hold}
        editors={@editors}
        current_user={@current_user}
        title={@kind_host.loaded.title}
        idle_minutes={div(Info.editor_hold_idle!(@kind_host.kind), 60_000)}
      />
    </Shell.theme>
    """
  end

  defp chrome(assigns) do
    hold =
      case assigns.frozen do
        nil -> assigns.hold
        _why -> %{assigns.hold | mine?: false, single?: false}
      end

    assigns
    |> Map.put(:hold, hold)
    |> Map.put(:holds?, assigns.hold.mine?)
    |> marked(:hold, changed?(assigns, :frozen))
  end

  defp marked(%{__changed__: %{} = changed} = assigns, key, true),
    do: %{assigns | __changed__: Map.put(changed, key, true)}

  defp marked(assigns, _key, _changed?), do: assigns

  defp may_change(%{assigns: %{hold: %{mine?: false}}} = socket), do: {:error, watching(socket)}

  defp may_change(%{assigns: %{frozen: why}} = socket) when is_binary(why),
    do: {:error, put_flash(socket, :error, why)}

  defp may_change(_socket), do: :ok

  defp frozen(socket), do: socket |> frozen_said() |> relocked()

  defp frozen_said(%{assigns: %{looking: %{label: label}}} = socket),
    do:
      assign(
        socket,
        :frozen,
        gettext("You are looking at {$name}. Go back to the draft to change it.", name: label)
      )

  defp frozen_said(%{assigns: %{preview: %{}}} = socket),
    do:
      assign(
        socket,
        :frozen,
        gettext("Nothing can change while this runs. Press \"Back to editing\" to change it.")
      )

  defp frozen_said(%{assigns: %{frozen: why, flash: flash}} = socket) when is_binary(why) do
    thawed = assign(socket, :frozen, nil)

    case Phoenix.Flash.get(flash, :error) do
      ^why -> clear_flash(thawed, :error)
      _other -> thawed
    end
  end

  defp frozen_said(socket), do: assign(socket, :frozen, nil)

  defp history_go(socket, index) do
    case may_change(socket) do
      :ok ->
        socket
        |> stored(DocumentSession.go_to(socket.assigns.session.token, index))
        |> addressed(socket.assigns.session.selection)

      {:error, refused} ->
        refused
    end
  end

  defp code_download(%{assigns: %{session: session, kind_host: %{kind: kind}}} = socket) do
    language = Info.editor_code!(kind)[:language] || "text"

    text =
      kind
      |> Info.editor_document!()
      |> apply(:code, [plain(session), session_ctx(socket, session)])

    push_event(socket, "pb:download", %{
      name: KindCode.file_name(Info.editor_key!(kind), language),
      text: text,
      type: KindCode.mime(language)
    })
  end

  # The text the box was drawn with is kept while something is typed in it, so the box stays the same
  # one under a document that changes.
  defp code_typed(%{assigns: %{code_state: %{typed_in: nil}, code: code}} = socket, true) do
    socket
    |> update(:code_state, &%{&1 | typed_in: code || ""})
    |> coded()
  end

  defp code_typed(socket, true), do: socket

  defp code_typed(socket, false) do
    socket
    |> update(:code_state, &%{&1 | typed_in: nil})
    |> coded()
  end

  defp code_apply(socket, text, then) do
    told = told(socket)

    :telemetry.span([:mishka_cms, :builder, :code, :apply], told, fn ->
      {outcome, next} = code_applied(socket, text, then)
      {next, Map.put(told, :outcome, outcome)}
    end)
  end

  defp told(%{assigns: %{session: session}}),
    do: %{kind: session.section, resource_id: session.resource_id}

  defp code_applied(socket, text, then) do
    %{session: session, kind_host: %{kind: kind}} = socket.assigns
    document = Info.editor_document!(kind)

    with :ok <- may_change(socket),
         true <- writes_code?(socket, :from_code, 3) || {:error, socket},
         {:ok, read} <-
           read_code(document.from_code(text, plain(session), session_ctx(socket, session))),
         :ok <- code_gate(socket, text, :document, nil),
         {:ok, applied} <-
           DocumentSession.apply_ops(
             session.token,
             [%{"kind" => "replace", "graph" => read}],
             gettext("Edited the code"),
             [read: true] ++ op_opts(socket)
           ) do
      next =
        socket
        |> assign(:code_state, %{
          findings: [],
          said: gettext("Applied. The canvas is drawn from it now."),
          leave: nil,
          typed_in: nil,
          round: socket.assigns.code_state.round + 1
        })
        |> applied({:ok, applied})
        |> coded()
        |> then_view(then)

      {:applied, next}
    else
      {:findings, found} -> {:refused, code_refused(socket, found)}
      {:error, %Phoenix.LiveView.Socket{} = refused} -> {:refused, refused}
      {:error, reason} -> {:refused, code_refused(socket, [refused(reason)])}
    end
  end

  defp read_code({:ok, read}), do: {:ok, read}
  defp read_code({:error, found}) when is_list(found), do: {:findings, KindCode.findings(found)}

  defp read_code(_other),
    do: {:findings, KindCode.findings([gettext("The code could not be read.")])}

  defp code_refused(socket, found) do
    socket
    |> assign(:code_state, %{
      socket.assigns.code_state
      | findings: KindCode.findings(found),
        said: nil,
        leave: nil
    })
    |> coded()
  end

  defp code_gate(socket, text, tab, node_id) do
    session = socket.assigns.session

    payload =
      session
      |> meta()
      |> Map.merge(%{source: text, tab: tab, node_id: node_id})

    case Events.before_code_apply(payload) do
      :ok -> :ok
      {:error, reason} -> {:findings, [reason]}
    end
  end

  defp then_view(socket, view) when is_binary(view) and view != "" do
    socket
    |> chose(view: DocumentSession.view(socket.assigns.session.kind, view, view_keys(socket)))
    |> patched()
  end

  defp then_view(socket, _view), do: socket

  defp part_apply(socket, target, text) do
    %{session: session, kind_host: %{kind: kind}} = socket.assigns
    document = Info.editor_document!(kind)

    with :ok <- may_change(socket),
         true <- writes_code?(socket, :from_part_code, 4) || {:error, socket},
         {:ok, ops} <-
           read_code(
             document.from_part_code(target, text, plain(session), session_ctx(socket, session))
           ),
         :ok <- code_gate(socket, text, :part, elem(target, 1)) do
      label =
        gettext("Edited the code of {$part}",
          part: part_label(session, target) || elem(target, 1)
        )

      result =
        DocumentSession.apply_ops(session.token, ops, label, [read: true] ++ op_opts(socket))

      case result do
        {:ok, _session} ->
          socket
          |> assign(:part_state, %{
            findings: [],
            round: socket.assigns.part_state.round + 1,
            said: {target, gettext("Applied.")}
          })
          |> applied(result)
          |> coded()

        {:error, reason} ->
          part_refused(socket, [refused(reason)])
      end
    else
      {:findings, found} -> part_refused(socket, found)
      {:error, %Phoenix.LiveView.Socket{} = refused} -> refused
    end
  end

  defp part_refused(socket, found) do
    socket
    |> update(:part_state, &%{&1 | findings: KindCode.findings(found), said: nil})
    |> coded()
  end

  defp draft_window(socket) do
    with :ok <- may_change(socket),
         %{} <- KindPublish.drafts_tab(socket.assigns.kind_host.sheet_tabs) do
      put_window(socket, %{module: KindPublish.DraftWindow, as: :window, params: %{}})
    else
      {:error, refused} ->
        refused

      nil ->
        put_flash(socket, :error, gettext("This editor keeps no named drafts."))
    end
  end

  defp save_draft(socket, name, replace) do
    %{session: session, kind_host: %{sheet_tabs: tabs}} = socket.assigns
    replace = if replace in [nil, ""], do: nil, else: replace

    with :ok <- may_change(socket),
         %{} = tab <- KindPublish.drafts_tab(tabs) do
      socket
      |> flush()
      |> saved_draft(
        KindPublish.save_draft(
          tab,
          {String.trim(name), replace},
          {plain(session), session_ctx(socket, session), meta(session)}
        )
      )
    else
      {:error, refused} -> refused
      nil -> put_flash(socket, :error, gettext("This editor keeps no named drafts."))
    end
  end

  defp saved_draft(socket, {:ok, %{name: name}}) do
    socket
    |> drop_window()
    |> put_flash(:info, gettext("Saved \"{$name}\" as a named draft.", name: name))
  end

  defp saved_draft(socket, {:clash, taken}),
    do:
      assign(socket, :window, %{
        module: KindPublish.DraftWindow,
        as: :window,
        params: %{clash: taken}
      })

  defp saved_draft(socket, {:error, reason}), do: put_flash(socket, :error, reason)

  defp snapshot(socket, ref) do
    %{session: session, kind_host: %{kind: kind}} = socket.assigns
    document = Info.editor_document!(kind)

    with {:ok, parsed} <- snapshot_ref(ref),
         true <- function_exported?(document, :snapshot, 2),
         {:ok, data, label} <- document.snapshot(parsed, session_ctx(socket, session)),
         {:ok, cast} <- session.document_module.cast(data) do
      {:ok, %{ref: ref, label: label, document: cast, data: data, parsed: parsed}}
    else
      {:error, reason} when is_binary(reason) -> {:error, reason}
      _other -> {:error, gettext("That could not be opened.")}
    end
  end

  defp look(socket, ref) do
    case snapshot(socket, ref) do
      {:ok, found} ->
        socket
        |> assign(:looking, Map.take(found, [:ref, :label, :document]))
        |> drop_sheet()
        |> frozen()
        |> refreshed()

      {:error, reason} ->
        put_flash(socket, :error, reason)
    end
  end

  defp leave_snapshot(socket) do
    socket
    |> assign(:looking, nil)
    |> frozen()
    |> refreshed()
  end

  defp refreshed(socket) do
    case DocumentSession.fetch(socket.assigns.session.token) do
      {:ok, session} -> put_session(socket, session)
      :error -> socket
    end
  end

  defp use_snapshot(socket, ref) do
    left = socket |> assign(:looking, nil) |> frozen() |> refreshed()

    with :ok <- may_change(left),
         {:ok, found} <- snapshot(left, ref) do
      label = opened_label(found)

      result =
        DocumentSession.apply_ops(
          left.assigns.session.token,
          [%{"kind" => "replace", "graph" => found.data}],
          label,
          op_opts(left)
        )

      case result do
        {:ok, _session} ->
          left
          |> drop_sheet()
          |> applied(result)
          |> flush()
          |> restaged()
          |> put_flash(:info, opened_said(found))

        {:error, reason} ->
          put_flash(left, :error, refused(reason))
      end
    else
      {:error, %Phoenix.LiveView.Socket{} = refused} -> refused
      {:error, reason} -> put_flash(left, :error, reason)
    end
  end

  defp opened_label(%{parsed: :live}), do: gettext("Started again from the live version")

  defp opened_label(%{label: label}),
    do: Localized.plain("default", gettext_noop("Opened \"{$name}\""), name: label)

  defp opened_said(%{parsed: :live}),
    do: gettext("The draft is the live version again. Undo brings yours back.")

  defp opened_said(%{label: label}),
    do: gettext("Opened \"{$name}\". Undo brings yours back.", name: label)

  defp flush(%{assigns: %{session: %{dirty?: true} = session}} = socket) do
    kept = Keeper.keep(session.token, writer(socket), @keep_patience, DocumentSession)

    socket
    |> refreshed()
    |> flushed(kept)
  end

  defp flush(socket), do: socket

  defp flushed(socket, {:ok, _saved, _session}), do: assign(socket, :save_error, nil)
  defp flushed(socket, {:clean, _session}), do: assign(socket, :save_error, nil)

  defp flushed(socket, {:error, reason}) when is_binary(reason),
    do: assign(socket, :save_error, reason)

  defp flushed(socket, _running_or_failed), do: socket

  # A PUBLISH MAKES LIVE WHAT IS SAVED, so it waits for the canvas to be saved: a change still
  # being written, or one a plugin, a rule or the kind's `save/2` refused, stops it.
  defp saved(%{assigns: %{session: %{dirty?: false}, save_error: nil}}), do: :ok

  defp saved(socket),
    do:
      {:error,
       put_flash(
         socket,
         :error,
         gettext(
           "The last change is not saved yet, so nothing was published. Try again once it says Saved."
         )
       )}

  defp stage_publish(%{assigns: %{may_publish?: false}} = socket),
    do: put_flash(socket, :error, KindPublish.not_yours())

  defp stage_publish(%{assigns: %{kind_host: %{kind: kind}}} = socket) do
    with true <- Info.stage?(kind) || :none,
         :ok <- may_change(socket),
         flushed = flush(socket),
         :ok <- saved(flushed),
         :ok <- checked(flushed) do
      case Info.stage_publish(kind) do
        {:ok, {:window, module}} ->
          put_window(flushed, %{module: module, as: :window, params: %{}})

        _none ->
          publish_now(flushed, %{})
      end
    else
      :none -> socket
      {:error, refused} -> refused
    end
  end

  defp checked(socket) do
    case KindPublish.refusal(socket.assigns.findings, true) do
      nil ->
        :ok

      {:fix, sentence} ->
        {:error,
         socket
         |> put_flash(:error, sentence)
         |> update(:rail, &%{&1 | tab: "audit", hidden?: false})}
    end
  end

  defp publish_now(%{assigns: %{may_publish?: false}} = socket, params),
    do: socket |> put_flash(:error, KindPublish.not_yours()) |> typed(params)

  defp publish_now(socket, params) do
    with :ok <- may_change(socket),
         flushed = flush(socket),
         :ok <- saved(flushed),
         :ok <- checked(flushed) do
      %{session: session, kind_host: %{kind: kind}} = flushed.assigns
      ctx = session_ctx(flushed, session)

      case KindPublish.publish(kind, plain(session), params, {ctx, meta(session)}) do
        {:ok, said} ->
          flushed
          |> drop_window()
          |> restaged()
          |> put_flash(:info, said)

        {:error, reason} ->
          flushed |> put_flash(:error, reason) |> typed(params)
      end
    else
      {:error, refused} -> typed(refused, params)
    end
  end

  defp typed(%{assigns: %{window: %{} = window, flash: flash}} = socket, params) do
    kept =
      Map.merge(window[:params] || %{}, %{
        typed: params,
        refused: Phoenix.Flash.get(flash, :error)
      })

    if Enum.any?(params, &written?/1), do: send(self(), {:form_dirty, @kind_window, true})
    assign(socket, :window, Map.put(window, :params, kept))
  end

  defp typed(socket, _params), do: socket

  # The form that sent it holds no change any more, yet its words are in no publish.
  defp written?({_field, value}), do: is_binary(value) and String.trim(value) != ""

  # A kind whose preview asks first starts another one: its button opens the form each time.
  defp preview_toggle(%{assigns: %{preview: %{}, kind_host: %{kind: kind}}} = socket) do
    case Info.preview_form(kind) do
      {:ok, {:window, _module}} ->
        case preview_stop(socket) do
          {{:ok, _said}, stopped} -> preview_toggle(stopped)
          {{:error, said}, stopped} -> stopped |> put_flash(:error, said) |> preview_toggle()
        end

      _none ->
        preview_leave(socket)
    end
  end

  defp preview_toggle(%{assigns: %{kind_host: %{kind: kind}}} = socket) do
    with true <- Info.preview?(kind) || :none,
         :ok <- may_change(socket),
         flushed = flush(socket),
         :ok <- checked(flushed) do
      case Info.preview_form(kind) do
        {:ok, {:window, module}} ->
          put_window(flushed, %{module: module, as: :window, params: %{}})

        _none ->
          preview_start(flushed, %{})
      end
    else
      :none -> socket
      {:error, refused} -> refused
    end
  end

  defp preview_leave(%{assigns: %{preview: nil}} = socket), do: socket

  defp preview_leave(socket) do
    {{outcome, said}, stopped} = preview_stop(socket)
    put_flash(stopped, said_kind(outcome), said)
  end

  defp preview_stop(%{assigns: %{preview: preview, session: session}} = socket) do
    %{kind_host: %{kind: kind}} = socket.assigns
    KindPreview.follow(:off, preview.topics)
    said = KindPreview.stop(kind, plain(session), preview, session_ctx(socket, session))

    {said, socket |> assign(:preview, nil) |> frozen() |> refreshed()}
  end

  # The stage's words and who may publish are read again off the page's process, through the
  # gervaz wrapper that carries the page's locale and site into the task.
  defp restaged(%{assigns: %{kind_host: %{kind: kind}, session: session}} = socket) do
    ctx = session_ctx(socket, session)

    MishkaGervaz.Messages.start_async(socket, :kind_stage, fn -> KindPublish.staged(kind, ctx) end)
  end

  defp said_kind(:ok), do: :info
  defp said_kind(:error), do: :error

  defp preview_start(%{assigns: %{preview: %{}}} = socket, _params), do: socket

  defp preview_start(socket, params) do
    %{session: session, kind_host: %{kind: kind}} = socket.assigns

    with :ok <- may_change(socket),
         {:ok, preview} <-
           KindPreview.start(
             kind,
             plain(session),
             params,
             {session_ctx(socket, session), meta(session)}
           ) do
      KindPreview.follow(:on, preview.topics)

      socket
      |> drop_window()
      |> assign(preview: preview, code_drawer?: false)
      |> frozen()
      |> refreshed()
    else
      {:error, %Phoenix.LiveView.Socket{} = refused} -> refused
      {:error, reason} -> put_flash(socket, :error, reason)
    end
  end

  defp zoomed(%{assigns: %{session: session}} = socket, direction) do
    step = Info.graph_zoom!(session.kind)[:step]
    chose(socket, zoom: in_range(session.kind, session.zoom + direction * step))
  end

  defp in_range(kind, percent) do
    range = Info.graph_zoom!(kind)
    percent |> max(range[:min]) |> min(range[:max])
  end
end
