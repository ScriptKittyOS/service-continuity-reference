# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule LabRun do
  @moduledoc "Integration checks against the local test DB only. Runs must be exclusive."
  alias ServiceContinuity.{Delivery, DeskRepo, Scheduling}

  def check_database! do
    true = Mix.env() == :test

    [["continuity_test", "sc_north"]] =
      DeskRepo.query!("SELECT current_database(), current_user").rows

    nil = Process.whereis(Delivery.Consumer)
  end

  def clean! do
    DeskRepo.query!("UPDATE bookings SET cancelled = true WHERE NOT cancelled")
    drain_all(0)
  end

  def drain_all(n) do
    case Delivery.drain() do
      0 -> n
      k -> drain_all(n + k)
    end
  end

  def main(["commit"]) do
    clean!()
    id = Ecto.UUID.generate()
    {:ok, :created} = Scheduling.reserve(id, "benefits", 11)
    File.mkdir_p!("artifacts")
    File.write!("artifacts/restart-id", id)
    IO.puts("Committed booking with worker offline. Halting first BEAM.")
    System.halt(0)
  end

  def main(["recover"]) do
    id = File.read!("artifacts/restart-id")
    [%{ticket: ^id}] = Scheduling.active("benefits")
    [%{ticket: ^id, delivered: false} | _] = Scheduling.recent()
    {:ok, :replayed} = Scheduling.reserve(id, "benefits", 11)
    1 = Delivery.drain()
    0 = Delivery.drain()
    [%{ticket: ^id, delivered: true} | _] = Scheduling.recent()
    File.rm!("artifacts/restart-id")
    IO.puts("PASS fresh BEAM recovered booking, retry and pending event exactly once locally.")
  end

  def main(["measure"]) do
    clean!()
    rounds = 10
    widths = [1, 8, 32]
    [[version]] = DeskRepo.query!("SHOW server_version").rows
    [[history]] = DeskRepo.query!("SELECT count(*) FROM bookings").rows
    {compiler, 0} = System.cmd("rustc", ["--version"])
    File.mkdir_p!("artifacts")
    run_id = Ecto.UUID.generate()

    result = %{
      run_id: run_id,
      utc: DateTime.utc_now(),
      database: version,
      version: to_string(Application.spec(:service_continuity, :vsn)),
      revision: System.get_env("SC_REVISION", "unversioned"),
      source_sha256: source_hash(),
      host: System.get_env("SC_MACHINE", "unspecified"),
      platform: to_string(:erlang.system_info(:system_architecture)),
      otp: to_string(:erlang.system_info(:system_version)),
      elixir: System.version(),
      rust: String.trim(compiler),
      schedulers: System.schedulers_online(),
      pool: DeskRepo.config()[:pool_size],
      initial_north_history: history,
      workload:
        "fixed order, 1 slot per wave, unique random tickets, no HTTP, worker paused, no discarded warmups",
      samples: for(width <- widths, do: group(width, rounds))
    }

    file = "artifacts/contended-#{run_id}.json"
    File.write!(file, Jason.encode!(result, pretty: true) <> "\n", [:exclusive])
    IO.puts("Evidence: " <> file)

    for g <- result.samples do
      IO.puts(inspect(Map.drop(g, [:waves])))
    end
  end

  # One reservation with a new ticket: its time in microseconds and its status.
  defp timed_reserve(slot) do
    id = Ecto.UUID.generate()
    {us, status} = :timer.tc(fn -> Scheduling.reserve(id, "documents", slot) end)
    {us, elem(status, 1)}
  end

  # `width` new tickets race for the same window at once.
  defp wave(width, slot) do
    Task.async_stream(1..width, fn _ -> timed_reserve(slot) end,
      max_concurrency: width,
      timeout: 10_000
    )
    |> Enum.map(fn {:ok, v} -> v end)
  end

  defp group(width, rounds) do
    waves =
      for round <- 1..rounds do
        slot = rem(round, 12)
        {elapsed, results} = :timer.tc(fn -> wave(width, slot) end)

        1 = Enum.count(results, &(elem(&1, 1) == :created))
        true = Enum.count(results, &(elem(&1, 1) == :taken)) == width - 1
        [%{ticket: id, slot: ^slot}] = Scheduling.active("documents")
        {:ok, :cancelled} = Scheduling.cancel(id)
        [] = Scheduling.active("documents")

        %{
          wave: round,
          wall_us: elapsed,
          requests: Enum.map(results, fn {us, outcome} -> %{us: us, outcome: outcome} end)
        }
      end

    {drain_us, delivered} = :timer.tc(fn -> drain_all(0) end)
    true = delivered == 2 * rounds
    times = for wave <- waves, request <- wave.requests, do: request.us
    sorted = Enum.sort(times)
    pct = fn p -> Enum.at(sorted, ceil(length(times) * p) - 1) end

    %{
      concurrency: width,
      attempts: length(times),
      winners: rounds,
      expected_conflicts: length(times) - rounds,
      p50_us: pct.(0.5),
      p95_us: pct.(0.95),
      p99_us: pct.(0.99),
      local_deliveries: delivered,
      drain_us: drain_us,
      waves: waves
    }
  end

  defp source_hash do
    paths = ~w(mix.exs mix.lock) ++ Path.wildcard("{native,config,lib,scripts,priv}/**/*")

    paths
    |> Enum.filter(&File.regular?/1)
    |> Enum.reject(&String.starts_with?(&1, "priv/bin/"))
    |> Enum.sort()
    |> Enum.map(fn f -> [f, 0, File.read!(f), 0] end)
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end
end

LabRun.check_database!()
LabRun.main(System.argv())
