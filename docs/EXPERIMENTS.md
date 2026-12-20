# Experiment protocol

## Decision and attribution

A useful pilot must keep valid bookings recoverable and prevent conflicting changes under defined failures. A second question is whether the chosen architecture makes that easier or cheaper than an equally well-engineered alternative. Only the first question has local evidence here. Preserve this implementation as the control when extending it.

| Scenario | How to run now or what remains | Pass condition | Responsible mechanism |
|---|---|---|---|
| Worker terminates | resilience_test.exs | Consumer replaced, same desk repo, pending event delivered | Supervisor + durable outbox |
| Processing node disconnects | 12 | Reconnected users see committed state and all effects reconcile | Proxy, client retry and durable DB |
| Workload increases | make measure now, 14 for end-to-end | One winner each wave, no unexpected errors. Record tails and rejections. | Unique index, pool and admission policy |
| Submission repeated | scheduling_test.exs | Only one event per committed transition | Composite key and conflict classification |
| Interrupted write | scheduling_test.exs rollback now, 13 for DB loss | Both state and event commit together or neither does | SQL transaction and trigger |
| Unauthorized record read | permissions_test.exs | No unauthorized rows or writes even in direct SQL | Independent logins, grants and RLS |
| Operator revoked | 10 | Zero successful changes after committed revocation | New session and policy check |
| Client drops | browser_smoke.py reload now, 12 for partition | Receipt of committed state after reload. Future test must cover lost acknowledgment. | DB reload, PubSub and reconciliation |
| Rust subprocess dies | resilience_test.exs | Booking succeeds while hints unavailable and hint returns | Port and owning GenServer |
| External dependency offline | queued local events now, 11 for remote acknowledgment loss | Intake survives and effects reconcile within agreed backlog budget | Outbox, leases and idempotency |
| Database failover | 13 | One writer, bounded recovery and no unexplained lost keys | Fencing and replication |
| Runtime restarts | make restart | Fresh VM finds booking and one pending local effect | Persistent database |

## Small local workload

In a clean, idle lab, run `make check`, `make restart`, then `SC_REVISION="$(git rev-parse HEAD)" SC_MACHINE="your hardware and quotas" make measure` if using Git. The runner starts tasks concurrently, without a synchronized start barrier. Each wave contends for one open slot. Every request has a unique random UUID. The service, slot order and concurrency are fixed. No random data distribution or discarded warm-up. All test histories persist, so specify initial row count when comparing runs. Async delivery is disabled during measurements and drained explicitly afterward. No third-party systems are contacted.

- Individual durations use monotonic elapsed microseconds around Scheduling.reserve/3. They include pool wait, DB work and any synchronous notification call, exclude UUID generation, browser, network ingress and deferred delivery. Wave wall time also includes task startup and collection.
- Percentiles use nearest rank over all attempts per width. Conflicts are expected application outcomes. Winners and conflicts have different work. Separate them in any later comparison. The very small width-one sample makes its p95 and p99 equal to its maximum.
- Each wave checks database state after all tasks return, then cancels. One local receipt per reservation and cancellation is expected at the end of each group. A mismatch aborts the run before generating a success file. Save stderr and exit status for failed runs too.
- Source fingerprint covers sorted paths and bytes of mix.exs, mix.lock, lib, config, native, scripts and priv excluding priv/bin, with zero separators. Record local edits separately. No benchmark should be generalized beyond this host and workload.

## Wider trial proposal

Before measuring, agree on fixed hardware quotas, quotas for the load driver, test duration, data distribution, target response times, recovery objectives, allowable losses by operation and a stop rule. No service-level objective has been approved. Use synthetic fixtures and isolated systems. Start with a warm-up, follow a fixed arrival schedule, measure offered and completed work separately, and include dropped requests. Repeat each paired condition at least five times in randomized order. Log generator saturation and timeouts. Report run-level distributions and uncertainty by run, not by treating repeated requests as independent trials.

For each condition save the revision and dependency lock, resource limits, fixture/seed, timer scope, fault timestamp, number of accepted and rejected requests, commit and effect reconciliation, DB wait, CPU, peak memory, backlog, recovery time, user-visible failures, exclusions and operator actions. Include an unmodified run, then change one variable at a time. Keep PostgreSQL constraints the same across runtimes. Repeat with push updates versus periodic refresh for UI attribution. Compare Rust hints against a plain Elixir reference. Cold VM recovery cannot stand in for primary failover.

## Evidence template

```text
Card / hypothesis / expected outcome
Revision and environment / new deviations
Command / fixture / terminal status / elapsed time
Before state / intervention / after state
Accepted writes / missing IDs / duplicates / unexpected exposures
Observations with units / unresolved anomalies / raw file
Limits / change to recommendation / reviewer / next step
```
