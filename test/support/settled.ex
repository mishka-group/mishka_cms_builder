# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.Test.Settled do
  @moduledoc """
  Waits for a page of a LiveView test until it is done (`settled/1`). `MishkaCmsBuilder.LiveCase`
  imports it; a test on the core's `ConnCase` imports it itself.
  """
  import ExUnit.Assertions, only: [assert_receive: 1]

  alias Phoenix.LiveViewTest

  @looks 200

  @doc """
  Waits until the page `view` is done, and answers the page: no message waits in its mailbox, and
  neither it nor one of its components runs an async read, both seen at the same instant.

  A page's reads come in chains: a table asked again while it reads starts the second read when the
  first has answered, a table drawn by one read starts its own, and a broadcast is read after a
  message the page sends itself. `render/1` waits for the messages before it and `render_async/2`
  for the reads that run when it is called, so either passes only while the chain is no longer than
  the count of them. This looks from inside the page's process, between two of its messages: a read
  that runs is waited for, and a message that waits is handled before the next look, which comes
  behind it.

      view |> element("#pb-history-every") |> render_click()
      assert view |> settled() |> has_text?("#pb-sheet", "A person's change")

  What a page does later by a timer is not waited for. A page that always has more to do raises after
  #{@looks} looks: wait there for the event itself, with `assert_receive` and a pattern. Do the same
  where a test waits for one event it can name, and for a read the test itself holds open.
  """
  @spec settled(struct()) :: struct()
  def settled(%LiveViewTest.View{} = view), do: settled(view, at_work(view), @looks)

  defp settled(view, {[], 0}, _looks) do
    _html = LiveViewTest.render(view)
    view
  end

  defp settled(view, {reads, waiting}, 0) do
    raise "#{inspect(view.module)} is not done after #{@looks} looks: #{waiting} messages waiting, " <>
            "reads running: #{inspect(reads)}. Wait for the event itself with assert_receive."
  end

  defp settled(view, {[], _waiting}, looks), do: settled(view, at_work(view), looks - 1)

  defp settled(view, {_reads, _waiting}, looks) do
    _html = LiveViewTest.render_async(view)
    settled(view, at_work(view), looks - 1)
  end

  defp at_work(%{pid: pid}) do
    test = self()
    look = make_ref()

    :sys.replace_state(pid, fn page ->
      {:message_queue_len, waiting} = Process.info(self(), :message_queue_len)
      send(test, {look, reads(page), waiting})
      page
    end)

    assert_receive {^look, reads, waiting}
    {reads, waiting}
  end

  defp reads(%{socket: socket, components: {components, _ids, _next}}) do
    parts = for {_cid, {_module, _id, _assigns, private, _prints}} <- components, do: private

    for private <- [socket.private | parts],
        {name, _task} <- Map.get(private, :live_async, %{}),
        do: name
  end
end
