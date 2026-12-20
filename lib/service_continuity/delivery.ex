# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.Delivery do
  @moduledoc """
  Single-statement simulated delivery. The events table is the durable queue.
  A duplicate race is benign because the inbox key is unique. No network effects.
  """
  alias ServiceContinuity.DeliveryRepo

  def drain do
    result =
      DeliveryRepo.query!("""
      INSERT INTO inbox(event_id)
        SELECT e.id FROM events e WHERE NOT EXISTS
          (SELECT FROM inbox i WHERE e.id=i.event_id)
        ORDER BY e.id LIMIT 8
      ON CONFLICT (event_id) DO NOTHING
      """)

    if result.num_rows > 0,
      do: Phoenix.PubSub.broadcast(ServiceContinuity.PubSub, "desk:north", :changed)

    result.num_rows
  end

  defmodule Pipeline do
    @moduledoc false
    use Supervisor
    def start_link(_), do: Supervisor.start_link(__MODULE__, [], name: __MODULE__)
    @impl true
    def init(_) do
      # Replace both ends together so subscriptions and demand are rebuilt.
      Supervisor.init([ServiceContinuity.Delivery.Clock, ServiceContinuity.Delivery.Consumer],
        strategy: :one_for_all
      )
    end
  end

  defmodule Clock do
    @moduledoc "Emit work permits only when requested. No unbounded queue of ticks."
    use GenStage
    def start_link(_), do: GenStage.start_link(__MODULE__, 0, name: __MODULE__)
    @impl true
    def init(0), do: {:producer, 0, buffer_size: 1}
    @impl true
    def handle_demand(n, 0) do
      Process.send_after(self(), :poll, 500)
      {:noreply, [], n}
    end

    def handle_demand(n, outstanding), do: {:noreply, [], n + outstanding}
    @impl true
    def handle_info(:poll, n) when n > 0 do
      if n > 1, do: Process.send_after(self(), :poll, 500)
      {:noreply, [:poll], n - 1}
    end
  end

  defmodule Consumer do
    @moduledoc false
    use GenStage
    require Logger
    def start_link(_), do: GenStage.start_link(__MODULE__, [], name: __MODULE__)
    @impl true
    def init([]),
      do:
        {:consumer, nil,
         subscribe_to: [{ServiceContinuity.Delivery.Clock, max_demand: 1, min_demand: 0}]}

    @impl true
    def handle_events([:poll], _, state) do
      ServiceContinuity.Delivery.drain()
      {:noreply, [], state}
    rescue
      e in [DBConnection.ConnectionError, Postgrex.Error] ->
        Logger.warning("inbox unavailable: #{inspect(e.__struct__)}")
        {:noreply, [], state}
    end
  end
end
