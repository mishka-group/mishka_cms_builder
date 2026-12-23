# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.AssistantStub do
  @moduledoc """
  An assistant that answers in the page editor's own chat (its descriptor's `run`), with the answer
  the test writes, for exercising the ops seam end to end. A plugin on `builder:rails`:

      MishkaCmsCore.Test.Installer.register!(AssistantStub, "builder:rails")
      AssistantStub.answer([%{kind: :insert, parent_id: nil, index: 0, template: "<figure></figure>"}])

  The answer lives in application env because `reply/3` runs in the LiveView's process, not the
  test's; a suite using this stub must not be `async: true`. Every call is posted back to the
  process that set the answer, which is how a test sees the `opts` the function was handed.
  """
  use MishkaInstaller.Event.Hook, event: "builder:rails"

  alias MishkaCmsCore.Builder.Descriptor

  @impl MishkaInstaller.Event.Hook
  def call(%{tabs: tabs} = payload) do
    {:ok, assistant} =
      Descriptor.builder(%{
        key: "stub",
        kind: :ai_backend,
        label: "Stub (test backend)",
        run: {__MODULE__, :reply}
      })

    {:reply, %{payload | tabs: tabs ++ [assistant]}}
  end

  def call(payload), do: {:reply, payload}

  @doc "What the page editor's chat calls for each message."
  def reply(prompt, scope, opts) do
    answer = Application.fetch_env!(:mishka_cms_core, :test_ai_answer)
    send(Keyword.fetch!(answer, :watcher), {:asked, prompt, opts})

    # AN EDIT THAT LANDS WHILE THE MODEL IS THINKING. The canvas is its own process and does not stop
    # for the rail, so a test asks for one here — through the token `opts` carries.
    Enum.each(
      Keyword.fetch!(answer, :meanwhile),
      &MishkaCmsBuilder.EditorSession.apply_op(Keyword.fetch!(opts, :token), &1)
    )

    {:ok,
     %{
       role: :ai,
       text: "Done: #{prompt}",
       plain: "Edited the document.",
       scope: scope[:label],
       ops: Keyword.fetch!(answer, :ops)
     }}
  end

  @doc "The ops the next answer will carry, and the ops that land while it is being written."
  @spec answer([map()], [map()]) :: :ok
  def answer(ops, meanwhile \\ []),
    do:
      Application.put_env(:mishka_cms_core, :test_ai_answer,
        ops: ops,
        meanwhile: meanwhile,
        watcher: self()
      )
end
