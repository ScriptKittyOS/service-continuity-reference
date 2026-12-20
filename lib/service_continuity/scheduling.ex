# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.Scheduling do
  @moduledoc """
  Public contract for the North desk. The DB login supplies the desk.
  A UUID is both an opaque synthetic ticket and the idempotency key.
  Only the server can select a repo. No client-supplied tenant or free text.
  """
  alias ServiceContinuity.DeskRepo, as: Repo
  import Ecto.Query

  defmodule Booking do
    use Ecto.Schema
    @primary_key {:ticket, Ecto.UUID, autogenerate: false}
    schema "bookings" do
      field :service, :string
      field :slot, :integer
      field :cancelled, :boolean, default: false
      field :inserted_at, :utc_datetime_usec
    end
  end

  @services ~w(documents benefits permits)
  def services, do: @services
  def slots, do: 0..11
  def time(i) when i in 0..11, do: Calendar.strftime(Time.add(~T[09:00:00], i * 1800), "%H:%M")
  def subscribe, do: Phoenix.PubSub.subscribe(ServiceContinuity.PubSub, "desk:north")

  def active(service) when service in @services do
    Repo.all(
      from b in Booking, where: b.service == ^service and not b.cancelled, order_by: b.slot
    )
  end

  def reserve(ticket, service, slot) when service in @services and slot in 0..11 do
    with {:ok, id} <- valid_id(ticket) do
      # INSERT runs before classification. A concurrent winner may commit
      # during this statement, so resolve a conflict in a fresh READ COMMITTED statement.
      Repo.transact(fn -> insert_booking(id, service, slot) end)
      |> notify()
    end
  end

  def reserve(_, _, _), do: {:error, :invalid}

  def cancel(ticket) do
    with {:ok, id} <- valid_id(ticket) do
      Repo.transact(fn -> cancel_booking(id) end)
      |> notify()
    end
  end

  defp insert_booking(id, service, slot) do
    case Repo.insert_all(Booking, [%{ticket: id, service: service, slot: slot}],
           on_conflict: :nothing
         ) do
      {1, _} -> {:ok, :created}
      {0, _} -> classify_conflict(id, service, slot)
    end
  end

  defp cancel_booking(id) do
    case Repo.update_all(from(b in Booking, where: b.ticket == ^id and not b.cancelled),
           set: [cancelled: true]
         ) do
      {1, _} -> {:ok, :cancelled}
      {0, _} -> classify_cancel_miss(id)
    end
  end

  # The insert wrote nothing: the same request again, a different request under
  # the same ticket, or another ticket holding the window.
  defp classify_conflict(id, service, slot) do
    case Repo.get(Booking, id) do
      %Booking{service: ^service, slot: ^slot} -> {:ok, :replayed}
      nil -> {:error, :taken}
      _ -> {:error, :key_conflict}
    end
  end

  # The update changed nothing: the ticket was already cancelled, or never existed.
  defp classify_cancel_miss(id) do
    if Repo.get(Booking, id), do: {:ok, :replayed}, else: {:error, :missing}
  end

  defp valid_id(id) when is_binary(id) and byte_size(id) == 36 do
    case Ecto.UUID.cast(id) do
      {:ok, key} -> {:ok, key}
      :error -> {:error, :invalid}
    end
  end

  defp valid_id(_), do: {:error, :invalid}

  defp notify({:ok, status} = result) when status in [:created, :cancelled] do
    Phoenix.PubSub.broadcast(ServiceContinuity.PubSub, "desk:north", :changed)
    result
  end

  defp notify(other), do: other

  def recent do
    Repo.query!("""
    SELECT e.id, e.ticket::text, b.service, b.slot, e.kind, i.event_id IS NOT NULL
    FROM events e JOIN bookings b USING (desk, ticket)
    LEFT JOIN inbox i ON i.event_id=e.id
    ORDER BY e.id DESC LIMIT 8
    """).rows
    |> Enum.map(fn [id, ticket, service, slot, kind, delivered] ->
      %{id: id, ticket: ticket, service: service, slot: slot, kind: kind, delivered: delivered}
    end)
  end
end
