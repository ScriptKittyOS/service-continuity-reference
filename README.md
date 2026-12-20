# Service Continuity Reference

A runnable, local modernization lab for a fictional public service center. Two clerks try to book the same window, a confirmation worker fails, or a native helper disappears. Observe what the system accepts, what it refuses, and what survives a restart. The stack stands on its own, with no proprietary services, cloud accounts or model calls.

[Plan](PLAN.md) · [18 work cards](docs/SLICES.md) · [Walkthrough](docs/DEMO.md) · [Architecture](docs/ARCHITECTURE.md) · [Experiments](docs/EXPERIMENTS.md) · [Verified results](docs/VERIFICATION.md)

![Live desktop view of the synthetic appointment desk](docs/desktop.png)

## Start here

Use a disposable local Linux development machine. The demo has **one shared operator, no sign-in and synthetic tickets**. Anyone who can open the page can operate the North desk. Setup makes random passwords and certificates in `.lab/`, a folder that git ignores and only you can read. Never expose the service, bootstrap on an existing business cluster or use real data. A release can be built with `make release`. It serves this machine only.

Install the exact Erlang and Elixir versions in [.tool-versions](.tool-versions) and the Rust version in [rust-toolchain.toml](rust-toolchain.toml) with a linker. Also needed: GNU Make, Python 3.10+, OpenSSL 3, curl and Docker Compose v2 with `--wait`. The application refuses to start on an Erlang release with a known certificate flaw. PostgreSQL runs in Compose. Elixir and Rust run on the host. The browser scripts come from the locked Hex packages. No npm, asset watcher or external CDN. First-time dependency and image downloads require internet access.

```sh
cd service-continuity-reference
mix local.hex --force
mix local.rebar --force
make setup
make check
make demo
```

Open **https://localhost:4010/** in two tabs. The browser warns, because the certificate comes from your own lab. Accept the warning for this address. There is no unencrypted port. Reserve a window, replay the same request and cancel from the second tab. Select a second service. Inspect the timeline as a queued event becomes delivered. Use Ctrl+C twice to exit the server. Run `make stop` to stop Compose while retaining the volume.

If a port is occupied, export `SC_PORT` for the page and `SC_PGPORT` for PostgreSQL **before** setup, and use the same shell settings in every terminal. Defaults are 4010 and 55488. Tests use `SC_TEST_PORT`, by default one above `SC_PORT`, so they can run beside the demo. Use a fresh, dedicated DB cluster. Setup can run again at any time. It keeps valid passwords and certificates, and renews certificates that are about to expire.

### Remove it

`docker compose down --volumes` deletes the database and its made-up data. Then delete this folder. Nothing is installed anywhere else.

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

The setup creates continuity_dev and continuity_test. Tests operate on committed rows to exercise separate connections. Each test cancels active synthetic test bookings before it starts. Historical rows remain. Use only one check, restart or measurement command at a time per lab cluster. The normal browser uses continuity_dev.

### Evidence commands

| Command | Result |
|---|---|
| `make check` | Every check: format, warnings, lint, advisories, secrets, licence lines, fixed inputs, Rust, and all tests with coverage |
| `make selftest` | Shows that each check rejects a known-bad example |
| `make restart` | Two BEAM launches with a pending event across the boundary |
| `make measure` | 30 contention waves, raw JSON in artifacts/ |
| `make release` | Builds the release, starts it and checks that only HTTPS on this machine answers |
| `scripts/lab_renew_check.sh` | New passwords and certificates reach the running database, and the old ones stop working. Needs `psql` |
| `make browser` | Optional desktop and mobile-width Playwright smoke test against the running dev server. Requires a free document slot. Leaves a cancelled synthetic ticket. |

Install optional browser tooling in an isolated Python environment with `pip install playwright` and `python -m playwright install chromium`, or set CHROMIUM to an existing compatible executable. Use `SCREEN_DIR` for optional screenshots in an existing directory.

### Troubleshooting

- A database error on startup usually means the mapped port or login is wrong. It can also mean that `.lab/` was renewed or removed. Run `make setup` again. Do not grant elevated privileges to app logins.
- Missing suggestions indicate an unavailable native helper. Rebuild with `make native` in the same checkout. Restart the server if the build directory predates the helper.
- If Hex reports a BEAM opcode incompatibility, build Hex from a reviewed compatible source tag with your installed OTP, or install a matching archive. The verification record includes the toolchain used here.
- The test-only LazyHTML dependency may need a C++17 compiler, CMake and Git when its prebuilt binary is unavailable. An installed toolchain and network access are required for a fresh build.
- If the runtime is stale after switching OTP versions, use a new checkout and a compatible Hex/Rebar setup. The repository intentionally excludes executable dependencies, built binaries and database files.

## Continue development

Follow [AGENTS.md](AGENTS.md) and the [register](docs/SLICES.md). The next cards are **10, identity and live revocation**, and **11, downstream outage**. The local UI is intentionally a shared desk until that work is done. The included CI workflow requires a Git host that supports GitHub Actions and access to public dependencies.

## Contact

Questions about the project: dev@scriptkittyos.com. Security problems: see [SECURITY.md](SECURITY.md).

## Licence

Apache License 2.0. See [LICENSE](LICENSE), [NOTICE](NOTICE) and [where the code comes from](PROVENANCE.md).
