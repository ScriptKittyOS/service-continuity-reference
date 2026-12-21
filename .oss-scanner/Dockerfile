# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0
#
# Build recipe for the OSS Scanner. Every input is fixed: the base image by
# digest, Rust by version, Hex and rebar3 by checksum (scripts/install_build_tools.sh),
# PostgreSQL by version and by the repository key's fingerprint.
#
# What it does, in order: installs the tools, builds the project in test and
# prod, builds the Rust helper and the release, starts a local PostgreSQL 18
# with the lab's TLS settings, and runs the tests. A failing test does not fail
# the build. Everything is fetched here, because the scan runs offline.
#
# After the build, in the offline container, run:
#   sc-db start && make test
#
# hexpm/elixir 1.20.5, Erlang/OTP 28.5.0.10, Debian bookworm (the .tool-versions pins).
FROM hexpm/elixir:1.20.5-erlang-28.5.0.10-debian-bookworm-20261218@sha256:5734ac11a1bc3493a681d23e6f0615c8b370e87ecc07e6507c042b27c62afdcd

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    RUSTUP_HOME=/usr/local/rustup \
    CARGO_HOME=/usr/local/cargo \
    PATH=/usr/local/cargo/bin:/usr/lib/postgresql/18/bin:$PATH

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl gnupg build-essential git openssl python3 procps iproute2 \
    && rm -rf /var/lib/apt/lists/*

# PostgreSQL 18 from the official PGDG repository. The key is accepted only if
# its fingerprint is the one published by postgresql.org. No cluster is made
# at install; the helper below makes one.
RUN set -eux; \
    curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc -o /tmp/pgdg.asc; \
    fpr="$(gpg --show-keys --with-colons /tmp/pgdg.asc | awk -F: '/^fpr/{print $10; exit}')"; \
    [ "$fpr" = "B97B0AFCAA1A47F044F244A07FCC7D46ACCC4CF8" ] || { echo "PGDG key fingerprint mismatch: $fpr" >&2; exit 1; }; \
    gpg --dearmor -o /usr/share/keyrings/pgdg.gpg /tmp/pgdg.asc; \
    rm /tmp/pgdg.asc; \
    echo "deb [signed-by=/usr/share/keyrings/pgdg.gpg] https://apt.postgresql.org/pub/repos/apt bookworm-pgdg main" > /etc/apt/sources.list.d/pgdg.list; \
    mkdir -p /etc/postgresql-common; \
    echo "create_main_cluster = false" > /etc/postgresql-common/createcluster.conf; \
    apt-get update; \
    apt-get install -y --no-install-recommends -o Dpkg::Options::=--force-confold \
      postgresql-18=18.7-1.pgdg12+5 postgresql-client-18=18.7-1.pgdg12+5; \
    rm -rf /var/lib/apt/lists/*

# Rust at the exact version in rust-toolchain.toml, through rustup. The
# installer is a fixed release, checked against its published SHA-256.
RUN set -eux; \
    case "$(uname -m)" in \
      x86_64)  triple=x86_64-unknown-linux-gnu;  sum=dd881cd289f588cae10e098b675fe77e2dc66cba7246a2ef2381f33a0f363c13 ;; \
      aarch64) triple=aarch64-unknown-linux-gnu; sum=62688ed6e38d7331725d3d7d6029811188350be85d74f07f6edf22929a8a9125 ;; \
      *) echo "unsupported architecture" >&2; exit 1 ;; \
    esac; \
    curl -fsSL "https://static.rust-lang.org/rustup/archive/1.29.4/$triple/rustup-init" -o /tmp/rustup-init; \
    echo "$sum  /tmp/rustup-init" | sha256sum -c -; \
    chmod +x /tmp/rustup-init; \
    /tmp/rustup-init -y --no-modify-path --profile minimal --default-toolchain 1.100.1 -c clippy -c rustfmt; \
    rm /tmp/rustup-init; \
    rustc --version | grep -q '^rustc 1\.100\.1 '

# The scanner contract: the checkout lives inside the image, at /src.
COPY . /src
WORKDIR /src

# The toolchain in the image must be the one the repository pins.
RUN set -eux; \
    grep -q "^erlang 28.5.0.10$" .tool-versions; \
    grep -q "^elixir 1.20.5-otp-28$" .tool-versions; \
    [ "$(erl -noshell -eval 'io:put_chars(erlang:system_info(otp_release)), halt().')" = 28 ]; \
    elixir --version | grep -q "Elixir 1.20.5"; \
    python3 scripts/checks/pins.py . || echo "WARNING: pin check reported problems"

# Hex 2.8.0 and rebar3 3.28.0, each checked against a SHA-512 in the script.
RUN scripts/install_build_tools.sh

# The lab's throwaway passwords and certificates (made-up data). config/runtime.exs
# needs them to compile and to start.
RUN scripts/lab_setup.sh

# Dependencies exactly as locked, then both build environments, the Rust helper
# and the release.
RUN set -eux; \
    mix deps.get --check-locked; \
    MIX_ENV=test mix compile --warnings-as-errors; \
    MIX_ENV=prod mix compile --warnings-as-errors; \
    make native; \
    MIX_ENV=prod mix release --overwrite

# A login shell (bash -l) resets PATH on Debian, so keep Rust and PostgreSQL on it.
RUN printf '%s\n' 'export PATH=/usr/local/cargo/bin:/usr/lib/postgresql/18/bin:$PATH' > /etc/profile.d/sc-path.sh

# A small helper to run the lab's PostgreSQL inside the container, with the
# same settings as compose.yaml and "Without Docker" in README.md: port 55488 on
# 127.0.0.1, TLS 1.3 only, scram-sha-256, only the four app roles over the
# network. "sc-db start" is safe to run again. It needs no network.
RUN cat > /usr/local/bin/sc-db <<'HELPER'
#!/bin/bash
set -euo pipefail
src=/src
pg=/usr/lib/postgresql/18/bin
data=/var/lib/sc-pg
lab=/srv/lab
as_pg() { runuser -u postgres -- "$@"; }

case "${1:-}" in
stop)
  as_pg "$pg/pg_ctl" -D "$data" -m fast -w stop || true
  exit 0
  ;;
start) ;;
*) echo "usage: sc-db start|stop" >&2; exit 2 ;;
esac

# Renews the lab files only if they are near expiry; keeps the passwords.
(cd "$src" && scripts/lab_setup.sh)

# Copy what the database needs to a folder only postgres can read.
rm -rf "$lab"
install -d -m 700 -o postgres -g postgres "$lab"
for f in db.crt db.key postgres.pw sc_north.pw sc_south.pw sc_delivery.pw sc_counts.pw; do
  install -m 600 -o postgres -g postgres "$src/.lab/$f" "$lab/$f"
done
cat > "$lab/pg_hba.conf" <<'HBA'
local all postgres peer
hostssl continuity_dev,continuity_test sc_north,sc_south,sc_delivery,sc_counts 127.0.0.1/32 scram-sha-256
host all all 0.0.0.0/0 reject
host all all ::/0 reject
HBA
chown postgres:postgres "$lab/pg_hba.conf"
chmod 600 "$lab/pg_hba.conf"

if [ ! -s "$data/PG_VERSION" ]; then
  install -d -m 700 -o postgres -g postgres "$data"
  as_pg "$pg/initdb" -D "$data" -U postgres --auth-local=peer --auth-host=reject >/dev/null
fi
install -d -m 755 -o postgres -g postgres /var/run/postgresql

if ! as_pg "$pg/pg_ctl" -D "$data" status >/dev/null 2>&1; then
  as_pg "$pg/pg_ctl" -D "$data" -w -l "$data/server.log" start -o "\
    -c listen_addresses=127.0.0.1 -c port=55488 \
    -c unix_socket_directories=/var/run/postgresql \
    -c ssl=on -c ssl_cert_file=$lab/db.crt -c ssl_key_file=$lab/db.key \
    -c ssl_min_protocol_version=TLSv1.3 -c password_encryption=scram-sha-256 \
    -c hba_file=$lab/pg_hba.conf" >/dev/null
fi

# Roles and the two lab databases; passwords come from the files in $lab.
as_pg env SC_SECRETS="$lab" "$pg/psql" -X -q -h /var/run/postgresql -p 55488 -d postgres \
  -f "$src/priv/repo/bootstrap.sql" >/dev/null
echo "sc-db: PostgreSQL 18 is up on 127.0.0.1:55488"
HELPER
RUN chmod 755 /usr/local/bin/sc-db

# Run the tests so you know the image works. A failure here never fails the
# build, and the database is stopped again either way.
RUN (sc-db start && make test) || echo "WARNING: make test reported failures"; sc-db stop || true
