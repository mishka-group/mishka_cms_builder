# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.Plugins.BuilderGraphProbe do
  @moduledoc """
  A plugin that tells the process which renamed something on a graph that the editor announced it
  on `builder:node:after_rename`.

  Registered by the test that needs it rather than by the application, so a normal boot pays nothing.
  """
  use MishkaInstaller.Event.Hook, event: "builder:node:after_rename"

  @impl true
  def call(summary) do
    send(self(), {__MODULE__, summary})
    {:reply, summary}
  end
end
