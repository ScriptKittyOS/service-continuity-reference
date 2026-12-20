# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.Capacity do
  @moduledoc """
  Owns a local Port. Only an occupancy bitset crosses the boundary.
  A port failure temporarily disables hints. No booking depends on a hint.
  """
  use GenServer
  import Bitwise
  def start_link(_), do: GenServer.start_link(__MODULE__, nil, name: __MODULE__)

  def hint(bookings) do
    mask = Enum.reduce(bookings, 0, fn %{slot: i}, bits -> bits ||| 1 <<< i end)
    GenServer.call(__MODULE__, {:hint, mask}, 350)
  catch
    :exit, _ -> :unavailable
  end

  @impl true
  def init(nil) do
    Process.flag(:trap_exit, true)
    send(self(), :launch)
    {:ok, nil}
  end

  @impl true
  def handle_call({:hint, _}, _, nil), do: {:reply, :unavailable, nil}

  def handle_call({:hint, mask}, _, port) do
    # One outstanding request. Discard the port on timeout to avoid late replies.
    Port.command(port, <<mask::16>>)

    receive do
      {^port, {:data, <<i>>}} when i < 11 -> {:reply, {:ok, i}, port}
      {^port, {:data, <<255>>}} -> {:reply, :full, port}
      {^port, {:exit_status, _}} -> {:reply, :unavailable, retry()}
    after
      200 ->
        if Port.info(port), do: Port.close(port)
        {:reply, :unavailable, retry()}
    end
  rescue
    ArgumentError -> {:reply, :unavailable, retry()}
  end

  @impl true
  def handle_info(:launch, nil) do
    path = Application.app_dir(:service_continuity, "priv/bin/capacity")
    port = Port.open({:spawn_executable, path}, [:binary, :exit_status, :use_stdio])
    {:noreply, port}
  rescue
    ErlangError -> {:noreply, retry()}
    ArgumentError -> {:noreply, retry()}
  end

  def handle_info({port, {:exit_status, _}}, port), do: {:noreply, retry()}
  def handle_info({:EXIT, port, _}, port), do: {:noreply, retry()}
  def handle_info(_, port), do: {:noreply, port}

  defp retry do
    Process.send_after(self(), :launch, 1500)
    nil
  end
end
