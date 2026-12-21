<!-- SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC -->
<!-- SPDX-License-Identifier: Apache-2.0 -->

# Showcase: what the BEAM gives, measured

A timed scenario that runs inside the app's own BEAM node, against the local test
database, and writes real measurements to a file. A 1920x1080 page
(`stage.html`) draws them live, for screen recording.

Nothing on the page is typed in. Every number comes from the running node or from
SQL. The one thing that is simulated is labelled in every snapshot (see
"What is simulated").

## Run

Needs the lab set up (`make setup`), the database up (`make db`) and the Rust
helper built (`make native`). Then, from the repository root:

```
MIX_ENV=test mix run scripts/showcase.exs
```

Run it at low priority if the machine is shared:
`nice -n 19 ionice -c3 env MIX_ENV=test mix run scripts/showcase.exs`.

The test environment starts the https endpoint by itself, in the same node, on
port `SC_PORT + 1` (4011 by default). Do not run `make demo` at the same time on
the same database; `make demo` uses the dev database and port 4010, so it does not
clash, but the showcase must be the only thing using `continuity_test`.

The script also serves the stage page on loopback only:

- stage page: `http://127.0.0.1:8099/`
- raw data: `http://127.0.0.1:8099/metrics.json`
- the real app page, to show beside the telemetry (a real LiveView, watching the
  same bookings): `https://localhost:4011/`

If you would rather use your own server, set `SHOWCASE_SERVE=0` and run
`python3 -m http.server 8099 --bind 127.0.0.1 --directory artifacts/showcase`.

The script exits 0 when every must-be-zero number is zero and every recovery
happened, and 1 otherwise. It prints a summary JSON and also writes
`artifacts/showcase/summary.json`. `artifacts/` is not tracked by git.

To start recording first, set `SHOWCASE_COUNTDOWN_S=10`: the page is live and
waiting, and the scenario starts after the countdown.

## Settings (environment)

| Variable | Default | Meaning |
|---|---|---|
| `SHOWCASE_SESSIONS` | 500 | simulated sessions to open |
| `SHOWCASE_WINDOWS` | 8 | size of the small set of windows they fight over |
| `SHOWCASE_THINK_MS` | 800 | mean pause between one session's actions (jittered 0.5x to 1.5x) |
| `SHOWCASE_REFRESH_MS` | 2000 | least time between one session's page-style refreshes |
| `SHOWCASE_WARMUP_S` | 6 | phase 1 length |
| `SHOWCASE_RACE_S` | 15 | phase 2 length |
| `SHOWCASE_CRASH_HELPER_S` | 14 | phase 3 length |
| `SHOWCASE_CRASH_ONE_S` | 8 | phase 4 length |
| `SHOWCASE_OUTAGE_HOLD_S` | 12 | seconds to keep the database down |
| `SHOWCASE_RECOVERY_RUN_S` | 4 | seconds of load kept after recovery |
| `SHOWCASE_SETTLE_S` | 10 | least length of phase 6 |
| `SHOWCASE_COUNTDOWN_S` | 0 | wait in phase `standby` before starting |
| `SHOWCASE_LINGER_S` | 6 | keep writing the `done` snapshot this long |
| `SHOWCASE_DRAIN_MS` | 100 | idle sleep of the delivery drainer |
| `SHOWCASE_DIR` | `artifacts/showcase` | output folder |
| `SHOWCASE_HTTP_PORT` | 8099 | loopback port for the stage page |
| `SHOWCASE_SERVE` | 1 | set 0 to skip the built-in static server |

With the defaults the run takes about 80 to 100 seconds. The database stop and
start add a few seconds each.

## Phases

1. `warmup`: sessions are opened in a ramp. Each is one BEAM process.
2. `race`: every session repeatedly tries to book one of a few windows, with
   jitter. Holders release windows, so the race keeps going.
3. `crash_helper`: the Rust helper OS process is killed with `kill -KILL`, as in
   `test/resilience_test.exs`. Then the process that owns it (`Capacity`) is
   killed and restarted by the application supervisor. The race keeps running.
4. `crash_one`: one session process is killed. Its supervisor replaces it. The
   script checks that every other session pid is unchanged.
5. `db_outage`: `docker compose stop db`, the load continues, then
   `docker compose up -d --wait db`. Refused attempts are counted. The script
   brings the database back up even if it fails part way.
6. `settle`: load stops, held windows are released, delivery drains, and the final
   SQL checks run.

## The numbers and how each is measured

Each snapshot in `metrics.json` (written every 250 ms to a temp file, then renamed,
so a reader never sees half a file):

| Field | Meaning and source |
|---|---|
| `phase`, `phase_elapsed_s`, `t` | phase name; seconds in phase; seconds since start (monotonic clock) |
| `beam.process_count` | `:erlang.system_info(:process_count)` for the whole node |
| `beam.memory_total`, `memory_processes` | `:erlang.memory(:total)` and `(:processes)` |
| `sessions.live` | session pids alive under the script's supervisor |
| `sessions.avg_memory_bytes` | mean of `Process.info(pid, :memory)` over those pids |
| `bookings.attempted` | calls to `Scheduling.reserve/3` (new, repeat and retry) |
| `bookings.succeeded` | results `{:ok, :created}` |
| `bookings.refused_taken` | results `{:error, :taken}` |
| `bookings.repeats_recognized` | results `{:ok, :replayed}` ("Repeat recognized") |
| `bookings.refused_db_unavailable` | calls that failed with a database connection error while the TCP probe says the database port is closed (or the error is not a pool-queue error) |
| `bookings.refused_pool_busy` | connection-pool queue timeouts while the database is reachable. Should be near 0; shown so that load problems are not hidden as "outage" |
| `sql.double_bookings` | SQL: number of (service, slot) groups with more than one non-cancelled row. Must be 0 |
| `sql.bookings_bad_events` | SQL: bookings without exactly one `reserved` event, or whose `cancelled` event count differs from 0 (active) or 1 (cancelled). Must be 0 |
| `sql.*_max_seen` | the largest value of each check seen at any snapshot during the run |
| `delivery.inbox_lag_events` | SQL: events with no row in `inbox` yet |
| `delivery.oldest_undelivered_age_s` | SQL: age of the oldest such event |
| `helper.state`, `helper.os_pid` | `:sys.get_state(Capacity)` is a port (up) or `nil` (restarting); `Port.info(port, :os_pid)` |
| `helper.restarts` | times the helper OS pid changed |
| `supervisor.children[]` | `Supervisor.which_children(ServiceContinuity.Supervisor)`; `restarts` counts changes of a child's pid between snapshots |
| `db.reachable` | independent TCP connect to the database port, every 100 ms (does not use the pools) |
| `incidents` | one record per crash, with measured times (below) |

SQL checks run through the app's own repos about twice a second. Under heavy load a
check can be a little stale; `sql.age_of_answer_ms` says how much. The final checks
run once more, directly, in phase 6.

Measured incident times:

- Helper restart: from the `kill -KILL` to the first 10 ms poll where `Capacity`
  holds a port with a different OS pid. It includes the fixed 1500 ms retry delay in
  `lib/service_continuity/capacity.ex`.
- Capacity process restart: from `Process.exit(pid, :kill)` to a new pid that
  already owns a running helper. The script also checks that the old helper OS
  process is gone.
- Session replacement: from killing one session to the supervisor having started its
  replacement, with the same number of sessions again.
- Time to recover: from the start of `docker compose up -d --wait db` to the first
  booking attempt that completes a database round trip. It includes the time the
  database pool needs to reconnect, which is not instant.

### Must be zero (the exit code depends on these)

Double bookings, bookings without exactly one event (final and highest seen),
inbox lag after settle, active rows after settle, attempts not accounted for
(attempted minus the sum of all outcomes), and bookings made while the database was
down. The script also fails if the helper, its owner, the killed session or the
database do not recover, if other sessions changed during the single-session crash,
or if a supervisor child of the app restarted during the database outage.

## What is simulated

**The sessions are `simulated_clerks`, not LiveView processes.** The usual way to
open a LiveView from Elixir without a browser, `Phoenix.LiveViewTest.live/2`, needs
the ExUnit test supervisor, which does not exist under `mix run`. So each session
here is a plain BEAM process (a GenServer) that keeps the same state the page keeps
(ticket key, last request, periodic refresh) and calls the same functions the page
calls: `Scheduling.reserve/3`, `Scheduling.cancel/1`, `Scheduling.active/1`,
`Capacity.hint/1`, and it subscribes to the same PubSub topic. Consequences:

- `sessions.avg_memory_bytes` is the memory of these processes, not of a LiveView
  process (which is larger). It is real, but it is not a LiveView figure.
- A clerk refreshes at most once per `SHOWCASE_REFRESH_MS`, not on every change.
- A real browser opened on `https://localhost:4011/` is a true LiveView session
  watching the same data, and updates as the race runs.

Also, `Delivery.Pipeline` is not started in the test environment (see
`config/config.exs`), so a script process calls `Delivery.drain/0`, the function the
pipeline's consumer calls. `delivery.drained_by` says so in every snapshot.

Nothing else is simulated. The database, the Rust helper, the supervisors and the
kills are real.

## Files

- `scripts/showcase.exs`: the scenario and the metrics writer.
- `scripts/showcase/stage.html`: the telemetry page. Plain HTML, CSS and JavaScript,
  no external assets. It copies itself into the output folder at start.

## Video pipeline

Offline pieces (need Playwright and Chromium, `CHROMIUM=/path/to/chrome`; and ffmpeg
with drawtext, `FFMPEG=/path/to/ffmpeg`):

- `replay.py`: loopback server that replays a recorded `metrics.jsonl` (the run
  appends every snapshot to `artifacts/showcase/metrics.jsonl`) or, with `--synth DIR`,
  a stand-in sequence built from the last `metrics.json` and `summary.json`. For
  layout and pipeline tests only.
- `record.py`: records the stage page and the real app page, both 1920x1080, and a
  `timeline.json` of phase starts. Start it first, then the scenario with
  `SHOWCASE_COUNTDOWN_S=12`. The lab certificate is trusted by public-key pin only.
- `facts.py`, `narrate.py`, `cards.py`: numbers from `summary.json` into
  `narration.json` and the card PNGs. Nothing is typed by hand.
- `compose.py`: cuts scenes by phase timestamp, burns subtitles, mixes one WAV per
  narration key (`<key>.wav`, optional `durations.json`) and writes `demo-showcase.mp4`.

