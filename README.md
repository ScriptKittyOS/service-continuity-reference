<div align="center">

# Service Continuity Reference

### What happens to a public service desk when its parts fail?

A runnable lab with made-up data. Two clerks book the same window at once, a worker dies mid-delivery,<br>
a helper program is killed, the whole runtime restarts. You watch what the system accepts, what it refuses, and what survives.

<br>

[![Lab checks](https://github.com/ScriptKittyOS/service-continuity-reference/actions/workflows/check.yml/badge.svg?branch=main)](https://github.com/ScriptKittyOS/service-continuity-reference/actions/workflows/check.yml)
[![OpenSSF Best Practices](https://www.bestpractices.dev/projects/18453/badge)](https://www.bestpractices.dev/projects/18453)
[![Licence](https://img.shields.io/badge/licence-Apache--2.0-2ea043?style=flat-square)](LICENSE)
[![Status](https://img.shields.io/badge/status-pre--release-d29922?style=flat-square)](#status)

**[Quick start](#quick-start)** &nbsp;·&nbsp;
**[Walkthrough](docs/DEMO.md)** &nbsp;·&nbsp;
**[Architecture](docs/ARCHITECTURE.md)** &nbsp;·&nbsp;
**[Security case](docs/ASSURANCE.md)** &nbsp;·&nbsp;
**[Results](docs/VERIFICATION.md)** &nbsp;·&nbsp;
**[Roadmap](ROADMAP.md)**

</div>

---

Built with Elixir, Phoenix LiveView and PostgreSQL, with one small Rust helper. Everything is open source and runs on one machine, with no cloud account, no proprietary service and no AI model calls.

The lab tests one question: can a small agency team keep an appointment desk usable through partial failures, never lose or double a booking, and explain afterwards what happened, using ordinary open-source tools? See the [delivery plan](PLAN.md).

<table>
<tr>
<td width="74%"><img src="docs/desktop.png" alt="The North office desk in a desktop browser: three services, twelve half-hour windows with one booked, a suggestion from the Rust helper, a recognised repeat, and a timeline showing the confirmation as delivered"></td>
<td width="26%"><img src="docs/mobile.png" alt="The same desk at phone width"></td>
</tr>
</table>

## Watch it

[![The showcase video: 500 clients, a crashed helper and a database outage, measured](docs/media/demo-showcase.png)](docs/media/demo-showcase.mp4)

**[Watch the 2½-minute showcase](docs/media/demo-showcase.mp4)**. 500 simulated clients race for 8 booking windows while the Rust helper is killed, one client is killed, and the database is switched off. Every number on screen comes from that run: 0 double bookings, 0 lost events, 0 bookings written while the database was down. The clients are simulated: each is its own lightweight BEAM process running the same booking code as the page. [How it is made](scripts/showcase/README.md).

## What it shows

Each row is a failure the lab causes on purpose, and the check that proves the result. Run them yourself with the commands under [Check it yourself](#check-it-yourself).

| What goes wrong | What happens | Proved by |
|---|---|---|
| Up to 32 requests try to book the same window at the same moment | Exactly one booking. In 30 waves, every wave had one winner, and the 380 other attempts were refused as conflicts | `make measure`, [results](docs/VERIFICATION.md#08-contention-measurements) |
| A request is sent twice, for example after a lost reply | It is recognised as a repeat. One booking, one event | `test/scheduling_test.exs`, property tests |
| A write fails halfway | The booking and its event are stored together or not at all | `test/scheduling_test.exs` |
| One desk tries to read or change another desk's bookings | No rows come back and nothing changes, even through direct SQL | `test/permissions_test.exs` |
| The delivery worker is killed | A new worker starts, and the pending confirmation is still delivered once | `test/resilience_test.exs` |
| The Rust helper process is killed | Booking keeps working without suggestions, and suggestions return when it restarts | `test/resilience_test.exs` |
| The whole application stops and starts again | A fresh runtime finds the booking and its one pending event | `make restart` |

These are checks on one machine. They are not a production trial, a security assessment or a speed comparison. The [experiment protocol](docs/EXPERIMENTS.md) lists what is measured, and what waits for later cards.

## How it fits together

A request travels from the browser to the database. Events then flow back to the page.

```mermaid
flowchart LR
  B["Browser"] -->|"HTTPS, 127.0.0.1 only"| P["Phoenix LiveView page"]
  P -->|"events"| S["Booking code: Scheduling"]
  S -->|"TLS 1.3, one role per desk"| D[("PostgreSQL 18")]
  D --- R["Row-level security per desk"]
  D --- T["Trigger writes the event to the outbox"]
  W["Delivery pipeline: Clock and Consumer"] -->|"reads events, role sc_delivery"| D
  W -->|"writes inbox rows"| D
  P -->|"occupied slots"| C["Capacity owner"]
  C <-->|"Port: 2 bytes out, 1 byte back"| H["Rust helper"]
  C -.->|"answer is only a hint"| P
  S -->|"broadcast after commit"| U["Phoenix PubSub"]
  W -->|"broadcast when inbox rows are added"| U
  U -->|"push update"| P
```

The supervision tree shows what restarts what. The root supervisor uses `one_for_one`, so one failed child restarts alone. The children start in this order.

```mermaid
flowchart TD
  SUP["ServiceContinuity.Supervisor: one_for_one"]
  SUP --> A1["1. ServiceContinuity.DeskRepo"]
  SUP --> A2["2. ServiceContinuity.CountsRepo"]
  SUP --> A3["3. ServiceContinuity.DeliveryRepo"]
  SUP --> A4["4. Phoenix.PubSub: ServiceContinuity.PubSub"]
  SUP --> A5["5. ServiceContinuity.Capacity"]
  SUP --> A6["6. ServiceContinuity.SouthRepo: tests only"]
  SUP --> A7["7. ServiceContinuity.Delivery.Pipeline: not in tests"]
  SUP --> A8["8. ServiceContinuityWeb.Endpoint"]
  A7 -->|"one_for_all"| A7a["ServiceContinuity.Delivery.Clock"]
  A7 -->|"one_for_all"| A7b["ServiceContinuity.Delivery.Consumer"]
```

For more detail, see [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Status

**Pre-release.** There is no published release yet.

- Cards 00 to 09 are verified: the database boundaries, atomic bookings, two live browser tabs, local delivery, the native helper boundary, recovery and the first measurements.
- Milestone M0, the open-source baseline, is done: the licence, fixed versions for every build input, HTTPS only for the page and TLS 1.3 only for the database, a security case, `make check` and a self-test showing that every check can fail.
- Next: card 10, sign-in and live revocation, and card 11, an outage of a downstream service. See the [roadmap](ROADMAP.md) and the [register of work cards](docs/SLICES.md).

## Quick start

> [!WARNING]
> Use a disposable local Linux development machine. The demo has **one shared operator, no sign-in and made-up tickets**. Anyone who can open the page can operate the North desk. Never expose the service, never set it up on an existing business database cluster, and never use real data.

**You need**

- The exact Erlang and Elixir versions in [.tool-versions](.tool-versions), and the Rust version in [rust-toolchain.toml](rust-toolchain.toml) with a linker
- GNU Make, Python 3.10 or later, OpenSSL 3 and curl
- Docker Compose v2 with `--wait`
- Internet access the first time, to download dependencies and the database image

PostgreSQL runs in Compose. Elixir and Rust run on the host. The browser scripts come from the locked Hex packages: there is no npm, no asset watcher and no external CDN. The application refuses to start on an Erlang release with a known certificate flaw.

**Run it**

```sh
cd service-continuity-reference
make tools
make setup
make check
make demo
```

Setup makes random passwords and certificates in `.lab/`, a folder that git ignores and only you can read. It can run again at any time: it keeps valid passwords and certificates, and renews certificates that are about to expire.

**Use it**

1. Open **https://localhost:4010/** in two tabs. The browser warns, because the certificate comes from your own lab. Accept the warning for this address. There is no unencrypted port.
2. Reserve a window in one tab, and watch the other tab update.
3. Click **Replay last reservation**: it is recognised as a repeat, and nothing changes. Then cancel from the second tab.
4. Pick another service.
5. Watch the timeline as a queued event becomes delivered.
6. Press Ctrl+C twice to stop the server. `make stop` stops Compose and keeps the database.

The [walkthrough](docs/DEMO.md) adds the failure steps: the permission tests, killing the worker and the helper, a restart and a measurement.

**Ports.** The defaults are 4010 for the page and 55488 for PostgreSQL. If one is taken, export `SC_PORT` and `SC_PGPORT` **before** setup, and use the same settings in every terminal. Tests use `SC_TEST_PORT`, by default one above `SC_PORT`, so they can run beside the demo.

**Remove it.** `docker compose down --volumes` deletes the database and its made-up data. Then delete this folder. Outside it, only Hex and Rebar (installed for your user by the two `mix local` commands) and the PostgreSQL image (find it with `docker image ls postgres`) remain.

## Without Docker

1. Run `scripts/lab_setup.sh`. It makes the passwords and certificates in `.lab/`.
2. Provide a dedicated local PostgreSQL 18 cluster on 127.0.0.1:55488. Copy `db.crt`, `db.key` and the five `.pw` files from `.lab/` to a folder that only the postgres system user can read. In `postgresql.conf`, with your folder in place of `/srv/lab`:

   ```text
   listen_addresses = '127.0.0.1'
   port = 55488
   ssl = on
   ssl_cert_file = '/srv/lab/db.crt'
   ssl_key_file = '/srv/lab/db.key'
   ssl_min_protocol_version = 'TLSv1.3'
   password_encryption = 'scram-sha-256'
   ```

3. Make this the whole `pg_hba.conf`, then restart the server:

   ```text
   local all postgres peer
   hostssl continuity_dev,continuity_test sc_north,sc_south,sc_delivery,sc_counts 127.0.0.1/32 scram-sha-256
   host all all 0.0.0.0/0 reject
   host all all ::/0 reject
   ```

4. As the postgres system user, in a copy of this checkout it can read: `SC_SECRETS=/srv/lab psql -X -p 55488 -d postgres -f priv/repo/bootstrap.sql`
5. As yourself: `mix deps.get --check-locked`, `make native`, `make check`, `make demo`.

This path has not been tested yet. The Docker path is the tested one.

## Check it yourself

| Command | What it does |
|---|---|
| `make check` | Every check: format, warnings, lint, advisories, secrets, licence lines, fixed inputs, Rust, and all tests with coverage |
| `make selftest` | Shows that each check rejects a known-bad example |
| `make restart` | Two separate runtime launches, with a pending event across the boundary |
| `make measure` | 30 waves of competing bookings, with the raw JSON in `artifacts/` |
| `make release` | Builds the release, starts it and checks that only HTTPS on this machine answers |
| `make repeat` | Builds the release twice from clean copies and shows that every file is identical |
| `scripts/lab_renew_check.sh` | New passwords and certificates reach the running database, and the old ones stop working. Needs `psql` |
| `make browser` | Optional desktop and phone-width Playwright test against the running dev server. Needs a free document window, and leaves one cancelled made-up ticket |

For `make browser`, install the browser tooling in an isolated Python environment with `pip install playwright` and `python -m playwright install chromium`, or set `CHROMIUM` to an existing compatible executable. Set `SCREEN_DIR` to an existing folder for screenshots.

The setup creates two databases, `continuity_dev` for the browser and `continuity_test` for the tests. Tests work on committed rows, so that separate connections can be exercised. Each test cancels active made-up bookings before it starts, and older rows remain. Run only one check, restart or measurement command at a time against one lab database.

## Troubleshooting

- A database error on startup usually means the mapped port or login is wrong. It can also mean that `.lab/` was renewed or removed. Run `make setup` again. Do not grant elevated privileges to app logins.
- Missing suggestions indicate an unavailable native helper. Rebuild with `make native` in the same checkout. Restart the server if the build directory predates the helper.
- If Hex reports a BEAM opcode incompatibility, build Hex from a reviewed compatible source tag with your installed OTP, or install a matching archive. The verification record includes the toolchain used here.
- The test-only LazyHTML dependency may need a C++17 compiler, CMake and Git when its prebuilt binary is unavailable. An installed toolchain and network access are required for a fresh build.
- If the runtime is stale after switching OTP versions, use a new checkout and a compatible Hex/Rebar setup. The repository intentionally excludes executable dependencies, built binaries and database files.

## Security

The lab makes five promises, each argued and tested in the [security case](docs/ASSURANCE.md):

1. The page and the database answer on this machine only. The page speaks HTTPS only, and the database TLS 1.3 only.
2. The application connects only to a database that shows the lab's own certificate.
3. No password or key is in the source, the logs or the release.
4. One desk cannot read or change another desk's bookings, even if the application has a fault in its own checks.
5. A window is never booked twice, and a booking is never stored without its event.

There is no sign-in yet: anyone who can open the page is the operator. Card 10 adds it.

- Report a vulnerability privately as described in [SECURITY.md](SECURITY.md).
- [docs/BADGE.md](docs/BADGE.md) gives our own answers to the OpenSSF Best Practices criteria, met and not yet met. No badge has been requested.
- Every build input has a fixed version, and a daily job checks the locked dependencies against known advisories.

## Who does what

The demo is built so that each guarantee comes from one place, and you can see which.

| Guarantee | Comes from |
|---|---|
| A window is never booked twice | A unique index in PostgreSQL, not application code |
| A booking and its event are stored together | A database trigger, inside the same transaction |
| A desk sees only its own bookings | Separate database logins and row-level security |
| A dead worker is replaced | The Erlang/OTP supervisor |
| Other tabs show the change | Phoenix PubSub and LiveView, reloading from the database |
| A crash in the native helper stays contained | The Rust helper runs as a separate process behind a Port |

The [architecture](docs/ARCHITECTURE.md) has the request path, the ownership of each part and the failure assumptions.

## What this is, and is not

It is a reference: a small, honest, reproducible example of the behaviour an agency should demand of a service, with the evidence to check it.

It is not:

- a production system, or a template for one. The release build serves made-up data on the local machine only
- a speed comparison. One implementation cannot show that it is faster than another
- an authorization to operate anywhere. That needs its own review and an accountable operator
- connected to real people, real data, cloud services, payment providers or AI models

## What is in the repository

| Path | Contents |
|---|---|
| `lib/` | The Phoenix application: scheduling, delivery, reporting, the helper's owner, and the LiveView desk |
| `native/capacity.rs` | The Rust helper, one file |
| `priv/repo/` | Database setup: roles, grants, row-level security, the trigger and migrations |
| `test/` | ExUnit and property tests, including the permission, resilience and secure-default tests |
| `scripts/` | Lab setup and renewal, the checks, the release check, measurement and the browser test |
| `docs/` | Architecture, the security case, the experiment protocol, results, decisions and the work cards |

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md). Work follows the [register of work cards](docs/SLICES.md), one card at a time, each with its own acceptance checks. A change is merged after its checks pass on GitHub and a maintainer other than its author has approved it. The project has two maintainers, as described in [GOVERNANCE.md](GOVERNANCE.md). Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md). [AGENTS.md](AGENTS.md) is the short working agreement for anyone, person or coding agent, taking a card.

The checks also run on GitHub Actions for every pull request.

## Contact

Questions about the project: dev@scriptkittyos.com. Security problems: see [SECURITY.md](SECURITY.md).

## Licence

Apache License 2.0. See [LICENSE](LICENSE), [NOTICE](NOTICE) and [where the code comes from](PROVENANCE.md). Changes are listed in the [changelog](CHANGELOG.md).
