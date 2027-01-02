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
  """
  use Phoenix.LiveComponent

  alias MishkaCmsCore.Runtime.Media
  alias MishkaGervaz.Resource.Info

  @impl true
  def render(assigns) do
    ~H"""
    <div id={@id}>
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
    """
  end
end
