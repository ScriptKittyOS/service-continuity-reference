# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.ResilienceTest do
  use ServiceContinuity.Lab

  test "two drainers cannot duplicate any inbox entry and batches are bounded" do
    for i <- 0..11, do: assert({:ok, :created} = Scheduling.reserve(key(), "permits", i))
    assert Delivery.drain() == 8
    assert race(2, &Delivery.drain/0) == %{0 => 1, 4 => 1}
    assert Delivery.drain() == 0
    assert Enum.all?(Scheduling.recent(), & &1.delivered)
  end

  test "kill consumer, recover subscriptions, replay undelivered event" do
    start_supervised!(Delivery.Pipeline)
    pid = Process.whereis(Delivery.Consumer)
    clock = Process.whereis(Delivery.Clock)
    repo = Process.whereis(DeskRepo)
    :ok = :sys.suspend(clock)
    id = key()
    assert {:ok, :created} = Scheduling.reserve(id, "documents", 4)
    assert [%{ticket: ^id, delivered: false} | _] = Scheduling.recent()
    Process.exit(pid, :kill)

    eventually(fn ->
      p = Process.whereis(Delivery.Consumer)
      is_pid(p) and p != pid
    end)

    eventually(fn -> hd(Scheduling.recent()).delivered end)
    assert Process.whereis(DeskRepo) == repo
    assert [%{ticket: ^id}] = Scheduling.active("documents")
    assert Delivery.drain() == 0
  end

  test "a helper that dies while idle is noticed and started again" do
    eventually(fn -> Capacity.hint([]) == {:ok, 0} end)
    port = :sys.get_state(Capacity)
    {:os_pid, pid} = Port.info(port, :os_pid)
    {_, 0} = System.cmd("kill", ["-KILL", Integer.to_string(pid)])
    # No request is waiting, so the owner learns of the exit from its mailbox.
    eventually(fn -> :sys.get_state(Capacity) == nil end)
    eventually(fn -> is_port(:sys.get_state(Capacity)) and :sys.get_state(Capacity) != port end)
    assert Capacity.hint([]) == {:ok, 0}
  end

  test "real native subprocess exits independently, bookings survive, helper recovers" do
    eventually(fn -> Capacity.hint([]) == {:ok, 0} end)
    port = :sys.get_state(Capacity)
    {:os_pid, pid} = Port.info(port, :os_pid)
    {_, 0} = System.cmd("kill", ["-KILL", Integer.to_string(pid)])
    eventually(fn -> Capacity.hint([]) == :unavailable end)
    assert {:ok, :created} = Scheduling.reserve(key(), "benefits", 1)
    eventually(fn -> Capacity.hint(Scheduling.active("benefits")) == {:ok, 2} end)
    assert :full = Capacity.hint(for i <- 0..11, do: %{slot: i})
  end
end
