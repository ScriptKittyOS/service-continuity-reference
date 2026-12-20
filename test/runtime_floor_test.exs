# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.RuntimeFloorTest do
  use ExUnit.Case, async: false

  alias ServiceContinuity.RuntimeFloor

  for version <- ["28.5.0.8", "28.5.0.10", "28.10", "29.1.2", "29.1.2.1", "29.2"] do
    test "accepts #{version}" do
      assert RuntimeFloor.check(unquote(version)) == :ok
    end
  end

  for version <- [
        "28.5.0.7",
        "29.1.1",
        "27.3.4.20",
        "30.0",
        "",
        "garbage",
        "28.5.0.8-rc1",
        "28.",
        "28.5",
        "29"
      ] do
    test "refuses #{inspect(version)}" do
      assert {:error, message} = RuntimeFloor.check(unquote(version))
      assert message =~ "CVE-2026-42789"
      assert message =~ inspect(unquote(version)) or message =~ unquote(version)
    end
  end

  test "the message names the found version and the floor" do
    assert {:error, message} = RuntimeFloor.check("28.5.0.7")
    assert message =~ "28.5.0.7"
    assert message =~ "28.5.0.8"
  end

  test "refuses a value that is not text" do
    assert {:error, _} = RuntimeFloor.check(nil)
  end

  test "reads a real version on this machine" do
    assert RuntimeFloor.running_version() =~ ~r/\A\d+(\.\d+)*\z/
  end

  describe "application start" do
    setup do
      on_exit(fn -> Application.delete_env(:service_continuity, :otp_version_override) end)
    end

    test "raises before starting any child when the version is refused" do
      Application.put_env(:service_continuity, :otp_version_override, "28.5.0.7")

      assert_raise RuntimeError, ~r/CVE-2026-42789/, fn ->
        ServiceContinuity.Application.start(:normal, [])
      end
    end

    test "does not raise for an accepted version before it reaches the children" do
      Application.put_env(:service_continuity, :otp_version_override, "28.5.0.8")
      # The children are already running in the test VM, so the supervisor name
      # is taken: that error proves the floor check passed.
      assert {:error, {:already_started, _}} = ServiceContinuity.Application.start(:normal, [])
    end
  end
end
