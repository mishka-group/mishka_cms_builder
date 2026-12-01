# SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
#
# SPDX-License-Identifier: Apache-2.0

defmodule MishkaCmsBuilder.HoldTest do
  @moduledoc """
  One holder per record of a `:single` kind: the first claim holds it, a second is told who
  does, the hold goes with its process or when it is let go, and every change is broadcast.
  """
  use ExUnit.Case, async: false

  alias MishkaCmsBuilder.Hold

  @moduletag :unit

  setup do
    resource_id = "rec-#{System.unique_integer([:positive])}"
    Phoenix.PubSub.subscribe(MishkaCmsCore.PubSub, Hold.topic("test.held", resource_id))
    %{id: resource_id}
  end

  defp holder(fun) do
    parent = self()

    pid =
      spawn(fn ->
        send(parent, {:claimed, fun.()})

        receive do
          {:release, release} -> send(parent, {:released, release.()})
        end

        receive do
          :stop -> :ok
        end
      end)

    assert_receive {:claimed, answer}
    {pid, answer}
  end

  test "the first claim holds the record, a second is told who holds it", %{id: id} do
    {_pid, :ok} = holder(fn -> Hold.claim("test.held", id, %{actor_id: "a", token: "t-a"}) end)
    assert_receive {:builder_hold, %{reason: :claimed, holder_id: "a", resource_id: ^id}}

    assert {:held, _pid, %{actor_id: "a", token: "t-a"}} =
             Hold.claim("test.held", id, %{actor_id: "b", token: "t-b"})

    assert {_pid, %{actor_id: "a"}} = Hold.holder("test.held", id)
  end

  test "only its holder lets a hold go, and the next claim takes it", %{id: id} do
    {pid, :ok} = holder(fn -> Hold.claim("test.held", id, %{actor_id: "a", token: "t-a"}) end)

    assert Hold.release("test.held", id, "b") == :ok
    assert {^pid, _holder} = Hold.holder("test.held", id)

    send(pid, {:release, fn -> Hold.release("test.held", id, "a") end})
    assert_receive {:released, :ok}
    assert_receive {:builder_hold, %{reason: :released, holder_id: nil, previous_id: "a"}}

    assert :ok = Hold.claim("test.held", id, %{actor_id: "b", token: "t-b"})
    send(pid, :stop)
  end

  test "a hold goes with its process", %{id: id} do
    {pid, :ok} = holder(fn -> Hold.claim("test.held", id, %{actor_id: "a", token: "t-a"}) end)
    ref = Process.monitor(pid)
    Process.exit(pid, :kill)
    assert_receive {:DOWN, ^ref, :process, ^pid, :killed}

    assert :ok = Hold.claim("test.held", id, %{actor_id: "b", token: "t-b"})
    assert {_pid, %{actor_id: "b"}} = Hold.holder("test.held", id)
    Hold.release("test.held", id, "b", :expired)
    assert_receive {:builder_hold, %{reason: :expired, holder_id: nil, previous_id: "b"}}
    assert Hold.holder("test.held", id) == nil
  end
end
