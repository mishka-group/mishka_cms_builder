# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindAssistant do
  @moduledoc """
  The Assistant tab of an editor kind's right rail while no assistant is connected: an honest
  empty state, with no sample chat, no input and no Send.

  The builder seeds the tab (key `assistant`) for every kind, and the page editor draws the same
  body while no AI backend is connected (`kind` then `nil`). A plugin that hands a `:rail_tab`
  descriptor with the key `assistant` on `builder:rails`, naming the kind in `editors`, replaces
  this body with its own LiveComponent, which applies its edits through
  `MishkaCmsBuilder.DocumentSession.apply_ops/4` so they are undo steps, and asks a model only
  past `builder:ai:before_ask`.
  """
  use Phoenix.Component
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsCore.Builder.Kind.Info

  attr(:kind, :atom,
    default: nil,
    doc: "the kind; its `chrome assistant_note` is the second line (`nil` on a page)"
  )

  attr(:current_user, :map, default: nil, doc: "who reads it: whether the link is offered")

  attr(:install_path, :string,
    default: nil,
    doc: "the extensions page, for a person who may install one; no link when `nil`"
  )

  @doc "The empty state: an icon, that no assistant is connected, and what one will do."
  def empty(assigns) do
    assigns = assign(assigns, :note, note(assigns.kind))

    ~H"""
    <div
      id="pb-kind-assistant"
      class="flex min-h-0 flex-1 flex-col items-center justify-center gap-2.5 px-7 py-10 text-center"
    >
      <span class="grid size-12 place-items-center rounded-[14px] border border-(--pb-border) bg-(--pb-subtle) text-(--pb-text-faint)">
        <Panels.icon name={:sparkle} size={20} />
      </span>
      <p class="m-0 mt-1 font-['Space_Grotesk'] text-[14px] font-bold text-(--pb-text)">
        {gettext("No assistant is connected")}
      </p>
      <p class="m-0 max-w-[240px] text-[12px] font-medium leading-[1.55] text-(--pb-text-3)">
        {@note}
      </p>
      <p class="m-0 max-w-[240px] text-[11px] font-medium leading-[1.55] text-(--pb-text-muted-3)">
        {gettext(
          "What it changes is an undo step like your own, shown in History, and checked before it is kept."
        )}
      </p>
      <a
        :if={@install_path}
        id="pb-kind-assistant-install"
        href={@install_path}
        class="mt-1 inline-flex h-8 items-center gap-1.5 rounded-[9px] border border-(--pb-border) bg-(--pb-float) px-3 text-[12px] font-semibold text-(--pb-focus) hover:bg-(--pb-focus-soft)"
      >
        {gettext("Find one among the extensions")}
      </a>
    </div>
    """
  end

  defp note(nil), do: note(:error)

  defp note(kind) when is_atom(kind) and kind != :error,
    do: note(Info.chrome_assistant_note(kind))

  defp note({:ok, text}), do: Gettext.gettext(MishkaCmsCore.Gettext, text)

  defp note(:error),
    do: gettext("Once one is connected, it will help you build and change this from a sentence.")
end
