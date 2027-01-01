# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.Assistants do
  @moduledoc """
  Two fake assistants of two extensions, `helper` (`Helper`) and `rival` (`Rival`), each a plugin on
  `builder:rails` that serves the kind `test.agent` and the page editor. Each draws the Assistant tab
  itself (`Tab`): a press of "Ask" renames a step for the person on the page, through an ask. `helper` also
  takes a wish of the editor's (`take/3`): it writes the wish's words where they are about.

  `switch_off/2` takes one away from a site through its `available?`, and `forget/0` puts all back.
  """
  use Phoenix.Component

  alias MishkaCmsBuilder.{Assistant, DocumentSession, EditorSession}
  alias MishkaCmsCore.Builder.Descriptor

  @off {__MODULE__, :off}

  @doc "Takes the assistant `key` away from the site `site_id`."
  @spec switch_off(String.t(), String.t() | nil) :: :ok
  def switch_off(key, site_id), do: :persistent_term.put(@off, {key, site_id})

  @doc "Every assistant is there again."
  @spec forget() :: boolean()
  def forget, do: :persistent_term.erase(@off)

  @doc "Whether `key` is there for `site_id`."
  @spec there?(String.t(), String.t() | nil) :: boolean()
  def there?(key, site_id), do: :persistent_term.get(@off, nil) != {key, site_id}

  @doc "The descriptor of the assistant `key`, its `available?` in `module`."
  @spec descriptor(String.t(), String.t(), module()) :: Descriptor.t()
  def descriptor(key, label, module) do
    {:ok, assistant} =
      Descriptor.builder(%{
        key: key,
        kind: :ai_backend,
        label: label,
        editors: [
          "test.agent",
          "test.audit",
          "test.held",
          "page",
          "layout",
          "error-page",
          "component"
        ],
        render: Module.concat(module, Tab),
        config: Map.merge(%{available?: {module, :available?}}, takes(key))
      })

    assistant
  end

  defp takes("helper"), do: %{take: {__MODULE__, :take}}
  defp takes(_another), do: %{}

  @doc "The wish the editor hands on: each part it is about is renamed to its rule and words, or a page gets them."
  def take(%{token: token} = session, wish, person) do
    with {:ok, ask} <- Assistant.ask(token, "helper", person),
         {:ok, _session} <- wished(session, wish, asked: ask, actor: person) do
      Assistant.done(ask)
    end
  end

  defp wished(%DocumentSession{token: token}, wish, opts) do
    ops =
      for {_type, id} <- wish.targets,
          do: %{"kind" => "rename", "id" => id, "label" => "#{wish.rule}: #{wish.text}"}

    DocumentSession.apply_ops(token, ops, "Took a wish", opts)
  end

  defp wished(%EditorSession{token: token}, wish, opts) do
    template = ~s(<p id="wished" data-about="#{wish.node_id}">#{wish.text}</p>)
    ops = [%{"kind" => "insert", "parent_id" => nil, "index" => 0, "template" => template}]
    EditorSession.apply_ops(token, ops, "Took a wish", opts)
  end

  @doc "The body both draw: who it is, and the press that asks it."
  def body(assigns) do
    ~H"""
    <div id={"fake-assistant-#{@key}"}>
      <button type="button" id="fake-assistant-ask" phx-click="ask" phx-target={@myself}>Ask</button>
      <p :if={@said} id="fake-assistant-said">{@said}</p>
      <p :if={assigns[:locked]} id="fake-assistant-locked">{@locked}</p>
      <p id="fake-assistant-told">{@told}</p>
    </div>
    """
  end

  @doc "What the session says of the page as its tab is handed what the page draws."
  def told(%DocumentSession{token: token}), do: DocumentSession.locked(token) || "free"
  def told(%EditorSession{}), do: "free"

  @doc """
  A press: the person asks, the assistant renames one step, or adds a paragraph to a page, and the ask
  is over. From then on the tab hears what its page hears (`Assistant.hear/2`).
  """
  def asked(%{assigns: %{session: session, current_user: person, key: key}} = socket) do
    said =
      with {:ok, ask} <- Assistant.ask(session.token, key, person),
           {:ok, _session} <- changed(session, key, asked: ask, actor: person) do
        Assistant.done(ask)
        "Done"
      else
        {:error, sentence} -> sentence
      end

    assign(socket, :said, said)
  end

  defp changed(%DocumentSession{token: token}, key, opts) do
    ops = [%{"kind" => "rename", "id" => "fetch", "label" => "From #{key}"}]
    DocumentSession.apply_ops(token, ops, "Renamed a step", opts)
  end

  defp changed(%EditorSession{token: token}, key, opts) do
    ops = [
      %{"kind" => "insert", "parent_id" => nil, "index" => 0, "template" => "<p>From #{key}</p>"}
    ]

    EditorSession.apply_ops(token, ops, "Added a line", opts)
  end
end

for {name, key, label} <- [{Helper, "helper", "Helper"}, {Rival, "rival", "Rival"}] do
  plugin = Module.concat(MishkaCmsBuilder.Test.Assistants, name)

  defmodule plugin do
    @moduledoc "The fake assistant `#{key}` (`MishkaCmsBuilder.Test.Assistants`)."
    use MishkaInstaller.Event.Hook, event: "builder:rails"

    alias MishkaCmsBuilder.Test.Assistants

    @key key
    @label label

    @impl true
    def call(%{tabs: tabs} = payload),
      do: {:reply, %{payload | tabs: tabs ++ [Assistants.descriptor(@key, @label, __MODULE__)]}}

    def call(payload), do: {:reply, payload}

    @doc "Whether it is there for the site."
    def available?(site_id, _editor), do: Assistants.there?(@key, site_id)
  end

  defmodule Module.concat(plugin, Tab) do
    @moduledoc "The Assistant tab the fake assistant `#{key}` draws."
    use Phoenix.LiveComponent

    alias MishkaCmsBuilder.Assistant
    alias MishkaCmsBuilder.Test.Assistants

    @key key

    @impl true
    def update(%{heard: {:news, said}}, socket), do: {:ok, assign(socket, :said, said)}
    def update(%{heard: _another}, socket), do: {:ok, socket}

    def update(assigns, socket) do
      new_socket =
        socket
        |> assign(assigns)
        |> assign(key: @key, told: Assistants.told(assigns.session))
        |> assign_new(:said, fn -> nil end)

      {:ok, new_socket}
    end

    @impl true
    def render(assigns), do: Assistants.body(assigns)

    @impl true
    def handle_event("ask", _params, socket) do
      :ok = Assistant.hear(__MODULE__, socket.assigns.id)
      {:noreply, Assistants.asked(socket)}
    end
  end
end
