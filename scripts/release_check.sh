#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0
#
# Builds the release, starts it, and checks that it is only reachable the way we
# promise: https on loopback, nothing else. Stops only the process it started.
# Needs the database from `make setup` to be up. Still a lab for made-up data.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$here"
export SC_LAB_DIR="${SC_LAB_DIR:-$here/.lab}"
port="${SC_PORT:-4010}"
rel="$here/_build/prod/rel/service_continuity"
log="${RELEASE_LOG:-$(mktemp)}"
pid=""

fail() { printf 'release_check: FAIL %s\n' "$*" >&2; exit 1; }
pass() { printf 'release_check: ok   %s\n' "$*"; }

# Stop only the process we started. Distribution is off, so the release's own
# "stop" command cannot reach it; a plain TERM to our pid does.
stop() {
  if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || true; fi
}
trap stop EXIT

[ -f "$SC_LAB_DIR/ca.pem" ] || fail "no lab certificates; run make setup first"
# No absolute build paths in the compiled code, so the build repeats exactly.
export ERL_COMPILER_OPTIONS="${ERL_COMPILER_OPTIONS:-deterministic}"
MIX_ENV=prod mix release --overwrite >/dev/null
pass "release builds"
[ ! -e "$rel/releases/COOKIE" ] || fail "the release stores a cookie"
pass "no stored cookie"
grep -q '^export ERL_CRASH_DUMP_BYTES=0$' "$rel/releases/0.1.0/env.sh" || fail "crash dumps are not switched off"
pass "no crash dumps"

# Run in the foreground in the background of this script, so $! is the real pid.
SC_PORT="$port" "$rel/bin/service_continuity" start >"$log" 2>&1 &
pid=$!

for _ in $(seq 1 60); do
  curl -sS --max-time 2 --cacert "$SC_LAB_DIR/ca.pem" -o /dev/null "https://localhost:$port/" 2>/dev/null && break
  kill -0 "$pid" 2>/dev/null || { cat "$log" >&2; fail "release exited early"; }
  sleep 1
done

body="$(curl -sS --max-time 5 --cacert "$SC_LAB_DIR/ca.pem" "https://localhost:$port/")" || fail "no page over https"
case "$body" in *"Appointment desk"*) pass "page served over https, certificate checked against the lab CA" ;; *) fail "page text missing" ;; esac

# The same address without our CA must be refused, so the check above is real.
if curl -sS --max-time 5 -o /dev/null "https://localhost:$port/" 2>/dev/null; then
  fail "https accepted without the lab CA"
fi
pass "https without the lab CA is refused"

if out="$(curl -sS --max-time 5 "http://127.0.0.1:$port/" 2>&1)" && case "$out" in *"<html"*) true ;; *) false ;; esac; then
  fail "plain http gave a page"
fi
pass "plain http gives no page"

# The release script starts the beam as a child; look at every process in the tree.
tree="$pid"
for _ in 1 2 3; do
  kids="$(pgrep -P "$(echo "$tree" | tr ' ' ',')" 2>/dev/null | tr '\n' ' ' || true)"
  tree="$tree $kids"
done
listeners="$(ss -H -ltnp 2>/dev/null | grep -E "pid=($(echo "$tree" | xargs | tr ' ' '|'))," || true)"
[ -n "$listeners" ] || fail "found no listener for the release (cannot check)"
bad="$(printf '%s\n' "$listeners" | awk '{print $4}' | grep -v '^127\.0\.0\.1:' || true)"
[ -z "$bad" ] || fail "non-loopback listener: $bad"
n="$(printf '%s\n' "$listeners" | wc -l)"
[ "$n" -eq 1 ] || fail "expected exactly one listener (the page), found $n: $listeners"
printf '%s\n' "$listeners" | grep -q "127.0.0.1:$port " || fail "listener is not on the page port"
pass "one listener only, on 127.0.0.1:$port; no Erlang distribution port"

echo "release_check: all checks passed"
