# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.KindAssistant do
  @moduledoc """
  The Assistant tab of an editor kind's right rail while no assistant is connected: an honest
  empty state, with no sample chat, no input and no Send.

  The builder seeds the tab (key `assistant`) for every kind. A plugin that hands a `:rail_tab`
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
    required: true,
    doc: "the kind; its `chrome assistant_note` is the second line"
  )

  attr(:current_user, :map, default: nil, doc: "who reads it: whether the link is offered")

  attr(:install_path, :string,
    default: nil,
    doc: "the extensions page, for a person who may install one; no link when `nil`"
  )

  @doc "The empty state: an icon, that no assistant is connected, and what one will do."
  def empty(assigns) do
    assigns = assign(assigns, :note, note(Info.chrome_assistant_note(assigns.kind)))

    ~H"""
    <div id="pb-kind-assistant" class="flex flex-col items-center gap-2 px-6 py-10 text-center">
      <span class="grid size-10 place-items-center rounded-full bg-[#f2f1ec] text-[#8a877f]">
        <Panels.icon name={:sparkle} size={18} />
      </span>
      <p class="m-0 text-[13px] font-bold text-[#1b1a18]">{gettext("No assistant is connected")}</p>
      <p class="m-0 text-[12px] font-medium leading-[1.5] text-[#6d6a63]">{@note}</p>
      <a
        :if={@install_path}
        id="pb-kind-assistant-install"
        href={@install_path}
        class="text-[12px] font-semibold text-[#4f4bcc] hover:underline"
      >
        {gettext("Find one among the extensions")}
      </a>
    </div>
    """
  end

  defp note({:ok, text}), do: Gettext.gettext(MishkaCmsCore.Gettext, text)

  defp note(:error),
    do: gettext("Once one is connected, it will help you build and change this from a sentence.")
end
