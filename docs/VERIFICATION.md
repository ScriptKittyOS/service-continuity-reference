# Verification record · 2026-12-19

> This record describes the prototype, Civic Bench 0.1.0, under its original names. The code was renamed after the import. See [PROVENANCE.md](../PROVENANCE.md).
> The two screenshots were retaken on 2026-12-20 after the rename. The originals are in the first commit.

Verified means a concrete, local check passed under the stated conditions. These are single-host functional observations. No production validation, government endorsement, benchmark superiority, security assessment, fault-tolerant cluster or accreditation is represented.

[Terminal excerpt](evidence/transcript.txt) · [All timed attempts](evidence/contended-b3e3dc49-875e-4e44-bf28-0a9c148cbec8.json) · [Desktop](desktop.png) · [Mobile width](mobile.png)

## 00 Reproducible lab

Linux x86-64 sandbox, four BEAM schedulers, Erlang/OTP 28.5.0.9, Elixir 1.19.5, Phoenix 1.8.19, LiveView 1.2.18, PostgreSQL 18.7 and rustc 1.85.1. Used native PostgreSQL on loopback with SCRAM password authentication. Applied bootstrap twice to a new cluster. Both civic_dev and civic_test had one migration row. Locked dependency resolution, formatting and compilation with warnings as errors passed. Docker and the hosted Actions runner were unavailable. Their configurations have not been executed. On this host a downloaded Hex archive failed to load with OTP 28, so Hex 2.8.0 was compiled from its source tag. The Rust helper is built on the target host.

## 01 Database boundaries

Four real database roles passed the tests in test/permissions_test.exs. An unfiltered cross-desk ticket lookup returned no rows, a cross-desk update changed zero rows, aggregate reads succeeded, and direct record reads from the counts login failed. The inbox writer could not read tickets. These controls assume honest database administrators and no credential reuse by another process.

## 02 Atomic reservations

test/scheduling_test.exs exercised 24 distinct submissions to one slot, 16 same-key submissions, 12 concurrent cancellations, terminal state enforcement, invalid inputs and a forced rollback after creation of the event. Exactly one creation and one cancellation occurred in the replay case. The committed booking and event were both absent after rollback.

## 03 Two live clients

test/desk_live_test.exs covered two LiveViews, a new mount, invalid keys and service selection. An initial assertion exposed an ARIA selected-state serialization issue. Fixed by rendering explicit strings. The final browser check used Playwright with Chromium headless on desktop and mobile-width pages (1360 × 940 and 390 × 844). Both connected over WebSocket. The second client observed a reservation and cancelled after reload. The first observed delivery, replay and cancellation. No page errors or horizontal overflow observed. This was not a screen-reader audit or a physical mobile-device test.

## 04 Demand-driven local delivery

test/resilience_test.exs queued 12 events and confirmed the first drain delivered eight. Competing drains delivered four and zero, with none remaining. The browser also observed the automatic delivery path. No external messages were sent. There is no claim that a remote recipient will see exactly one effect.

## 05 Native helper boundary

rustc --test compared all 4,096 twelve-slot masks with a reference algorithm. The ExUnit fault check terminated the actual Port child by OS PID, observed the unavailable condition, reserved a window and obtained a correct hint after restart. The lab assumes a POSIX host and an installed kill command.

## 06 Isolated worker recovery

The test suspended the producer before committing, killed its paired consumer, observed a replacement consumer PID, verified the same desk repo PID and recovered the pending confirmation. It checked the active booking and a zero-row follow-up drain. This demonstrates one fault at a time.

## 07 Fresh runtime recovery

make restart passed with two independent BEAM invocations against the same running PostgreSQL. A booking and pending event survived a halt. A same-key retry was recognized and the inbox accepted one entry then zero. No physical database outage was involved.

## 08 Contention measurements

One fixed-order local run, ten waves per width, eight desk connections, 21 pre-existing North history rows, automatic delivery disabled, no warmups discarded. ExUnit seed 609489 preceded the measurement. The raw file records the source hash in lieu of a repository revision.

| Tasks per wave | Attempts | Created | Expected conflicts | Effects after cancel | p50 µs | p95 µs | p99 µs |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | 10 | 10 | 0 | 20 | 574 | 13675 | 13675 |
| 8 | 80 | 10 | 70 | 20 | 970 | 4825 | 6781 |
| 32 | 320 | 10 | 310 | 20 | 1655 | 2776 | 3374 |

All 30 waves met the single-winner invariant. A high fraction of the wider loads is expected contention. The apparent tail differences cannot be read as a scaling result. See the [measurement scope](EXPERIMENTS.md).

## 09 Local demonstration handoff

14 ExUnit tests and one exhaustive Rust test passed. The register is checked for valid ordering, references, required sections and dependencies. The browser check is separate from CI. The archive excludes cached dependencies and executables. Future reviewers should first run the quick start on a clean host, verify the Compose and CI paths, and record deviations before using results outside this lab. Remaining cards 10–17 are unverified.

A repeat [make check](evidence/check.txt) passed with seed 790055. The walkthrough's supervisor terminate/restart commands were also exercised against the dev DB with a pending synthetic event. It stayed pending during the pause and delivered after restart.
