# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.MediaForm do
  @moduledoc """
  The Media library's own form in the editor's Media sheet: the upload box, and the details of a file
  once a card's Edit opened them in it.

  Edit opens its file with `send_update/2` and the page does not know which, so a form drawn again
  without a `record_id` goes back to the upload box. The sheet is drawn with the whole page, at every
  change in the editor; this component draws the form again only when the site, the folder or the
  person changed, so the details stay while they are typed.

  It tells the page when it holds changes (`notify_dirty`).

  The form stands at the top of the sheet's one scrolling column. Core's Edit action focuses
  `#media-upload-card`, the Media page's own card, so the form carries that id here too: a person
  far down the files is brought up to the form their press filled.
  """
  use Phoenix.LiveComponent

  alias MishkaCmsCore.Runtime.Media
  alias MishkaGervaz.Resource.Info

  @impl true
  def render(assigns) do
    ~H"""
    <div id={@id}>
      <div id="media-upload-card" tabindex="-1" class="scroll-mt-3 focus:outline-none">
        <.live_component
          module={MishkaGervaz.Form.Web.Live}
          id={Info.Form.component_id(Media)}
          resource={Media}
          current_user={@current_user}
          hidden_fields={(@site_id && [:site_id]) || []}
          submit={false}
          defaults={%{site_id: @site_id, media_category_id: @category_id}}
          notify_dirty
        />
      </div>
    </div>
    """
  end
end
