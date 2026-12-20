# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

defmodule ServiceContinuity.SchedulingPropertyTest do
  # Random action sequences are checked against a plain in-memory model.
  use ServiceContinuity.Lab
  use ExUnitProperties

  @services Scheduling.services()
  # Few slots and few ids, so that clashes, retries and key conflicts are common.
  @slots 0..2
  @pool 4

  # The model: a map of ticket => {service, slot, cancelled?}. Nothing else.
  defp model_reserve(model, id, service, slot) do
    case Map.fetch(model, id) do
      {:ok, {^service, ^slot, _}} -> {{:ok, :replayed}, model}
      {:ok, _} -> {{:error, :key_conflict}, model}
      :error -> model_new(model, id, service, slot)
    end
  end

  defp model_new(model, id, service, slot) do
    held? =
      Enum.any?(model, fn {_, {s, sl, gone}} -> s == service and sl == slot and not gone end)

    if held?,
      do: {{:error, :taken}, model},
      else: {{:ok, :created}, Map.put(model, id, {service, slot, false})}
  end

  defp model_cancel(model, id) do
    case model do
      %{^id => {s, sl, false}} -> {{:ok, :cancelled}, Map.put(model, id, {s, sl, true})}
      %{^id => _} -> {{:ok, :replayed}, model}
      _ -> {{:error, :missing}, model}
    end
  end

  defp model_active(model, service) do
    for({id, {^service, slot, false}} <- model, do: {id, slot}) |> Enum.sort_by(&elem(&1, 1))
  end

  defp model_events(model) do
    for {id, {_, _, gone}} <- model,
        kind <- if(gone, do: ["reserved", "cancelled"], else: ["reserved"]) do
      {id, kind}
    end
  end

  # A step is a plain description. A retry or a changed reserve is worked out
  # from what happened earlier in the same run.
  defp step do
    one_of([
      tuple(
        {constant(:reserve), integer(0..(@pool - 1)), member_of(@services), member_of(@slots)}
      ),
      tuple({constant(:cancel), integer(0..(@pool - 1))}),
      constant(:retry),
      tuple({constant(:change), integer(0..(@pool - 1))})
    ])
  end

  # Start from a clean desk and remember where the event log stood.
  defp fresh_start do
    DeskRepo.query!("UPDATE bookings SET cancelled=true WHERE NOT cancelled")
    drain_all()
    %{rows: [[mark]]} = DeskRepo.query!("SELECT coalesce(max(id), 0) FROM events")
    {Enum.map(1..@pool, fn _ -> key() end), mark}
  end

  defp drain_all do
    case Delivery.drain() do
      0 -> 0
      n -> n + drain_all()
    end
  end

  defp events_since(mark) do
    DeskRepo.query!("SELECT ticket::text, kind FROM events WHERE id > $1 ORDER BY id", [mark]).rows
    |> Enum.map(&List.to_tuple/1)
  end

  # Turn a step into a concrete call, or nil when there is nothing to retry.
  defp concrete({:reserve, i, service, slot}, ids, _model, _last),
    do: {:reserve, Enum.at(ids, i), service, slot}

  defp concrete({:cancel, i}, ids, _model, _last), do: {:cancel, Enum.at(ids, i)}
  defp concrete(:retry, _ids, _model, last), do: last

  defp concrete({:change, i}, ids, model, _last) do
    id = Enum.at(ids, i)

    case model do
      %{^id => {service, slot, _}} -> {:reserve, id, service, rem(slot + 1, 3)}
      _ -> nil
    end
  end

  defp apply_call({:reserve, id, service, slot}), do: Scheduling.reserve(id, service, slot)
  defp apply_call({:cancel, id}), do: Scheduling.cancel(id)

  defp run_model({:reserve, id, service, slot}, model),
    do: model_reserve(model, id, service, slot)

  defp run_model({:cancel, id}, model), do: model_cancel(model, id)

  defp same_active?(model) do
    for service <- @services do
      got = for b <- Scheduling.active(service), do: {b.ticket, b.slot}
      assert got == model_active(model, service), "active list differs for #{service}"
    end
  end

  property "any sequence of reserve, cancel, retry and changed arguments matches the model" do
    check all(steps <- list_of(step(), max_length: 30), max_runs: 40) do
      {ids, mark} = fresh_start()

      {model, _last} =
        Enum.reduce(steps, {%{}, nil}, fn s, {model, last} ->
          case concrete(s, ids, model, last) do
            nil ->
              {model, last}

            call ->
              {expected, model} = run_model(call, model)
              assert apply_call(call) == expected, "wrong result for #{inspect(call)}"
              same_active?(model)
              {model, call}
          end
        end)

      # One reserved event per booking, one cancelled event per cancellation.
      assert Enum.sort(events_since(mark)) == Enum.sort(model_events(model))
      # Delivery hands over exactly those events and nothing else.
      assert drain_all() == length(model_events(model))

      %{rows: delivered} =
        DeskRepo.query!("SELECT event_id FROM inbox WHERE event_id > $1", [mark])

      assert length(delivered) == length(model_events(model))
    end
  end

  property "concurrent reserves never leave two active bookings in one window" do
    request = tuple({integer(0..(@pool - 1)), member_of(@services), member_of(@slots)})

    check all(requests <- list_of(request, min_length: 2, max_length: 24), max_runs: 25) do
      {ids, mark} = fresh_start()

      results =
        requests
        |> Task.async_stream(
          fn {i, service, slot} -> Scheduling.reserve(Enum.at(ids, i), service, slot) end,
          max_concurrency: 24,
          timeout: 10_000
        )
        |> Enum.map(fn {:ok, r} -> r end)

      active = Enum.flat_map(@services, fn s -> Enum.map(Scheduling.active(s), &{s, &1.slot}) end)
      assert Enum.uniq(active) == active, "two active bookings share a window"

      # No window is held twice, and no more windows are held than were asked for.
      asked = requests |> Enum.map(fn {_, s, sl} -> {s, sl} end) |> Enum.uniq()
      assert length(active) <= length(asked)

      created = Enum.count(results, &(&1 == {:ok, :created}))
      assert created == length(active)
      assert created == length(events_since(mark))

      assert Enum.all?(
               results,
               &(&1 in [
                   {:ok, :created},
                   {:ok, :replayed},
                   {:error, :taken},
                   {:error, :key_conflict}
                 ])
             )
    end
  end
end
