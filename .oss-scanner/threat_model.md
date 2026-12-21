<!--
SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# Threat model

## What this project is

Service Continuity Reference is a local lab for made-up data. It books appointment slots for two "desks" (North and South) and shows how an Elixir system keeps working when parts of it fail. One shared operator uses it on one machine. There is no sign-in yet: anyone who can open the page is the operator. It is not meant to be reachable from a network or to hold real records.

Stack: Elixir 1.20 on OTP 28, Phoenix LiveView, Bandit, Ecto and PostgreSQL 18, and one small Rust program (`native/capacity.rs`).

Reports about code that is only a demo or a script (see "Out of scope") are not wanted. Reports about the five promises below are.

## Where untrusted input enters

1. **LiveView events** (`lib/service_continuity_web/desk_live.ex`). A browser sends a service, a slot number and a ticket id. The allowed values are fixed lists in the code: three services, slots 0 to 11, a UUID ticket. The database checks the rules again. Look for any event the page accepts with an unexpected type, size or value.
2. **The database.** Four logins (`sc_north`, `sc_south`, `sc_delivery`, `sc_counts`) connect over TLS 1.3. Each can do one job. Row-level security keeps North and South apart. Data read back from the database is also not fully trusted: it must never be shown unescaped.
3. **The Rust helper's two bytes** (`lib/service_continuity/capacity.ex`, `native/capacity.rs`). The application sends two bytes (a 12-bit mask) to the helper through a Port and reads one byte back. The answer is only a hint. It never decides a booking. The helper runs as the same user, so the boundary protects against a crash, not against hostile code.
4. **HTTP requests** to the HTTPS listener on 127.0.0.1: headers, cookies, the WebSocket origin.
5. **Build inputs**: packages, images and build tools. These are fixed by checksum, digest or commit.

## The five promises

A report that breaks one of these is a real finding.

1. The page and the database answer on this machine only. The page speaks HTTPS only. The database speaks TLS 1.3 only.
2. The application connects only to a database that shows the lab's own certificate (certificate and name check).
3. No password or key is in the source, the logs or the release.
4. One desk cannot read or change another desk's bookings, even if the application has a fault in its own checks.
5. A window is never booked twice, and a booking is never stored without its event.

## Components that matter most

- `priv/repo/*.sql`: row-level security, grants, the unique index, the trigger. Promises 4 and 5 rest here.
- `lib/service_continuity/scheduling.ex` and `delivery.ex`: booking and event delivery.
- `lib/service_continuity_web/` (`desk_live.ex`, `endpoint.ex`, `security_headers.ex`, `router.ex`): the browser edge.
- `config/runtime.exs`: TLS settings, loopback binding, origin check, secrets read from `.lab/`.
- `lib/service_continuity/capacity.ex` and `native/capacity.rs`: the Rust boundary. The helper forbids `unsafe`.
- `rel/` and the release: no stored cookie, no crash dump.

Less important: `lib/service_continuity/reporting.ex` (two aggregate counts, by design visible across desks).

## In scope

- A remote machine or a web page in the same browser (cross-site request, WebSocket from another origin, DNS rebinding) reaching the lab.
- Wrong or hostile input to any LiveView event.
- A stolen password of one database role being used for more than that role's job.
- A program that poses as the database being accepted.
- SQL injection, script injection, request forgery, missing access checks, secrets in source or logs or the release.
- A double booking, or a booking without its event, under concurrent callers.
- Crashes and memory errors in the Rust helper that reach the application.

## Out of scope

- Anyone who already controls the user account, the administrator (root) account, or Docker on the machine. The Docker administrator can read `.lab/` while the database starts. This is stated in `docs/ASSURANCE.md`.
- Another local user opening the page. The page is open to every local user today. The `.lab/` folder is private to its owner.
- No sign-in. This is known; card 10 adds it. Do not report "no authentication" or "every visitor can cancel any North booking".
- Overload and denial of service by many requests. Card 14 measures that. A crash of one session is low (see below).
- A record an administrator can alter. No tamper evidence is claimed.
- `scripts/showcase`, the demo-video tooling and `scripts/browser_smoke.py`. These are developer tools, not part of the application or the release.
- `test/`, `test/bad_examples/` (bad on purpose, to prove the checks reject them), `.github/`, `docs/` and `PLAN.md`.
- Known Erlang flaw CVE-2026-133565: no fix exists in any OTP 28 release. It needs a packet size setting of 4294967293 or more, and this application sets none. Report it only if you find a way to set that value.
- Aggregate counts that reveal activity in a very small population. This is documented.

## Severity scale

- **Critical**: breaks row-level security between desks (one desk reads or changes the other's bookings); a double booking; a booking stored without its event; any way to run code in the application or the database from the network; a network login as `postgres`.
- **High**: a secret (password, key, session secret) in logs, in the release or in source; the page or database reachable from outside this machine; TLS or the certificate check turned off or bypassable; an accepted cross-origin LiveView connection; a database role that can do more than its one job.
- **Medium**: a stored or reflected script injection that the content security policy does not stop; a request-forgery bypass that needs a user action; a way to make the Rust helper return wrong answers that change what the page shows; a bad build input accepted without a checksum.
- **Low**: a crash or hang of one session or one LiveView process that the supervisor recovers; a wrong message or status; a hardening gap with no demonstrated effect; a documentation claim that is not true.

A finding without a working reproducer is at most low. Say so in the report.

## How to exercise it

- Setup (the Dockerfile already did this): `scripts/lab_setup.sh` makes passwords and certificates in `/src/.lab`. `sc-db start` starts PostgreSQL 18 on 127.0.0.1:55488 with the lab's TLS settings. It is safe to run again.
- Tests: `make test` (Rust tests, then `mix test` with coverage). The page for tests listens on 127.0.0.1:4011.
- Permissions are in `test/permissions_test.exs`. Secure defaults are in `test/secure_defaults_test.exs`. Booking races are in `test/scheduling_property_test.exs`.
- Every quality check: `make check` (needs the database).
- The compiled release is in `_build/prod/rel/service_continuity`.

## Anything to leave alone

- The signing salts in the source are salts, not secrets.
- The default PostgreSQL rights for PUBLIC (connect, temporary tables) stay. The connection rules allow only the four roles.
- The release finds `.lab/` from the working folder unless `SC_LAB_DIR` is set. Local users are only partly in scope.
- Many open pages share one Rust helper. Under load the hint turns to "unavailable"; bookings are not affected.
- The Rust helper inherits the application's environment. It runs as the same user.
- Findings already fixed in `docs/SECURITY_REVIEW.md` (F1 to F5).
