# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilderWeb.Live.OpenToAgents do
  @moduledoc """
  "Open to agents": the documents whose agent switch is on (`MishkaCmsBuilder.AgentAccess`), in a
  section of a dashboard page away from the editor. The builder adds it to the MCP hub as a
  `:panel` part (`MishkaCmsBuilder.Plugins.HubOpenToAgents`), drawn with the page's `context`
  (`%{actor:}`).

  It is two gervaz pieces of `MishkaCmsBuilder.AgentAccess`:

    * the table: kind, name (a page's title with its short name under it), site (for a master), who
      turned agents on and when, with a search by title or name, a Kind filter, Open in its editor and Turn off. It follows every switch as it moves
      (`"builder_agent_access:created"`, `…:destroyed`), so a switch turned in an editor shows here
      at once, and one turned off here closes the agents' way in the editor at once;
    * "Open to agents…", a form under the head that opens and closes in the browser: a kind, then
      a searchable picker of the documents of it that are not open yet
      (`MishkaCmsBuilder.OpenToAgents.candidates/2`). Saved, it closes.

  Both run the switch's own actions as the reader (`:turn_on`, `:master_turn_on`, `:turn_off`,
  `:master_turn_off`), so the editor's policy holds here too: a site user reaches its own site's
  documents, a master every site's and the shared components.

  ## Test ids

  `open-to-agents` (the section), `open-to-agents-new` (the button, `aria-expanded`),
  `open-to-agents-form-box` (`hidden` while closed), `open-to-agents-table`, `open-to-agents-form`.
  """
  use Phoenix.LiveComponent
  use Gettext, backend: MishkaCmsCore.Gettext

  alias MishkaCmsBuilder.{AgentAccess, Presence}
  alias MishkaCmsBuilderWeb.Live.Panels
  alias MishkaCmsBuilderWeb.Paths
  alias MishkaCmsCore.Accounts.Helper
  alias MishkaCmsCore.Runtime.Authoring.Section
  alias Phoenix.LiveView.JS

  @box "#open-to-agents-form-box"
  @button "#open-to-agents-new"

  @impl true
  def update(assigns, socket) do
    new_socket =
      socket
      |> assign(:id, assigns.id)
      |> assign(:actor, get_in(assigns, [:context, :actor]))

    {:ok, new_socket}
  end

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :resource, AgentAccess)

    ~H"""
    <section
      id="open-to-agents"
      class="rounded-2xl border border-[#ecebe6] bg-white shadow-[0_1px_2px_rgba(30,28,24,0.04)]"
      aria-labelledby="open-to-agents-title"
    >
      <div class="flex flex-wrap items-start justify-between gap-3 px-5 pt-[18px] pb-3">
        <div class="flex min-w-0 flex-[1_1_320px] items-start gap-3">
          <span class="flex size-9 flex-none items-center justify-center rounded-[11px] bg-[#f2f1fc] text-[#4f4bcc]">
            <Panels.icon name={:bot} size={18} />
          </span>
          <div class="min-w-0">
            <h2
              id="open-to-agents-title"
              class="m-0 font-['Space_Grotesk',sans-serif] text-[15px] font-semibold text-[#17161a]"
            >
              {gettext("Open to agents")}
            </h2>
            <p class="m-0 mt-0.5 text-xs leading-[1.55] font-medium text-[#6f6d68]">
              {gettext(
                "The pages, layouts, error pages, components and workflows an agent may read and change, each opened by a person here or in its editor's Assistant tab."
              )}
            </p>
          </div>
        </div>
        <button
          type="button"
          id="open-to-agents-new"
          aria-expanded="false"
          aria-controls="open-to-agents-form-box"
          phx-click={toggle()}
          class="inline-flex h-9 flex-none cursor-pointer items-center justify-center gap-[7px] rounded-[10px] border border-[#ecebe6] bg-white px-[13px] text-xs font-bold text-[#3a382f] hover:bg-[#faf9f6] aria-expanded:border-[#d9d7f5] aria-expanded:bg-[#f2f1fc] aria-expanded:text-[#4f4bcc] max-[640px]:h-11 max-[640px]:w-full"
        >
          <Panels.icon name={:plus} size={13} />
          {gettext("Open to agents…")}
        </button>
      </div>

      <div
        id="open-to-agents-form-box"
        hidden
        class="mx-5 mb-3 rounded-xl border border-[#e4e2f7] bg-[#faf9fe] px-4 py-3"
      >
        <p class="m-0 mb-2 text-[12px] font-semibold text-[#3a382f]">
          {gettext("Pick a document, then save to let agents work on it.")}
        </p>
        <.live_component
          module={MishkaGervaz.Form.Web.Live}
          id="open-to-agents-form"
          resource={@resource}
          current_user={@actor}
        />
      </div>

      <div class="px-5 pb-4">
        <.live_component
          module={MishkaGervaz.Table.Web.Live}
          id="open-to-agents-table"
          resource={@resource}
          current_user={@actor}
        />
      </div>
    </section>
    """
  end

  defp toggle do
    JS.toggle_attribute({"hidden", ""}, to: @box)
    |> JS.toggle_attribute({"aria-expanded", "true", "false"}, to: @button)
  end

  @doc "What the form does once it saved: it closes, and the button says so."
  @spec saved() :: JS.t()
  def saved do
    JS.set_attribute({"hidden", ""}, to: @box)
    |> JS.set_attribute({"aria-expanded", "false"}, to: @button)
  end

  @doc """
  The address of the editor `access`'s document opens in: the builder's for a page, a layout, an
  error page or a component, the kind's own for a kind's record (from `"builder:agent:documents"`),
  `nil` for one that is gone, and for an archived one of the builder's own, which its editor does not open.
  """
  @spec editor_path(struct()) :: String.t() | nil
  def editor_path(%{section: :kind, document: %{path: path}}) when is_binary(path), do: path
  def editor_path(%{section: :kind}), do: nil
  def editor_path(%{document: document}) when is_nil(document) or document.archived, do: nil
  def editor_path(%{section: section, document_id: id}), do: Paths.builder_path(section, id)

  @doc "The Kind cell: Page, Layout, Error page, Component, or the kind's own word."
  def kind_cell(assigns) do
    assigns = Map.put(assigns, :label, kind_label(assigns.record))

    ~H"""
    <span class="inline-flex items-center rounded-full bg-[#f2f1ec] px-2.5 py-0.5 text-[11px] font-bold text-[#5c5a55]">
      {@label}
    </span>
    """
  end

  defp kind_label(%{section: :kind, document: %{noun: noun}}) when is_binary(noun),
    do: Gettext.gettext(MishkaCmsCore.Gettext, noun)

  defp kind_label(%{section: :kind, kind: key}), do: key

  defp kind_label(%{section: section}), do: section |> Section.normalize() |> Section.label()

  @doc """
  The Name cell: the document's name, or a page's title with the short name under it, marked when it
  is archived; or that it is gone.
  """
  def name_cell(assigns) do
    ~H"""
    <span :if={@record.document[:name]} class="flex min-w-0 items-center gap-2">
      <span class="flex min-w-0 flex-col">
        <span class="min-w-0 truncate text-[13px] font-semibold text-[#17161a]">
          {@record.document[:title] || @record.document.name}
        </span>
        <span
          :if={@record.document[:title]}
          class="min-w-0 truncate text-[11.5px] font-medium text-[#7c7a75]"
        >
          {@record.document.name}
        </span>
      </span>
      <span
        :if={@record.document[:archived]}
        class="flex-none rounded-full bg-[#f2f1ec] px-2 py-0.5 text-[10.5px] font-bold text-[#5c5a55]"
      >
        {gettext("Archived")}
      </span>
    </span>
    <span
      :if={!@record.document[:name]}
      class="block text-[12.5px] font-medium text-[#7c7a75] italic"
    >
      {gettext("Gone")}
    </span>
    """
  end

  @doc "The Site cell, for a master: the site's name, or Shared for a shared component."
  def site_cell(assigns) do
    assigns = Map.put(assigns, :name, assigns.record.site && assigns.record.site.name)

    ~H"""
    <MishkaCmsCore.CoreComponents.site_cell global?={is_nil(@record.site_id)} name={@name} />
    """
  end

  @doc """
  The Turned on cell: who turned agents on, as `viewer` may see them, and when. The viewer's own
  switch reads You. An account the viewer's read did not return is a master's, so it reads "A master",
  as the rest of the hub's page says. An account of the viewer's site whose address the viewer may not
  read (a site admin without the user area, under the core's field policy) reads "Another admin of
  this site"; anyone else reads their address.
  """
  def by_cell(assigns) do
    assigns =
      Map.merge(assigns, %{
        name: by_name(assigns.record, assigns.viewer),
        ago: Panels.ago(assigns.record.inserted_at)
      })

    ~H"""
    <span class="flex min-w-0 flex-col">
      <span class="break-words text-[12.5px] font-semibold text-[#17161a]">{@name}</span>
      <span
        id={"pb-agents-on-at-#{@record.id}"}
        class="whitespace-nowrap text-[11.5px] font-medium text-[#7c7a75]"
        {Panels.own_clock(@record.inserted_at)}
      >{@ago}</span>
    </span>
    """
  end

  defp by_name(%{turned_on_by_id: id}, %{id: id}) when is_binary(id), do: gettext("You")

  defp by_name(%{turned_on_by: nil, turned_on_by_id: id}, _viewer) when is_binary(id),
    do: gettext("A master")

  defp by_name(%{turned_on_by: user}, viewer) do
    case {Helper.visible_to(user, viewer), Helper.master_user?(user)} do
      {nil, true} -> gettext("A master")
      {nil, false} -> gettext("Another admin of this site")
      _named -> Presence.name(user, viewer)
    end
  end
end
