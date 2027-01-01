# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindCode do
  @moduledoc """
  An editor kind's code: the Code view (`editor/1`), the whole document as text in the kind's
  `editor code language`, the drawer under the canvas (`drawer/1`), one chosen part's
  text, and `box/1`, one box of code for a kind's own drawer (`MishkaCmsBuilderWeb.Live.KindDrawer`),
  which sends its text to the kind's component.

  With `editor code write: true` the holder edits the text and applies it: `code_apply`
  `{text}` (read back with the document's `from_code/3`), `code_discard`, and in the drawer
  `part_code_apply` `{part_type, part_id, text}` (`from_part_code/4`); `toggle_code` opens and closes
  the drawer. What could not be applied is a list of findings (`%{message, line, target}`,
  `MishkaCmsCore.Builder.Kind.Document`), each drawn as a row with its line and a "Show it"
  press, and handed to the editor as marks. `MishkaCmsBuilderWeb.Live.KindHost` answers each.
  A watcher reads only: Copy and Download.

  ## In the browser

  The text is `PbCodeEditor`'s (CodeMirror over a textarea, the page editor's own hook): it marks
  its pane `data-dirty` while the text differs from what the server drew, which shows the amber
  "Not applied" mark and the Apply and Discard buttons with no round trip per key, and ⌘↵
  submits the form. The hook's element is keyed on the text, so a text the server changed (an
  undo, a change on the canvas, an apply) is drawn fresh, and a refused apply keeps what was typed.
  In the Code view `PbCodeGuard` pushes `code_typed` `{typed}` as that mark comes and goes: while
  something is typed the box keeps the text it was drawn with (`typed_in`), and a document that
  changed meanwhile is said above it instead of drawn over what was typed.
  `data-marks` carries the findings' lines (`[{"line": 14, "message": "…"}]`), and "Show it"
  dispatches `pb:code-line` `{line}` on the hook's element.

  Unapplied text is never lost by accident: the page's `PbLeaveGuard`
  (`MishkaCmsBuilderWeb.Live.KindChrome`) asks before the page is left, and
  `PbCodeGuard` stops a press that would switch the view away and pushes `code_leave` `{to}`, so
  the host asks "Apply your code first?" (`ask/1`): Apply, Throw it away or Stay.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsBuilderWeb.Live.Shell
  alias Phoenix.LiveView.JS

  attr(:id, :string, default: "pb-kind-code")
  attr(:text, :string, required: true, doc: "the document's text, the kind's `code/2`")
  attr(:language, :string, default: "text", doc: "the kind's `editor code language`")
  attr(:writable?, :boolean, default: false, doc: "the kind writes code and this page holds it")

  attr(:findings, :list,
    default: [],
    doc: "what stopped the last apply, `%{message, line, target}`"
  )

  attr(:said, :string, default: nil, doc: "the sentence after the last apply")
  attr(:name, :string, default: "document", doc: "the download's file name, without extension")

  attr(:typed_in, :string,
    default: nil,
    doc: "the text the box was drawn with, while something typed in it is not applied"
  )

  attr(:round, :integer,
    default: 0,
    doc: "raised to draw the text afresh over what was typed: a discard, an apply"
  )

  @doc """
  The Code view: the document's text, with Copy, Download and, when `writable?`, Apply (⌘↵) and
  Discard, the sentence of the last apply and the findings that stopped one.
  """
  def editor(assigns) do
    drawn = assigns.typed_in || assigns.text
    assigns = assign(assigns, drawn: drawn, key: key(assigns.id, "#{assigns.round}:#{drawn}"))

    ~H"""
    <div
      id={@id}
      data-pane="kind-code"
      data-writable={to_string(@writable?)}
      phx-hook="PbCodeGuard"
      phx-mounted={JS.ignore_attributes(["data-dirty"])}
      data-pb-island
      class={[
        "group/code flex min-h-0 flex-1 flex-col bg-(--pb-work-canvas) p-5 max-[900px]:p-3",
        Shell.island()
      ]}
    >
      <div class="mx-auto flex min-h-0 w-full max-w-4xl flex-1 flex-col overflow-hidden rounded-[12px] border border-(--pb-border-strong) bg-(--pb-float) shadow-[0_1px_2px_rgba(30,28,24,.04)]">
        <div class="flex flex-none flex-wrap items-center gap-2 border-b border-(--pb-divider) px-4 py-2.5">
          <span class="rounded-[6px] bg-(--pb-fill) px-1.5 py-0.5 font-['Space_Grotesk'] text-[10px] font-bold uppercase tracking-[0.08em] text-(--pb-text-muted)">
            {@language}
          </span>
          <span class="min-w-0 flex-1 truncate text-[12px] font-semibold text-(--pb-text-muted) max-[1280px]:invisible">
            {(@writable? &&
                gettext("The whole document. Change it and apply, or paste one in.")) ||
              gettext("The whole document, to read, copy or download.")}
          </span>
          <span
            id={"#{@id}-unapplied"}
            class="hidden items-center gap-1.5 rounded-full bg-(--pb-warning-soft-2) px-2 py-0.5 text-[10.5px] font-bold text-(--pb-warning-3) group-data-[dirty=true]/code:inline-flex"
          >
            <span class="size-[6px] rounded-full bg-(--pb-warning-solid-2)"></span>
            {gettext("Not applied")}
          </span>
          <button
            type="button"
            id={"#{@id}-copy"}
            phx-hook="PbCopy"
            data-copy={@text}
            class={button_class(:quiet)}
          >
            {gettext("Copy")}
          </button>
          <a
            id={"#{@id}-download"}
            href={"data:application/json;charset=utf-8," <> URI.encode(@text, &URI.char_unreserved?/1)}
            download={file_name(@name, @language)}
            class={button_class(:quiet)}
          >
            {gettext("Download")}
          </a>
          <button
            :if={@writable? or @typed_in}
            type="button"
            id={"#{@id}-discard"}
            phx-click="code_discard"
            class={[
              String.replace(button_class(:quiet), "inline-flex ", ""),
              "hidden group-data-[dirty=true]/code:inline-flex"
            ]}
          >
            {gettext("Discard")}
          </button>
          <button
            :if={@writable?}
            type="submit"
            form={"#{@id}-form"}
            id={"#{@id}-apply"}
            title={gettext("Apply this code (⌘↵)")}
            class={button_class(:primary)}
          >
            {gettext("Apply")}
            <span class="text-[9.5px] font-medium opacity-70">⌘↵</span>
          </button>
        </div>
        <p
          :if={@said && @findings == []}
          id={"#{@id}-said"}
          role="status"
          class="flex-none border-b border-(--pb-success-line-2) bg-(--pb-success-soft-2) px-4 py-2 text-[11.5px] font-bold text-(--pb-success-2) group-data-[dirty=true]/code:hidden"
        >
          {@said}
        </p>
        <p
          :if={@drawn != @text}
          id={"#{@id}-behind"}
          role="status"
          class="flex-none border-b border-(--pb-divider) bg-(--pb-warning-soft-2) px-4 py-2 text-[11.5px] font-bold text-(--pb-warning-3)"
        >
          {behind(@writable?)}
        </p>
        <.finding_rows id={@id} findings={@findings} hook={@key} />
        <form
          id={"#{@id}-form"}
          phx-submit="code_apply"
          phx-auto-recover="ignore"
          class="flex min-h-0 flex-1 flex-col"
        >
          <div
            id={@key}
            phx-hook="PbCodeEditor"
            phx-update="ignore"
            data-theme="light"
            data-language={@language}
            data-fill="true"
            data-readonly={to_string(not @writable?)}
            data-marks={marks(@findings)}
            class="min-h-0 flex-1 overflow-hidden"
          >
            <textarea
              id={"#{@key}-field"}
              name="text"
              spellcheck="false"
              readonly={not @writable?}
              aria-label={gettext("The document's code")}
              class="h-full w-full resize-none border-0 bg-transparent p-4 font-['JetBrains_Mono',monospace] text-[12px] leading-[1.55] text-(--pb-text-code) outline-none"
            >{@drawn}</textarea>
          </div>
        </form>
      </div>
    </div>
    """
  end

  attr(:id, :string, default: "pb-kind-code-drawer")
  attr(:open?, :boolean, default: false)
  attr(:target, :any, default: nil, doc: "the chosen part, `{type, id}`, or `nil`")
  attr(:text, :string, default: nil, doc: "its code, the kind's `part_code/3`; `nil` for none")
  attr(:language, :string, default: "text")
  attr(:writable?, :boolean, default: false)
  attr(:findings, :list, default: [])
  attr(:label, :string, default: nil, doc: "the chosen part's name, for the drawer's title")
  attr(:round, :integer, default: 0, doc: "raised to draw the text afresh over what was typed")
  attr(:said, :string, default: nil, doc: "the sentence after the last apply of this part's code")

  @doc """
  The code drawer under the canvas: the chosen part's own code, applied as the smallest changes
  that make it so. With nothing chosen it says how to choose one. Once the code is applied it
  says so (`said`), until the text is typed in again.
  """
  def drawer(assigns) do
    assigns =
      assign(assigns,
        key: key(assigns.id, "#{assigns.round}:#{inspect(assigns.target)}:#{assigns.text}")
      )

    ~H"""
    <section
      :if={@open?}
      id={@id}
      data-pane="kind-part-code"
      phx-hook="PbCodeGuard"
      phx-mounted={JS.ignore_attributes(["data-dirty"])}
      aria-label={gettext("Code of the chosen part")}
      class="group/part flex h-[260px] flex-none flex-col border-t border-(--pb-code-line) bg-(--pb-code-2) text-(--pb-code-text)"
    >
      <header class="flex flex-none items-center gap-2.5 border-b border-(--pb-code-line) px-4 py-2">
        <span class="font-['Space_Grotesk'] text-[11px] font-bold text-(--pb-code-success)">
          {gettext("Code")}
        </span>
        <span class="min-w-0 flex-1 truncate font-['Space_Grotesk'] text-[10.5px] font-medium text-(--pb-code-text-muted)">
          {title(@target, @label)}
        </span>
        <span class="hidden text-[10px] font-bold text-(--pb-code-warning) group-data-[dirty=true]/part:inline">
          {gettext("Not applied")}
        </span>
        <button
          :if={@writable? and @text}
          type="submit"
          form={"#{@id}-form"}
          id={"#{@id}-apply"}
          title={gettext("Apply this code (⌘↵)")}
          class="hidden h-[22px] flex-none items-center gap-1.5 rounded-[7px] bg-(--pb-code-success-solid) px-2.5 font-['Space_Grotesk'] text-[10.5px] font-bold text-white hover:bg-(--pb-code-success-hover) group-data-[dirty=true]/part:inline-flex"
        >
          {gettext("Apply")} <span class="text-[9.5px] font-medium opacity-70">⌘↵</span>
        </button>
        <button
          type="button"
          id={"#{@id}-close"}
          phx-click="toggle_code"
          title={gettext("Close the code (⌘/)")}
          aria-label={gettext("Close the code")}
          class="grid size-7 flex-none place-items-center rounded-[8px] text-(--pb-code-text-faint) hover:bg-(--pb-code-hover) hover:text-white"
        >
          <Panels.icon name={:close} size={15} />
        </button>
      </header>
      <p
        :if={@target == nil}
        id={"#{@id}-none"}
        class="px-4 py-6 text-center text-[12px] font-medium text-(--pb-code-text-muted)"
      >
        {gettext("Choose a step, a group or a pipe.")}
      </p>
      <p
        :if={@target != nil and @text == nil}
        id={"#{@id}-nothing"}
        class="px-4 py-6 text-center text-[12px] font-medium text-(--pb-code-text-muted)"
      >
        {gettext("This part has no code of its own.")}
      </p>
      <p
        :if={@said && @text && @findings == []}
        id={"#{@id}-said"}
        role="status"
        class="flex-none border-b border-(--pb-code-line) bg-(--pb-code-success-soft) px-4 py-1.5 text-[11px] font-bold text-(--pb-code-success) group-data-[dirty=true]/part:hidden"
      >
        {@said}
      </p>
      <.finding_rows :if={@text} id={@id} findings={@findings} hook={@key} dark?={true} />
      <form
        :if={@target != nil and @text != nil}
        id={"#{@id}-form"}
        phx-submit="part_code_apply"
        phx-auto-recover="ignore"
        class="flex min-h-0 flex-1 flex-col"
      >
        <input type="hidden" name="part_type" value={elem(@target, 0)} />
        <input type="hidden" name="part_id" value={elem(@target, 1)} />
        <div
          id={@key}
          phx-hook="PbCodeEditor"
          phx-update="ignore"
          data-language={@language}
          data-fill="true"
          data-readonly={to_string(not @writable?)}
          data-marks={marks(@findings)}
          class="min-h-0 flex-1 overflow-hidden px-4 py-1"
        >
          <textarea
            id={"#{@key}-field"}
            name="text"
            spellcheck="false"
            readonly={not @writable?}
            aria-label={gettext("The chosen part's code")}
            class="h-full w-full resize-none border-0 bg-transparent py-2.5 font-['JetBrains_Mono',monospace] text-[11.5px] leading-[1.7] text-(--pb-code-text) outline-none"
          >{@text}</textarea>
        </div>
      </form>
    </section>
    """
  end

  attr(:id, :string, required: true)
  attr(:text, :string, required: true, doc: "the code the box shows")
  attr(:language, :string, default: "text")

  attr(:submit, :string,
    default: nil,
    doc:
      "the event the box's form sends with `text` (and `fields`); `nil` for a box that reads only"
  )

  attr(:target, :any, default: nil, doc: "the component `submit` goes to")
  attr(:fields, :map, default: %{}, doc: "hidden fields sent with the text")
  attr(:findings, :list, default: [], doc: "what stopped the last apply, `%{message, line}`")
  attr(:said, :string, default: nil, doc: "the sentence after the last apply")
  attr(:round, :integer, default: 0, doc: "raised to draw the text afresh over what was typed")
  attr(:label, :string, default: nil, doc: "the box's name for a screen reader")

  @doc """
  One box of code on the drawer's dark surface, for a pane a kind's own component draws (inside
  `MishkaCmsBuilderWeb.Live.KindDrawer.drawer/1`): the text in `PbCodeEditor`, and, when it has a
  `submit` event, the amber "Not applied" mark and Apply (⌘↵) shown while the text differs from
  what the server drew, the sentence of the last apply (`said`) and the findings that stopped one,
  each with its line and "Show it". Without `submit` the box reads only.
  """
  def box(assigns) do
    assigns =
      assign(assigns,
        key: key(assigns.id, "#{assigns.round}:#{assigns.text}"),
        writable?: is_binary(assigns.submit)
      )

    ~H"""
    <div
      id={@id}
      data-pane="kind-code-box"
      phx-mounted={JS.ignore_attributes(["data-dirty"])}
      class="group/box flex min-h-0 min-w-0 flex-1 flex-col"
    >
      <div
        :if={@writable?}
        class="flex flex-none items-center justify-end gap-2.5 border-b border-(--pb-code-line) px-4 py-1.5"
      >
        <span class="flex-1 text-[10.5px] font-medium text-(--pb-code-text-muted)">
          {gettext("Change it and apply.")}
        </span>
        <span class="hidden text-[10px] font-bold text-(--pb-code-warning) group-data-[dirty=true]/box:inline">
          {gettext("Not applied")}
        </span>
        <button
          type="submit"
          form={"#{@id}-form"}
          id={"#{@id}-apply"}
          title={gettext("Apply this code (⌘↵)")}
          class="hidden h-[22px] flex-none items-center gap-1.5 rounded-[7px] bg-(--pb-code-success-solid) px-2.5 font-['Space_Grotesk'] text-[10.5px] font-bold text-white hover:bg-(--pb-code-success-hover) group-data-[dirty=true]/box:inline-flex"
        >
          {gettext("Apply")} <span class="text-[9.5px] font-medium opacity-70">⌘↵</span>
        </button>
      </div>
      <p
        :if={@said && @findings == []}
        id={"#{@id}-said"}
        role="status"
        class="flex-none border-b border-(--pb-code-line) bg-(--pb-code-success-soft) px-4 py-1.5 text-[11px] font-bold text-(--pb-code-success) group-data-[dirty=true]/box:hidden"
      >
        {@said}
      </p>
      <.finding_rows id={@id} findings={@findings} hook={@key} dark?={true} />
      <form
        id={"#{@id}-form"}
        phx-submit={@submit}
        phx-target={@target}
        phx-auto-recover="ignore"
        class="flex min-h-0 flex-1 flex-col"
      >
        <input :for={{name, value} <- @fields} type="hidden" name={name} value={value} />
        <div
          id={@key}
          phx-hook="PbCodeEditor"
          phx-update="ignore"
          data-language={@language}
          data-fill="true"
          data-readonly={to_string(not @writable?)}
          data-marks={@writable? && marks(@findings)}
          class="min-h-0 flex-1 overflow-hidden px-4 py-1"
        >
          <textarea
            id={"#{@key}-field"}
            name="text"
            spellcheck="false"
            readonly={not @writable?}
            aria-label={@label}
            class="h-full w-full resize-none border-0 bg-transparent py-2.5 font-['JetBrains_Mono',monospace] text-[11.5px] leading-[1.7] text-(--pb-code-text) outline-none"
          >{@text}</textarea>
        </div>
      </form>
    </div>
    """
  end

  attr(:id, :string, default: "pb-kind-code-ask")
  attr(:to, :string, default: nil, doc: "the view the press was going to; no window while `nil`")
  attr(:form, :string, default: "pb-kind-code-form", doc: "the form Apply submits")

  @doc """
  "Apply your code first?": asked when a press would switch the view away from unapplied code.
  Apply submits the code with `then` (the view to open once it applied), Throw it away sends
  `code_discard` `{then}`, Stay sends `code_stay`.
  """
  def ask(assigns) do
    ~H"""
    <div
      :if={@to}
      id={@id}
      data-pb-modal
      role="alertdialog"
      aria-modal="true"
      aria-labelledby={"#{@id}-title"}
      class="fixed inset-0 z-[96] flex items-center justify-center bg-(--pb-scrim)/[.44] px-5"
      phx-window-keydown="code_stay"
      phx-key="Escape"
    >
      <div
        phx-click-away="code_stay"
        class="w-full max-w-[420px] rounded-[16px] bg-(--pb-float) p-5 shadow-[0_30px_80px_rgba(20,18,26,.42)]"
      >
        <h2 id={"#{@id}-title"} class="font-['Space_Grotesk'] text-[15px] font-bold text-(--pb-ink)">
          {gettext("Apply your code first?")}
        </h2>
        <p class="mt-1.5 text-[12.5px] font-medium leading-[1.55] text-(--pb-text-3)">
          {gettext("You changed the code and did not apply it. Apply it, or throw the change away.")}
        </p>
        <div class="mt-4 flex flex-wrap justify-end gap-2">
          <button type="button" id={"#{@id}-stay"} phx-click="code_stay" class={button_class(:quiet)}>
            {gettext("Stay")}
          </button>
          <button
            type="button"
            id={"#{@id}-discard"}
            phx-click="code_discard"
            phx-value-then={@to}
            class={button_class(:danger)}
          >
            {gettext("Throw it away")}
          </button>
          <button
            type="submit"
            id={"#{@id}-apply"}
            form={@form}
            name="then"
            value={@to}
            class={button_class(:primary)}
          >
            {gettext("Apply")}
          </button>
        </div>
      </div>
    </div>
    """
  end

  attr(:id, :string, required: true)
  attr(:findings, :list, required: true)
  attr(:hook, :string, required: true)
  attr(:dark?, :boolean, default: false)

  defp finding_rows(assigns) do
    ~H"""
    <ul
      :if={@findings != []}
      id={"#{@id}-findings"}
      role="alert"
      class={[
        "max-h-[34%] flex-none overflow-y-auto border-b",
        (@dark? && "border-(--pb-code-danger-line) bg-(--pb-code-danger-soft)") ||
          "border-(--pb-danger-line-3) bg-(--pb-danger-soft-3)"
      ]}
    >
      <li
        :for={{finding, index} <- Enum.with_index(@findings)}
        id={"#{@id}-finding-#{index}"}
        data-testid="kind-code-finding"
        data-line={finding[:line]}
        class={[
          "flex items-start gap-2.5 px-4 py-1.5 text-[11.5px] font-semibold",
          (@dark? && "text-(--pb-code-danger)") || "text-(--pb-danger-3)"
        ]}
      >
        <span
          :if={finding[:line]}
          class={[
            "mt-px flex-none rounded-[5px] px-1.5 font-['Space_Grotesk'] text-[10px] font-bold",
            (@dark? && "bg-(--pb-code-danger-line)") || "bg-(--pb-danger-soft-5)"
          ]}
        >
          {gettext("Line {$line}", line: finding[:line])}
        </span>
        <span class="min-w-0 flex-1">{finding.message}</span>
        <button
          :if={finding[:line]}
          type="button"
          phx-click={JS.dispatch("pb:code-line", to: "##{@hook}", detail: %{line: finding[:line]})}
          class="flex-none text-[10.5px] font-bold underline underline-offset-2"
        >
          {gettext("Show it")}
        </button>
      </li>
    </ul>
    """
  end

  defp behind(true),
    do:
      gettext(
        "The draft changed after you started typing. Your text is kept: Apply puts it over that change, Discard shows the draft as it is now."
      )

  defp behind(false),
    do:
      gettext(
        "The draft changed and is edited elsewhere now. Your text is kept here to copy, Discard shows the draft as it is now."
      )

  defp title(nil, _label), do: gettext("Nothing chosen")
  defp title({type, id}, nil), do: "#{part_name(type)} · #{id}"
  defp title({type, _id}, label), do: "#{part_name(type)} · #{label}"

  defp part_name(:node), do: gettext("Step")
  defp part_name(:container), do: gettext("Group")
  defp part_name(:edge), do: gettext("Pipe")

  defp button_class(:quiet),
    do:
      "inline-flex h-[26px] flex-none items-center gap-1.5 rounded-[8px] border border-(--pb-border) bg-(--pb-float) px-2.5 text-[11.5px] font-bold text-(--pb-text-2) hover:bg-(--pb-hover) focus-visible:outline-2 focus-visible:outline-(--pb-focus)"

  defp button_class(:primary),
    do:
      "inline-flex h-[26px] flex-none items-center gap-1.5 rounded-[8px] bg-(--pb-inverse) px-2.5 text-[11.5px] font-bold text-(--pb-on-inverse) hover:bg-(--pb-inverse-hover) focus-visible:outline-2 focus-visible:outline-(--pb-focus)"

  defp button_class(:danger),
    do:
      "inline-flex h-[26px] flex-none items-center gap-1.5 rounded-[8px] border border-(--pb-danger-line-2) bg-(--pb-float) px-2.5 text-[11.5px] font-bold text-(--pb-danger-2) hover:bg-(--pb-danger-soft-4) focus-visible:outline-2 focus-visible:outline-(--pb-focus)"

  @doc "The file a download of text in `language` is saved as: `name` and the language's extension."
  @spec file_name(String.t(), String.t()) :: String.t()
  def file_name(name, language), do: "#{name}.#{extension(language)}"

  @doc "The media type a download of text in `language` is saved with."
  @spec mime(String.t()) :: String.t()
  def mime("json"), do: "application/json"
  def mime("yaml"), do: "application/yaml"
  def mime(_language), do: "text/plain"

  defp extension("json"), do: "json"
  defp extension("yaml"), do: "yaml"
  defp extension("elixir"), do: "exs"
  defp extension(_language), do: "txt"

  defp key(id, text), do: "#{id}-#{:erlang.phash2(text)}"

  defp marks(findings) do
    findings
    |> Enum.filter(&is_integer(&1[:line]))
    |> Enum.map(&%{line: &1.line, message: &1.message})
    |> Jason.encode!()
  end

  @doc """
  The findings of `from_code/3` or `from_part_code/4` as the editor draws them: each with a
  sentence, its line (`nil` when it has none) and the part it names, in line order, those with no
  line last. A malformed one is kept as a sentence so nothing is lost.
  """
  @spec findings([map() | String.t()]) :: [map()]
  def findings(found) when is_list(found) do
    found
    |> Enum.map(&finding/1)
    |> Enum.sort_by(&(&1.line || :infinity))
  end

  defp finding(%{message: message} = finding) when is_binary(message),
    do: %{message: message, line: line(finding[:line]), target: finding[:target]}

  defp finding(message) when is_binary(message), do: %{message: message, line: nil, target: nil}

  defp finding(_other),
    do: %{message: gettext("The code could not be read."), line: nil, target: nil}

  defp line(line) when is_integer(line) and line > 0, do: line
  defp line(_line), do: nil
end
