# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.Application do
  @moduledoc false
  use Application
  alias ServiceContinuity.{Capacity, CountsRepo, Delivery, DeliveryRepo, DeskRepo, SouthRepo}

  @impl true
  def start(_type, _args) do
    # Before any child starts: a runtime below the security floor must not run.
    case ServiceContinuity.RuntimeFloor.check(ServiceContinuity.RuntimeFloor.current_version()) do
      :ok -> :ok
      {:error, message} -> raise message
    end

    children =
      [
        DeskRepo,
        CountsRepo,
        DeliveryRepo,
        {Phoenix.PubSub, name: ServiceContinuity.PubSub},
        Capacity
      ] ++
        optional(:south, SouthRepo) ++
        optional(:pipeline, Delivery.Pipeline) ++ [ServiceContinuityWeb.Endpoint]

    Supervisor.start_link(children, strategy: :one_for_one, name: ServiceContinuity.Supervisor)
  end

  defp optional(key, module),
    do: if(Application.fetch_env!(:service_continuity, key), do: [module], else: [])
end
