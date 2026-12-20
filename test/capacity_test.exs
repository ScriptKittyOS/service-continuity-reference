# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.CapacityTest do
  # The helper is only a hint. When it is slow or gone, callers get :unavailable.
  use ServiceContinuity.Lab

  defp helper_os_pid do
    {:os_pid, pid} = :sys.get_state(Capacity) |> Port.info(:os_pid)
    Integer.to_string(pid)
  end

  test "a helper that stops answering times out as :unavailable, then comes back" do
    eventually(fn -> Capacity.hint([]) == {:ok, 0} end)
    pid = helper_os_pid()
    {_, 0} = System.cmd("kill", ["-STOP", pid])

    try do
      assert Capacity.hint([]) == :unavailable
    after
      # The stopped helper is no longer wanted. Make sure it does not linger.
      System.cmd("kill", ["-KILL", pid])
    end

    eventually(fn -> Capacity.hint([%{slot: 0}]) == {:ok, 1} end)
  end

  test "unrelated messages sent to the helper owner are ignored" do
    eventually(fn -> Capacity.hint([]) == {:ok, 0} end)
    send(Capacity, :something_else)
    assert Capacity.hint([]) == {:ok, 0}
  end
end
