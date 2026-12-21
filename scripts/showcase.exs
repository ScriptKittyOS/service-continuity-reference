# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0

# Timed showcase scenario. Run inside the app, test environment, local lab only:
#   MIX_ENV=test mix run scripts/showcase.exs
# Writes artifacts/showcase/metrics.json every 250 ms (temp file, then rename)
# and serves that folder on loopback so scripts/showcase/stage.html can poll it.
# Every number is measured. Anything simulated is labelled `simulated_clerks`.
# See scripts/showcase/README.md.

defmodule Showcase do
  @moduledoc false
  alias ServiceContinuity.DeskRepo

  @counter_names ~w(attempted created taken replayed key_conflict db_unavailable pool_busy
                    other_error cancel_attempted cancel_ok cancel_replayed cancel_error
                    hint_ok hint_unavailable db_ok refreshes refresh_error)a

  def mono, do: System.monotonic_time(:millisecond)

  def env_int(name, default) do
    case System.get_env(name) do
      nil -> default
      "" -> default
      v -> String.to_integer(v)
    end
  end

  # Counters ------------------------------------------------------------------
  def init_counters do
    :persistent_term.put(
      {__MODULE__, :counters},
      :counters.new(length(@counter_names), [:write_concurrency])
    )
  end

  def add(name) do
    idx = Enum.find_index(@counter_names, &(&1 == name)) + 1
    :counters.add(:persistent_term.get({__MODULE__, :counters}), idx, 1)
  end

  def get(name) do
    idx = Enum.find_index(@counter_names, &(&1 == name)) + 1
    :counters.get(:persistent_term.get({__MODULE__, :counters}), idx)
  end

  def all, do: Map.new(@counter_names, &{&1, get(&1)})

  def diff(a, b), do: Map.new(b, fn {k, v} -> {k, v - Map.fetch!(a, k)} end)

  # Load flag: 0 idle, 1 running, 2 stopping (release held bookings) ----------
  def init_flag, do: :persistent_term.put({__MODULE__, :flag}, :atomics.new(1, []))
  def flag, do: :atomics.get(:persistent_term.get({__MODULE__, :flag}), 1)
  def set_flag(v), do: :atomics.put(:persistent_term.get({__MODULE__, :flag}), 1, v)

  # Run one DB-facing call and turn failures into tagged results, the way the
  # page turns them into "Outcome unknown". A pool that has no connection at
  # all reports the same message as a busy pool, so the TCP probe decides.
  def call(fun) do
    fun.()
  rescue
    e in DBConnection.ConnectionError ->
      cond do
        not Showcase.Probe.reachable?() -> {:error, :db_unavailable}
        String.contains?(Exception.message(e), "dropped from queue") -> {:error, :pool_busy}
        true -> {:error, :db_unavailable}
      end

    e in Postgrex.Error ->
      code = if is_map(e.postgres), do: e.postgres[:code]

      if code in [:admin_shutdown, :crash_shutdown, :cannot_connect_now],
        do: {:error, :db_unavailable},
        else: {:error, :other_error}

    _ ->
      {:error, :other_error}
  catch
    :exit, _ -> {:error, :other_error}
  end

  # Count one booking attempt outcome.
  def record({:ok, :created}), do: add_ok(:created)
  def record({:ok, :replayed}), do: add_ok(:replayed)
  def record({:error, :taken}), do: add_ok(:taken)
  def record({:error, :key_conflict}), do: add_ok(:key_conflict)
  def record({:error, :db_unavailable}), do: add(:db_unavailable)
  def record({:error, :pool_busy}), do: add(:pool_busy)
  def record(_), do: add(:other_error)

  # Count an outcome that proves the database answered.
  def add_ok(name) do
    add(name)
    add(:db_ok)
  end

  def helper do
    case :sys.get_state(ServiceContinuity.Capacity, 300) do
      port when is_port(port) ->
        case Port.info(port, :os_pid) do
          {:os_pid, p} -> {:up, p}
          _ -> {:restarting, nil}
        end

      _ ->
        {:restarting, nil}
    end
  catch
    :exit, _ -> :unknown
  end

  def clerk_pids do
    for {_, pid, _, _} <- DynamicSupervisor.which_children(Showcase.Clerks), is_pid(pid), do: pid
  end

  def held_total do
    :ets.foldl(
      fn {pid, _, held, _, _}, acc -> if Process.alive?(pid), do: acc + held, else: acc end,
      0,
      :showcase_clerks
    )
  end

  # SQL checks ------------------------------------------------------------------
  # All run as the desk login (sc_north), through the app's own repos.
  def sql_checks do
    q = fn repo, sql, params ->
      [[v]] = repo.query!(sql, params, timeout: 2500).rows
      v
    end

    undelivered = "FROM events e WHERE NOT EXISTS (SELECT FROM inbox i WHERE i.event_id = e.id)"
    started = :persistent_term.get({__MODULE__, :started_at})

    %{
      double_bookings:
        q.(
          DeskRepo,
          """
          SELECT count(*)::int FROM (
            SELECT 1 FROM bookings WHERE NOT cancelled
            GROUP BY service, slot HAVING count(*) > 1) t
          """,
          []
        ),
      bookings_bad_events:
        q.(
          DeskRepo,
          """
          SELECT count(*)::int FROM bookings b WHERE
            (SELECT count(*) FROM events e WHERE e.desk = b.desk AND e.ticket = b.ticket AND e.kind = 'reserved') <> 1
            OR (SELECT count(*) FROM events e WHERE e.desk = b.desk AND e.ticket = b.ticket AND e.kind = 'cancelled')
               <> CASE WHEN b.cancelled THEN 1 ELSE 0 END
          """,
          []
        ),
      active_rows: q.(DeskRepo, "SELECT count(*)::int FROM bookings WHERE NOT cancelled", []),
      rows_since_start:
        q.(DeskRepo, "SELECT count(*)::int FROM bookings WHERE inserted_at >= $1", [started]),
      inbox_lag_events:
        q.(ServiceContinuity.DeliveryRepo, "SELECT count(*)::int " <> undelivered, []),
      oldest_undelivered_age_s:
        q.(
          DeskRepo,
          """
          SELECT COALESCE(EXTRACT(EPOCH FROM (clock_timestamp() - min(e.recorded_at))), 0)::float8 #{undelivered}
          """,
          []
        )
    }
  end
end

defmodule Showcase.State do
  @moduledoc false
  use Agent
  def start_link(init), do: Agent.start_link(fn -> init end, name: __MODULE__)
  def get, do: Agent.get(__MODULE__, & &1)
  def update(fun), do: Agent.update(__MODULE__, fun)

  def incident(key, map),
    do:
      update(fn s -> %{s | incidents: Map.update(s.incidents, key, map, &Map.merge(&1, map))} end)
end

defmodule Showcase.Probe do
  @moduledoc "Independent TCP probe of the database port. Does not use the connection pools."
  def child_spec(port), do: %{id: __MODULE__, start: {__MODULE__, :start_link, [port]}}

  def start_link(port) do
    ref = :atomics.new(2, [])
    :atomics.put(ref, 1, 1)
    :atomics.put(ref, 2, Showcase.mono())
    :persistent_term.put({__MODULE__, :ref}, ref)
    {:ok, spawn_link(fn -> loop(ref, port) end)}
  end

  def reachable?, do: :atomics.get(:persistent_term.get({__MODULE__, :ref}), 1) == 1
  def since_ms, do: Showcase.mono() - :atomics.get(:persistent_term.get({__MODULE__, :ref}), 2)

  defp loop(ref, port) do
    up =
      case :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false], 250) do
        {:ok, s} ->
          :gen_tcp.close(s)
          1

        _ ->
          0
      end

    if :atomics.get(ref, 1) != up do
      :atomics.put(ref, 1, up)
      :atomics.put(ref, 2, Showcase.mono())
    end

    Process.sleep(100)
    loop(ref, port)
  end
end

defmodule Showcase.Checker do
  @moduledoc "Runs the SQL checks about twice a second and keeps the latest answer."
  def child_spec(_), do: %{id: __MODULE__, start: {__MODULE__, :start_link, []}}

  def start_link do
    :ets.new(:showcase_checks, [:named_table, :public, :set])
    :ets.insert(:showcase_checks, {:latest, nil})
    :ets.insert(:showcase_checks, {:maxes, %{double_bookings: 0, bookings_bad_events: 0}})
    :ets.insert(:showcase_checks, {:ok_at, nil})
    {:ok, spawn_link(&loop/0)}
  end

  def latest, do: :ets.lookup_element(:showcase_checks, :latest, 2)
  def maxes, do: :ets.lookup_element(:showcase_checks, :maxes, 2)

  def ok_age_ms do
    case :ets.lookup_element(:showcase_checks, :ok_at, 2) do
      nil -> nil
      t -> Showcase.mono() - t
    end
  end

  defp loop do
    try do
      r = Showcase.sql_checks()
      :ets.insert(:showcase_checks, {:latest, r})
      :ets.insert(:showcase_checks, {:ok_at, Showcase.mono()})
      m = maxes()

      :ets.insert(
        :showcase_checks,
        {:maxes,
         %{
           double_bookings: max(m.double_bookings, r.double_bookings),
           bookings_bad_events: max(m.bookings_bad_events, r.bookings_bad_events)
         }}
      )
    rescue
      _ -> :stale
    catch
      :exit, _ -> :stale
    end

    Process.sleep(500)
    loop()
  end
end

defmodule Showcase.Drainer do
  @moduledoc """
  Delivery.Pipeline is not started in the test environment, so this process calls
  the same ServiceContinuity.Delivery.drain/0 the pipeline's consumer calls.
  """
  def child_spec(_), do: %{id: __MODULE__, start: {__MODULE__, :start_link, []}}
  def start_link, do: {:ok, spawn_link(&loop/0)}

  defp loop do
    n =
      try do
        ServiceContinuity.Delivery.drain()
      rescue
        _ -> 0
      catch
        :exit, _ -> 0
      end

    Process.sleep(if n > 0, do: 5, else: Showcase.env_int("SHOWCASE_DRAIN_MS", 100))
    loop()
  end
end

defmodule Showcase.Clerk do
  @moduledoc """
  A simulated front-desk session. It keeps the same state the page keeps (a ticket
  key, the last request, a periodic refresh) and calls the same Scheduling and
  Capacity functions the page calls. It is NOT a LiveView process.
  """
  use GenServer, restart: :permanent
  alias ServiceContinuity.{Capacity, Scheduling}

  def start_link(index), do: GenServer.start_link(__MODULE__, index)

  @impl true
  def init(index) do
    gen = :ets.update_counter(:showcase_gen, index, 1, {index, 0})
    :ets.insert(:showcase_clerks, {self(), index, 0, Showcase.mono(), gen})
    Scheduling.subscribe()
    Process.send_after(self(), :tick, delay())

    {:ok,
     %{key: Ecto.UUID.generate(), last: nil, retry: nil, held: [], dirty: false, refreshed: 0}}
  end

  @impl true
  def handle_info(:tick, s) do
    s = act(s, Showcase.flag())
    Process.send_after(self(), :tick, delay())
    {:noreply, s}
  end

  def handle_info(:changed, s), do: {:noreply, %{s | dirty: true}}
  def handle_info(_, s), do: {:noreply, s}

  defp delay do
    think = Showcase.env_int("SHOWCASE_THINK_MS", 800)
    round(think * (0.5 + :rand.uniform()))
  end

  defp act(s, 1) do
    r = :rand.uniform()

    s =
      cond do
        s.retry != nil -> attempt(s, s.retry, :retry)
        s.held != [] and r < 0.55 -> cancel_one(s)
        s.last != nil and r < 0.68 -> attempt(s, s.last, :repeat)
        true -> reserve(s)
      end

    maybe_refresh(s)
  end

  defp act(s, 2) do
    cond do
      s.retry != nil -> attempt(s, s.retry, :retry)
      s.held != [] -> cancel_one(s)
      true -> s
    end
  end

  defp act(s, _), do: s

  defp reserve(s) do
    {svc, slot} = Enum.random(:persistent_term.get({Showcase, :windows}))
    attempt(s, {s.key, svc, slot}, :new)
  end

  defp attempt(s, {key, svc, slot} = req, kind) do
    Showcase.add(:attempted)
    result = Showcase.call(fn -> Scheduling.reserve(key, svc, slot) end)
    Showcase.record(result)
    fresh = Ecto.UUID.generate()

    case result do
      {:ok, :created} ->
        hold(%{s | last: req, key: fresh, retry: nil}, key)

      {:ok, :replayed} ->
        # A retry that resolves to "repeat recognized" means the earlier,
        # unconfirmed attempt did commit. Keep the ticket so it can be released.
        s = if kind == :retry, do: hold(s, key), else: s
        %{s | last: req, key: fresh, retry: nil}

      {:error, r} when r in [:db_unavailable, :pool_busy, :other_error] ->
        %{s | last: req, key: fresh, retry: req}

      _ ->
        %{s | retry: nil}
    end
  end

  defp hold(s, key) do
    held = [key | s.held]
    :ets.update_element(:showcase_clerks, self(), {3, length(held)})
    %{s | held: held}
  end

  defp cancel_one(%{held: held} = s) do
    ticket = List.last(held)
    Showcase.add(:cancel_attempted)
    result = Showcase.call(fn -> ServiceContinuity.Scheduling.cancel(ticket) end)

    keep? =
      case result do
        {:ok, :cancelled} ->
          Showcase.add_ok(:cancel_ok)
          false

        {:ok, :replayed} ->
          Showcase.add_ok(:cancel_replayed)
          false

        {:error, :missing} ->
          Showcase.add(:db_ok)
          false

        _ ->
          Showcase.add(:cancel_error)
          true
      end

    held = if keep?, do: held, else: List.delete_at(held, length(held) - 1)
    :ets.update_element(:showcase_clerks, self(), {3, length(held)})
    %{s | held: held}
  end

  defp maybe_refresh(%{dirty: true} = s) do
    now = Showcase.mono()

    if now - s.refreshed >= Showcase.env_int("SHOWCASE_REFRESH_MS", 2000) do
      svc = if s.last, do: elem(s.last, 1), else: "documents"
      Showcase.add(:refreshes)

      refresh_counts(Showcase.call(fn -> Scheduling.active(svc) end))
      %{s | dirty: false, refreshed: now}
    else
      s
    end
  end

  defp maybe_refresh(s), do: s

  defp refresh_counts(list) when is_list(list) do
    case Capacity.hint(list) do
      :unavailable -> Showcase.add(:hint_unavailable)
      _ -> Showcase.add(:hint_ok)
    end
  end

  defp refresh_counts(_), do: Showcase.add(:refresh_error)
end

defmodule Showcase.Sampler do
  @moduledoc false
  alias Showcase.State
  @interval 250

  def start(dir) do
    path = Path.join(dir, "metrics.json")
    tmp = path <> ".tmp"

    st = %{
      path: path,
      tmp: tmp,
      seq: 0,
      kids: %{},
      helper_pid: nil,
      helper_restarts: 0,
      history: []
    }

    Task.start_link(fn -> loop(st) end)
  end

  defp loop(st) do
    t0 = Showcase.mono()

    st =
      try do
        tick(st)
      rescue
        e ->
          IO.puts(:stderr, "sampler: " <> Exception.message(e))
          st
      catch
        :exit, _ -> st
      end

    Process.sleep(max(5, @interval - (Showcase.mono() - t0)))
    loop(st)
  end

  defp tick(st) do
    s = State.get()
    now = Showcase.mono()
    c = Showcase.all()

    # Supervisor children: a changed pid is a restart.
    {kids, kid_list} = children(st.kids)
    restart_total = kid_list |> Enum.map(& &1.restarts) |> Enum.sum()

    {helper_state, helper_pid, helper_restarts} = helper_status(st)
    helper_pid_keep = helper_pid || st.helper_pid

    sessions = session_stats(s, now)

    # Rates over about one second.
    hist = [{now, c} | Enum.filter(st.history, fn {t, _} -> now - t <= 1500 end)]

    sql = Showcase.Checker.latest()
    maxes = Showcase.Checker.maxes()
    ok_age = Showcase.Checker.ok_age_ms()
    reachable = Showcase.Probe.reachable?()

    State.update(&Map.put(&1, :sup_restarts, restart_total))

    snap = %{
      schema: 1,
      seq: st.seq,
      phase: s.phase,
      phase_index: s.idx,
      phase_count: 6,
      phase_planned_s: s.planned,
      phase_elapsed_s: Float.round((now - s.phase_start) / 1000, 2),
      t: Float.round((now - s.start) / 1000, 2),
      utc: DateTime.utc_now() |> DateTime.to_iso8601(),
      beam: %{
        process_count: :erlang.system_info(:process_count),
        process_count_at_start: s.baseline_processes,
        memory_total: :erlang.memory(:total),
        memory_processes: :erlang.memory(:processes),
        schedulers: System.schedulers_online()
      },
      sessions: sessions_section(s, sessions),
      bookings: %{
        attempted: c.attempted,
        succeeded: c.created,
        refused_taken: c.taken,
        repeats_recognized: c.replayed,
        refused_db_unavailable: c.db_unavailable,
        refused_pool_busy: c.pool_busy,
        other_errors: c.other_error,
        key_conflicts: c.key_conflict,
        cancels_attempted: c.cancel_attempted,
        cancelled: c.cancel_ok
      },
      rate: rate_section(hist, c, now),
      sql: sql_section(sql, maxes, ok_age),
      delivery: delivery_section(sql),
      helper: %{
        state: helper_state,
        os_pid: helper_pid,
        restarts: helper_restarts,
        hints_ok: c.hint_ok,
        hints_unavailable: c.hint_unavailable
      },
      supervisor: %{
        name: "ServiceContinuity.Supervisor",
        children: kid_list,
        restarts_total: restart_total,
        script_clerk_restarts: clerk_restarts()
      },
      db: %{reachable: reachable, state_for_s: Float.round(Showcase.Probe.since_ms() / 1000, 1)},
      incidents: s.incidents,
      summary: s.summary
    }

    File.write!(st.tmp, Jason.encode!(snap))
    File.rename!(st.tmp, st.path)
    File.write!(Path.rootname(st.path) <> ".jsonl", [Jason.encode!(snap), "\n"], [:append])

    %{
      st
      | seq: st.seq + 1,
        kids: kids,
        helper_pid: helper_pid_keep,
        helper_restarts: helper_restarts,
        history: hist
    }
  end

  # Helper state as {text, os_pid, restart_count}. A changed os pid is a restart.
  defp helper_status(st) do
    case Showcase.helper() do
      {:up, p} ->
        r =
          if st.helper_pid && st.helper_pid != p,
            do: st.helper_restarts + 1,
            else: st.helper_restarts

        {"up", p, r}

      {:restarting, _} ->
        {"restarting", nil, st.helper_restarts}

      :unknown ->
        {"unknown", st.helper_pid, st.helper_restarts}
    end
  end

  # Live session count, memory and the one-character-per-session grid.
  defp session_stats(s, now) do
    pids = Showcase.clerk_pids()
    mems = for pid <- pids, {:memory, m} <- [Process.info(pid, :memory)], do: m
    rows = clerk_rows(pids, now)
    %{live: length(mems), total_mem: Enum.sum(mems), grid: session_grid(rows, s)}
  end

  defp clerk_rows(pids, now) do
    for pid <- pids,
        [{_, idx, _, started, gen}] <- [:ets.lookup(:showcase_clerks, pid)],
        into: %{},
        do: {idx, if(gen > 1 and now - started < 5000, do: ?n, else: ?1)}
  end

  defp session_grid(rows, s) do
    for i <- 1..s.target, into: "" do
      cond do
        Map.has_key?(rows, i) -> <<rows[i]>>
        i <= s.spawned -> "0"
        true -> "."
      end
    end
  end

  defp sessions_section(s, %{live: live, total_mem: total_mem, grid: grid}) do
    %{
      kind: "simulated_clerks",
      note:
        "plain BEAM processes calling the page's Scheduling and Capacity functions, not LiveView processes",
      live: live,
      spawned: s.spawned,
      target: s.target,
      avg_memory_bytes: avg_memory(total_mem, live),
      total_memory_bytes: total_mem,
      grid: grid
    }
  end

  defp avg_memory(total_mem, live) when live > 0, do: div(total_mem, live)
  defp avg_memory(_, _), do: 0

  defp rate_section(hist, c, now) do
    {t_old, c_old} = Enum.min_by(hist, fn {t, _} -> abs(now - t - 1000) end)
    span = max((now - t_old) / 1000, 0.001)
    per_s = fn f -> Float.round((f.(c) - f.(c_old)) / span, 1) end
    refused = fn x -> x.taken + x.db_unavailable + x.pool_busy end

    %{
      attempts_per_s: per_s.(& &1.attempted),
      succeeded_per_s: per_s.(& &1.created),
      refused_per_s: per_s.(refused)
    }
  end

  defp sql_section(sql, maxes, ok_age) do
    %{
      double_bookings: sql && sql.double_bookings,
      bookings_bad_events: sql && sql.bookings_bad_events,
      double_bookings_max_seen: maxes.double_bookings,
      bookings_bad_events_max_seen: maxes.bookings_bad_events,
      active_rows: sql && sql.active_rows,
      rows_since_start: sql && sql.rows_since_start,
      age_of_answer_ms: ok_age
    }
  end

  defp delivery_section(sql) do
    %{
      inbox_lag_events: sql && sql.inbox_lag_events,
      oldest_undelivered_age_s: sql && Float.round(sql.oldest_undelivered_age_s * 1.0, 2),
      drained_by:
        "script drainer calling ServiceContinuity.Delivery.drain/0 (the pipeline is off in test)"
    }
  end

  defp clerk_restarts, do: :ets.foldl(fn {_, g}, acc -> acc + max(g - 1, 0) end, 0, :showcase_gen)

  defp children(prev) do
    list =
      try do
        Supervisor.which_children(ServiceContinuity.Supervisor)
      catch
        :exit, _ -> []
      end

    {kids, out} =
      Enum.reduce(list, {prev, []}, fn {id, pid, type, _}, {acc, out} ->
        name = inspect(id)
        old = Map.get(acc, name, %{pid: nil, restarts: 0})

        {cur, status} =
          case pid do
            p when is_pid(p) -> {inspect(p), "running"}
            :restarting -> {old.pid, "restarting"}
            _ -> {old.pid, "down"}
          end

        restarts =
          if is_pid(pid) and old.pid != nil and old.pid != cur,
            do: old.restarts + 1,
            else: old.restarts

        entry = %{pid: cur, restarts: restarts}

        {Map.put(acc, name, entry),
         [%{id: name, type: to_string(type), pid: cur, status: status, restarts: restarts} | out]}
      end)

    {kids, Enum.reverse(out)}
  end
end

defmodule Showcase.Http do
  @moduledoc "Tiny loopback-only static server for the stage page and metrics.json."
  def start(dir, port) do
    {:ok, l} =
      :gen_tcp.listen(port, [
        :binary,
        ip: {127, 0, 0, 1},
        active: false,
        reuseaddr: true,
        backlog: 32
      ])

    spawn_link(fn -> accept(l, dir) end)
    :ok
  end

  defp accept(l, dir) do
    case :gen_tcp.accept(l) do
      {:ok, s} ->
        spawn(fn -> serve(s, dir) end)
        accept(l, dir)

      _ ->
        :ok
    end
  end

  defp serve(s, dir) do
    with {:ok, data} <- :gen_tcp.recv(s, 0, 2000),
         [line | _] <- String.split(data, "\r\n"),
         ["GET", target | _] <- String.split(line, " ") do
      reply(s, dir, target |> String.split("?") |> hd())
    end

    :gen_tcp.close(s)
  end

  defp reply(s, dir, path) do
    {file, type} =
      case path do
        p when p in ["/", "/stage.html"] -> {"stage.html", "text/html; charset=utf-8"}
        "/metrics.json" -> {"metrics.json", "application/json"}
        _ -> {nil, nil}
      end

    {status, body, type} =
      with true <- file != nil, {:ok, b} <- File.read(Path.join(dir, file)) do
        {"200 OK", b, type}
      else
        _ -> {"404 Not Found", "not found", "text/plain"}
      end

    :gen_tcp.send(s, [
      "HTTP/1.1 ",
      status,
      "\r\ncontent-type: ",
      type,
      "\r\ncontent-length: ",
      Integer.to_string(byte_size(body)),
      "\r\ncache-control: no-store\r\nconnection: close\r\n\r\n",
      body
    ])
  end
end

defmodule Showcase.Run do
  @moduledoc false
  import Showcase, only: [mono: 0, env_int: 2]
  alias ServiceContinuity.{Capacity, Delivery, DeskRepo}
  alias Showcase.State

  def main do
    true = Mix.env() == :test

    [["continuity_test", "sc_north"]] =
      DeskRepo.query!("SELECT current_database(), current_user").rows

    unless File.exists?(Application.app_dir(:service_continuity, "priv/bin/capacity")),
      do: raise("priv/bin/capacity is missing. Run `make native` first.")

    cfg = %{
      sessions: env_int("SHOWCASE_SESSIONS", 500),
      countdown: env_int("SHOWCASE_COUNTDOWN_S", 0),
      warmup: env_int("SHOWCASE_WARMUP_S", 6),
      race: env_int("SHOWCASE_RACE_S", 15),
      crash_helper: env_int("SHOWCASE_CRASH_HELPER_S", 14),
      crash_one: env_int("SHOWCASE_CRASH_ONE_S", 8),
      outage_hold: env_int("SHOWCASE_OUTAGE_HOLD_S", 12),
      recovery_run: env_int("SHOWCASE_RECOVERY_RUN_S", 4),
      settle: env_int("SHOWCASE_SETTLE_S", 10),
      linger: env_int("SHOWCASE_LINGER_S", 6),
      windows: env_int("SHOWCASE_WINDOWS", 8),
      think_ms: env_int("SHOWCASE_THINK_MS", 800),
      http_port: env_int("SHOWCASE_HTTP_PORT", 8099),
      pg_port: env_int("SC_PGPORT", 55_488),
      serve: System.get_env("SHOWCASE_SERVE", "1") != "0"
    }

    dir = System.get_env("SHOWCASE_DIR", "artifacts/showcase")
    File.mkdir_p!(dir)
    File.cp!(Path.join(__DIR__, "showcase/stage.html"), Path.join(dir, "stage.html"))
    File.rm(Path.join(dir, "metrics.json"))
    File.rm(Path.join(dir, "metrics.jsonl"))

    Showcase.init_counters()
    Showcase.init_flag()
    :ets.new(:showcase_clerks, [:named_table, :public, :set])
    :ets.new(:showcase_gen, [:named_table, :public, :set])

    windows =
      for(svc <- ServiceContinuity.Scheduling.services(), slot <- 0..11, do: {svc, slot})
      |> Enum.take(cfg.windows)

    :persistent_term.put({Showcase, :windows}, windows)
    :persistent_term.put({Showcase, :started_at}, DateTime.utc_now())

    # Same clean start as scripts/lab.exs: nothing active, nothing undelivered.
    DeskRepo.query!("UPDATE bookings SET cancelled = true WHERE NOT cancelled")
    drain_all()

    start = mono()

    {:ok, _} =
      State.start_link(%{
        phase: "standby",
        idx: 0,
        planned: cfg.countdown,
        phase_start: start,
        start: start,
        target: cfg.sessions,
        spawned: 0,
        baseline_processes: :erlang.system_info(:process_count),
        incidents: %{},
        phases: [],
        summary: nil,
        sup_restarts: 0
      })

    {:ok, _} =
      Supervisor.start_link(
        [
          {Showcase.Probe, cfg.pg_port},
          Showcase.Checker,
          Showcase.Drainer,
          {DynamicSupervisor,
           name: Showcase.Clerks, strategy: :one_for_one, max_restarts: 50, max_seconds: 5}
        ],
        strategy: :one_for_one
      )

    {:ok, _} = Showcase.Sampler.start(dir)
    if cfg.serve, do: Showcase.Http.start(dir, cfg.http_port)

    IO.puts(
      :stderr,
      "showcase: stage http://127.0.0.1:#{cfg.http_port}/  metrics #{dir}/metrics.json"
    )

    IO.puts(
      :stderr,
      "showcase: page for a browser: https://localhost:#{System.get_env("SC_TEST_PORT", Integer.to_string(env_int("SC_PORT", 4010) + 1))}/"
    )

    result =
      try do
        run(cfg, start)
      after
        # Never leave the database stopped, whatever happened.
        if :persistent_term.get({Showcase, :db_stopped}, false),
          do: compose(["up", "-d", "--wait", "db"])
      end

    result
  end

  defp run(cfg, start) do
    if cfg.countdown > 0, do: Process.sleep(cfg.countdown * 1000)

    phase(1, "warmup", cfg.warmup, fn -> warmup(cfg) end)
    phase(2, "race", cfg.race, fn -> race(cfg) end)
    phase(3, "crash_helper", cfg.crash_helper, fn -> crash_helper(cfg) end)
    phase(4, "crash_one", cfg.crash_one, fn -> crash_one(cfg) end)
    phase(5, "db_outage", cfg.outage_hold, fn -> db_outage(cfg) end)
    phase(6, "settle", cfg.settle, fn -> settle(cfg) end)

    finish(cfg, start)
  end

  defp phase(idx, name, planned, fun) do
    State.update(&Map.merge(&1, %{phase: name, idx: idx, planned: planned, phase_start: mono()}))
    c0 = Showcase.all()
    t0 = mono()
    fun.()

    rec = %{
      name: name,
      seconds: Float.round((mono() - t0) / 1000, 2),
      deltas: Showcase.diff(c0, Showcase.all())
    }

    State.update(fn s -> %{s | phases: s.phases ++ [rec]} end)
  end

  defp rest_of_phase(planned_s) do
    left = State.get().phase_start + planned_s * 1000 - mono()
    if left > 0, do: Process.sleep(left)
  end

  # Phase 2 ---------------------------------------------------------------------
  defp race(cfg) do
    Showcase.set_flag(1)
    Process.sleep(cfg.race * 1000)
  end

  # Phase 1 ---------------------------------------------------------------------
  defp warmup(cfg) do
    steps = max(cfg.warmup * 10 - 5, 1)
    per = max(div(cfg.sessions + steps - 1, steps), 1)

    Enum.each(1..cfg.sessions//per, fn first ->
      last = min(first + per - 1, cfg.sessions)

      for i <- first..last do
        {:ok, _} = DynamicSupervisor.start_child(Showcase.Clerks, {Showcase.Clerk, i})
      end

      State.update(&%{&1 | spawned: last})
      Process.sleep(100)
    end)

    rest_of_phase(cfg.warmup)
  end

  # Phase 3 ---------------------------------------------------------------------
  defp crash_helper(cfg) do
    kill_helper_incident()
    Process.sleep(3000)
    kill_capacity_incident()
    rest_of_phase(cfg.crash_helper)
  end

  defp helper_up?({:up, _}), do: true
  defp helper_up?(_), do: false

  # The OS helper process itself: kill -9 it and watch the owner restart it.
  defp kill_helper_incident do
    {:up, os_pid} = wait_helper(&helper_up?/1, 10_000)
    c0 = Showcase.all()
    t0 = mono()
    {_, 0} = System.cmd("kill", ["-KILL", Integer.to_string(os_pid)])
    State.incident(:helper, %{killed_os_pid: os_pid, status: "killed"})

    {down_ms, c_down, new_pid, up_ms} = poll_helper_recovery(os_pid, t0, nil, nil)
    hint = Capacity.hint([])
    hint_ms = mono() - t0
    c_up = Showcase.all()

    d =
      if c_down,
        do: Showcase.diff(c_down, c_up),
        else: %{created: 0, attempted: 0, hint_unavailable: 0}

    State.incident(:helper, %{
      status: if(new_pid, do: "recovered", else: "NOT recovered"),
      killed_os_pid: os_pid,
      new_os_pid: new_pid,
      noticed_down_after_ms: down_ms,
      restart_ms: up_ms,
      first_good_hint_after_ms: if(hint == {:ok, 0}, do: hint_ms),
      bookings_created_while_helper_down: d.created,
      attempts_while_helper_down: d.attempted,
      hints_unavailable_during: Showcase.diff(c0, c_up).hint_unavailable,
      note: "restart_ms includes the 1500 ms retry delay written in Capacity"
    })
  end

  # The supervised owner process itself: kill it and let the app supervisor restart it.
  defp kill_capacity_incident do
    old = Process.whereis(Capacity)
    {:up, old_os} = wait_helper(&helper_up?/1, 10_000)
    t1 = mono()
    Process.exit(old, :kill)
    restarted = wait_until(fn -> capacity_restarted?(old) end, 10_000)
    ms = mono() - t1
    new_os = helper_os_pid()
    gone = wait_until(fn -> os_process_gone?(old_os) end, 3000)

    State.incident(:capacity_process, %{
      status: if(restarted, do: "restarted by supervisor", else: "NOT restarted"),
      old_pid: inspect(old),
      new_pid: inspect(Process.whereis(Capacity)),
      restart_ms: if(restarted, do: ms),
      old_helper_os_pid: old_os,
      new_helper_os_pid: new_os,
      old_helper_os_process_gone: gone
    })
  end

  defp capacity_restarted?(old) do
    p = Process.whereis(Capacity)
    (p && p != old && match?({:up, _}, Showcase.helper())) || false
  end

  defp helper_os_pid do
    case Showcase.helper() do
      {:up, n} -> n
      _ -> nil
    end
  end

  defp os_process_gone?(os_pid) do
    match?(
      {_, s} when s != 0,
      System.cmd("kill", ["-0", Integer.to_string(os_pid)], stderr_to_stdout: true)
    )
  end

  defp poll_helper_recovery(os_pid, t0, down_ms, c_down) do
    if mono() - t0 > 15_000 do
      {down_ms, c_down, nil, nil}
    else
      case Showcase.helper() do
        {:restarting, _} when down_ms == nil ->
          Process.sleep(10)
          poll_helper_recovery(os_pid, t0, mono() - t0, Showcase.all())

        {:up, p} when p != os_pid ->
          {down_ms, c_down || Showcase.all(), p, mono() - t0}

        _ ->
          Process.sleep(10)
          poll_helper_recovery(os_pid, t0, down_ms, c_down)
      end
    end
  end

  defp wait_helper(pred, timeout) do
    h = Showcase.helper()

    cond do
      h != :unknown and pred.(h) ->
        h

      timeout <= 0 ->
        raise "helper never reached the expected state"

      true ->
        Process.sleep(20)
        wait_helper(pred, timeout - 20)
    end
  end

  defp wait_until(fun, timeout) do
    cond do
      fun.() ->
        true

      timeout <= 0 ->
        false

      true ->
        Process.sleep(10)
        wait_until(fun, timeout - 10)
    end
  end

  # Phase 4 ---------------------------------------------------------------------
  defp crash_one(cfg) do
    pids = Showcase.clerk_pids()

    rows =
      for pid <- pids,
          [{_, idx, held, _, _}] <- [:ets.lookup(:showcase_clerks, pid)],
          do: {pid, idx, held}

    {victim, vidx, _} = Enum.find(rows, hd(rows), fn {_, _, h} -> h == 0 end)
    before = MapSet.new(pids)
    others = MapSet.delete(before, victim)
    procs_before = :erlang.system_info(:process_count)
    c0 = Showcase.all()
    t0 = mono()
    Process.exit(victim, :kill)

    replaced =
      wait_until(
        fn ->
          now = MapSet.new(Showcase.clerk_pids())
          MapSet.size(now) == MapSet.size(before) and not MapSet.member?(now, victim)
        end,
        3000
      )

    ms = mono() - t0
    after_set = MapSet.new(Showcase.clerk_pids())
    new = MapSet.difference(after_set, before) |> MapSet.to_list()

    State.incident(:clerk, %{
      status:
        if(replaced, do: "one session killed, replaced by its supervisor", else: "NOT replaced"),
      victim: inspect(victim),
      victim_index: vidx,
      replacement: Enum.map_join(new, ",", &inspect/1),
      replaced_in_ms: ms,
      sessions_before: MapSet.size(before),
      sessions_after: MapSet.size(after_set),
      other_sessions_unchanged: MapSet.subset?(others, after_set),
      other_sessions_count: MapSet.size(others),
      beam_processes_before: procs_before,
      beam_processes_after: :erlang.system_info(:process_count)
    })

    rest_of_phase(cfg.crash_one)
    still = MapSet.subset?(others, MapSet.new(Showcase.clerk_pids()))

    State.incident(:clerk, %{
      other_sessions_unchanged_at_phase_end: still,
      attempts_by_others_during_phase: Showcase.diff(c0, Showcase.all()).attempted
    })
  end

  # Phase 5 ---------------------------------------------------------------------
  defp db_outage(cfg) do
    restarts0 = State.get().sup_restarts
    c0 = Showcase.all()
    t0 = mono()
    State.incident(:db, %{status: "stopping database"})
    :persistent_term.put({Showcase, :db_stopped}, true)
    {out, code} = compose(["stop", "db"])
    stop_ms = mono() - t0
    State.incident(:db, %{status: "database stopped", stop_command_ms: stop_ms, stop_exit: code})
    if code != 0, do: IO.puts(:stderr, "showcase: docker compose stop failed: " <> out)

    wait_until(fn -> not Showcase.Probe.reachable?() end, 3000)
    c_down = Showcase.all()
    Process.sleep(cfg.outage_hold * 1000)
    c_up0 = Showcase.all()
    ok0 = c_up0.db_ok
    t_up = mono()
    State.incident(:db, %{status: "starting database"})
    task = Task.async(fn -> compose(["up", "-d", "--wait", "db"]) end)
    recovered = wait_until(fn -> Showcase.get(:db_ok) > ok0 end, 60_000)
    first_ok_ms = mono() - t_up
    {_, up_code} = Task.await(task, 120_000)
    :persistent_term.put({Showcase, :db_stopped}, false)
    c_rec = Showcase.all()
    during = Showcase.diff(c_down, c_up0)

    State.incident(:db, %{
      status: if(recovered, do: "recovered", else: "NOT recovered"),
      stop_command_ms: stop_ms,
      outage_seconds_with_database_down: cfg.outage_hold,
      attempts_while_down: during.attempted,
      refused_db_unavailable: Showcase.diff(c0, c_rec).db_unavailable,
      refused_db_unavailable_while_down: during.db_unavailable,
      pool_busy_while_down: during.pool_busy,
      bookings_created_while_down: during.created,
      compose_up_command_ms: mono() - t_up,
      compose_up_exit: up_code,
      time_to_recover_ms: if(recovered, do: first_ok_ms),
      time_to_recover_note:
        "from the start of `docker compose up -d --wait db` to the first successful booking round trip",
      supervisor_restarts_during_outage: State.get().sup_restarts - restarts0
    })

    Process.sleep(cfg.recovery_run * 1000)
  end

  defp compose(args),
    do: System.cmd("docker", ["compose" | args], cd: File.cwd!(), stderr_to_stdout: true)

  # Phase 6 ---------------------------------------------------------------------
  defp settle(cfg) do
    Showcase.set_flag(2)
    wait_until(fn -> Showcase.held_total() == 0 end, (cfg.settle + 10) * 1000)
    Showcase.set_flag(0)
    Process.sleep(600)
    drained = wait_until(fn -> lag() == 0 end, 60_000)
    State.incident(:settle, %{inbox_drained: drained, held_bookings_left: Showcase.held_total()})
    rest_of_phase(cfg.settle)
  end

  defp lag do
    ServiceContinuity.DeliveryRepo.query!(
      "SELECT count(*)::int FROM events e WHERE NOT EXISTS (SELECT FROM inbox i WHERE i.event_id = e.id)"
    ).rows
    |> hd()
    |> hd()
  rescue
    _ -> -1
  end

  defp drain_all do
    if Delivery.drain() > 0, do: drain_all()
  end

  # Final ----------------------------------------------------------------------
  defp finish(cfg, start) do
    # In-flight work needs a moment to be counted.
    wait_until(fn -> accounting_gap(Showcase.all()) == 0 end, 3000)
    final = Showcase.sql_checks()
    c = Showcase.all()
    s = State.get()
    maxes = Showcase.Checker.maxes()
    gap = accounting_gap(c)
    inc = s.incidents

    must_be_zero = [
      {"double_bookings_final", final.double_bookings},
      {"double_bookings_max_seen_during_run", maxes.double_bookings},
      {"bookings_without_exactly_one_event_final", final.bookings_bad_events},
      {"bookings_without_exactly_one_event_max_seen", maxes.bookings_bad_events},
      {"inbox_lag_after_settle", final.inbox_lag_events},
      {"active_rows_after_settle", final.active_rows},
      {"attempts_not_accounted_for", gap},
      {"bookings_created_while_db_down", get_in(inc, [:db, :bookings_created_while_down]) || 0}
    ]

    must_be_true = [
      {"helper_restarted", get_in(inc, [:helper, :status]) == "recovered"},
      {"capacity_process_restarted_by_supervisor",
       get_in(inc, [:capacity_process, :status]) == "restarted by supervisor"},
      {"old_helper_os_process_gone",
       get_in(inc, [:capacity_process, :old_helper_os_process_gone]) == true},
      {"one_session_replaced",
       get_in(inc, [:clerk, :status]) == "one session killed, replaced by its supervisor"},
      {"other_sessions_unchanged",
       get_in(inc, [:clerk, :other_sessions_unchanged_at_phase_end]) == true},
      {"database_recovered", get_in(inc, [:db, :status]) == "recovered"},
      {"refusals_seen_while_db_down", (get_in(inc, [:db, :refused_db_unavailable]) || 0) > 0},
      {"no_app_supervisor_restart_during_outage",
       get_in(inc, [:db, :supervisor_restarts_during_outage]) == 0},
      {"sessions_all_live_at_end", length(Showcase.clerk_pids()) == cfg.sessions}
    ]

    bad =
      Enum.filter(must_be_zero, fn {_, v} -> v != 0 end) ++
        Enum.filter(must_be_true, fn {_, v} -> v != true end)

    total_s = Float.round((mono() - start) / 1000, 1)

    summary = %{
      ok: bad == [],
      failed_checks: Enum.map(bad, &elem(&1, 0)),
      session_kind: "simulated_clerks",
      config: Map.drop(cfg, [:serve]),
      total_seconds: total_s,
      under_150_s: total_s < 150,
      must_be_zero: Map.new(must_be_zero),
      must_be_true: Map.new(must_be_true),
      bookings: %{
        attempted: c.attempted,
        created: c.created,
        refused_taken: c.taken,
        repeats_recognized: c.replayed,
        refused_db_unavailable: c.db_unavailable,
        refused_pool_busy: c.pool_busy,
        other_errors: c.other_error,
        cancelled: c.cancel_ok,
        bookings_rows_since_start: final.rows_since_start,
        note:
          "rows_since_start can exceed created: an attempt whose outcome was unknown may have committed, and its retry then reads as a repeat"
      },
      sql_final: final,
      peak_beam_processes: :erlang.system_info(:process_count),
      phases: s.phases,
      incidents: inc
    }

    State.update(&%{&1 | phase: "done", idx: 6, summary: summary})
    Process.sleep(cfg.linger * 1000)

    File.write!(
      Path.join(System.get_env("SHOWCASE_DIR", "artifacts/showcase"), "summary.json"),
      Jason.encode!(summary, pretty: true) <> "\n"
    )

    IO.puts(Jason.encode!(summary, pretty: true))
    System.halt(if summary.ok, do: 0, else: 1)
  end

  defp accounting_gap(c) do
    c.attempted -
      (c.created + c.taken + c.replayed + c.key_conflict + c.db_unavailable + c.pool_busy +
         c.other_error)
  end
end

Showcase.Run.main()
