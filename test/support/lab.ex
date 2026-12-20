# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.Lab do
  @moduledoc false
  use ExUnit.CaseTemplate
  alias ServiceContinuity.{Delivery, DeskRepo, SouthRepo}

  using do
    quote do
      alias ServiceContinuity.{
        Capacity,
        CountsRepo,
        Delivery,
        DeliveryRepo,
        DeskRepo,
        Reporting,
        Scheduling,
        SouthRepo
      }

      import ServiceContinuity.Lab
    end
  end

  setup do
    for repo <- [DeskRepo, SouthRepo] do
      [["continuity_test"]] = repo.query!("SELECT current_database()").rows
      repo.query!("UPDATE bookings SET cancelled=true WHERE NOT cancelled")
    end

    flush()
    :ok
  end

  defp flush do
    if Delivery.drain() > 0, do: flush()
  end

  def key, do: Ecto.UUID.generate()
  def eventually(fun, tries \\ 120)
  def eventually(fun, 0), do: assert(fun.())

  def eventually(fun, n) do
    if fun.(),
      do: true,
      else:
        (
          Process.sleep(25)
          eventually(fun, n - 1)
        )
  end

  def race(n, fun) do
    1..n
    |> Task.async_stream(fn _ -> fun.() end, max_concurrency: n, timeout: 10_000)
    |> Enum.map(fn {:ok, v} -> v end)
    |> Enum.frequencies()
  end

  def denied(fun) do
    err = assert_raise Postgrex.Error, fun
    assert err.postgres.code == :insufficient_privilege
  end
end
