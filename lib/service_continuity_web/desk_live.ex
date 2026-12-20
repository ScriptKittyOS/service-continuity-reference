# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuityWeb.DeskLive do
  use Phoenix.LiveView
  alias ServiceContinuity.{Capacity, Reporting, Scheduling}
  @impl true
  def mount(_, _, socket) do
    if connected?(socket) do
      Scheduling.subscribe()
      Process.send_after(self(), :sync, 4000)
    end

    {:ok,
     socket
     |> assign(
       service: "documents",
       slots: %{},
       events: [],
       counts: nil,
       connected: connected?(socket),
       ready: false,
       hint: :unavailable,
       message: nil,
       last: nil,
       key: Ecto.UUID.generate()
     )
     |> refresh()}
  end

  @impl true
  def handle_info(:changed, socket), do: {:noreply, refresh(socket)}

  def handle_info(:sync, socket) do
    socket = refresh(socket)
    Process.send_after(self(), :sync, 4000)
    {:noreply, socket}
  end

  @impl true
  def handle_event("service", %{"name" => s}, socket) when s in ~w(documents benefits permits) do
    {:noreply,
     socket
     |> assign(service: s, message: nil, last: nil, slots: %{}, key: Ecto.UUID.generate())
     |> refresh()}
  end

  def handle_event(
        "reserve",
        %{"slot" => slot, "key" => key, "service" => s},
        %{assigns: %{key: key, service: s, ready: true}} = socket
      )
      when is_binary(slot) and byte_size(slot) <= 2 do
    case Integer.parse(slot) do
      {i, ""} when i in 0..11 -> book(socket, key, s, i)
      _ -> invalid(socket)
    end
  end

  def handle_event("repeat", _, %{assigns: %{last: {key, s, i}, ready: true}} = socket),
    do: book(socket, key, s, i)

  def handle_event("cancel", %{"ticket" => ticket}, %{assigns: %{ready: true}} = socket) do
    result = safely(fn -> Scheduling.cancel(ticket) end, :unknown)
    {:noreply, socket |> assign(message: status(result)) |> refresh()}
  end

  def handle_event(_, _, socket), do: invalid(socket)

  defp invalid(socket),
    do: {:noreply, assign(socket, message: "Choose a current window and try again.")}

  defp book(socket, key, s, i) do
    result = safely(fn -> Scheduling.reserve(key, s, i) end, :unknown)

    socket =
      case result do
        {:ok, _} -> assign(socket, last: {key, s, i}, key: Ecto.UUID.generate())
        :unknown -> assign(socket, last: {key, s, i}, key: Ecto.UUID.generate())
        _ -> socket
      end

    {:noreply, socket |> assign(message: status(result)) |> refresh()}
  end

  defp status({:ok, :created}), do: "Reserved. Confirmation queued."
  defp status({:ok, :cancelled}), do: "Window released. Cancellation queued."
  defp status({:ok, :replayed}), do: "Repeat recognized. No additional change."
  defp status({:error, :taken}), do: "Someone else just reserved this window."
  defp status({:error, _}), do: "Request rejected. Check the updated schedule."
  defp status(:unknown), do: "Outcome unknown. Check the timeline before retrying."

  defp refresh(socket) do
    counts = safely(&Reporting.counts/0, nil)

    case safely(fn -> {Scheduling.active(socket.assigns.service), Scheduling.recent()} end, nil) do
      nil ->
        assign(socket, ready: false, counts: counts, hint: :unavailable)

      {active, events} ->
        assign(socket,
          ready: true,
          slots: Map.new(active, &{&1.slot, &1}),
          hint: Capacity.hint(active),
          events: events,
          counts: counts
        )
    end
  end

  defp safely(fun, fallback) do
    fun.()
  rescue
    _ in [DBConnection.ConnectionError, Postgrex.Error] -> fallback
  end

  defp label("documents"), do: "Document pickup"
  defp label("benefits"), do: "Benefits review"
  defp label("permits"), do: "Permit renewal"

  defp pair({:ok, i}),
    do: "First adjacent openings · #{Scheduling.time(i)} and #{Scheduling.time(i + 1)}"

  defp pair(:full), do: "No adjacent openings"
  defp pair(:unavailable), do: "Suggestions offline"
  defp short(ticket), do: ticket |> String.slice(0, 8) |> String.upcase()

  @impl true
  def render(assigns) do
    ~H"""
    <div id="console">
      <header>
        <div class="wrap top">
          <div class="logo"><i aria-hidden="true"></i>Service Continuity Reference</div>
          <span>Local lab · Synthetic data</span>
        </div>
      </header>
      <main class="wrap">
        <div class="intro">
          <div>
            <small>North office / Simulation day</small>
            <h1>Appointment desk</h1>
          </div>
          <div class="report">
            <small>All offices · Read-only</small>
            <div :if={@counts} id="counts">
              <b>{@counts.active}</b> active <span>·</span> <b>{@counts.cancelled}</b> cancelled
            </div>
            <div :if={!@counts}>Counts unavailable</div>
          </div>
        </div>
        <p class="offline" role="alert">Connection interrupted. Reconnecting…</p>
        <p :if={!@ready} role="alert">Desk unavailable. Last known data may be stale. Retrying…</p>
        <div class="panels">
          <section aria-label="Schedule">
            <nav aria-label="Service">
              <button
                :for={s <- Scheduling.services()}
                id={"service-"<>s}
                aria-pressed={to_string(s == @service)}
                phx-click="service"
                phx-value-name={s}
              >{label(s)}</button>
            </nav>
            <div class="line">
              <h2>30-minute windows</h2>
              <strong :if={@ready}>{12 - map_size(@slots)} open</strong>
            </div>
            <div class="grid">
              <div :for={i <- Scheduling.slots()} class={["slot", @slots[i] && "taken"]}>
                <time>{Scheduling.time(i)}</time>
                <%= if b = @slots[i] do %>
                  <span class="ticket">{short(b.ticket)}</span>
                  <button
                    id={"cancel-#{i}"}
                    phx-click="cancel"
                    phx-value-ticket={b.ticket}
                    disabled={!@ready or !@connected}
                    aria-label={"Cancel " <> Scheduling.time(i)}
                  >Cancel</button>
                <% else %>
                  <span>Available</span>
                  <button
                    id={"reserve-#{i}"}
                    phx-click="reserve"
                    phx-value-slot={i}
                    phx-value-service={@service}
                    phx-value-key={@key}
                    disabled={!@ready or !@connected}
                    aria-label={"Reserve " <> Scheduling.time(i)}
                  >Reserve</button>
                <% end %>
              </div>
            </div>
            <div class="hint"><b>Rust helper</b> <span id="hint">{pair(@hint)}</span></div>
            <div class="feedback">
              <span id="feedback" role="status">{@message ||
                "Reserve a window to issue a synthetic ticket."}</span>
              <button :if={@last} id="repeat" disabled={!@ready or !@connected} phx-click="repeat">Replay last reservation</button>
            </div>
          </section>
          <aside>
            <h2>Desk timeline</h2>
            <p>Latest 8 changes across services. Confirmations go to a simulated inbox.</p>
            <div :if={@events == []} class="empty">No appointment changes yet.</div>
            <ol id="timeline">
              <li :for={e <- @events} id={"event-#{e.id}"}>
                <div class="line">
                  <b>{String.capitalize(e.kind)} · {Scheduling.time(e.slot)}</b><span class={
                    if e.delivered, do: "sent", else: "pending"
                  }>{if e.delivered, do: "Delivered", else: "Queued"}</span>
                </div>
                <span>{label(e.service)} · <span class="ticket">{short(e.ticket)}</span></span>
              </li>
            </ol>
          </aside>
        </div>
      </main>
    </div>
    """
  end
end
