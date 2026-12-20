#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0
#
# Proves that a renewed .lab really reaches the running database: set up, move
# .lab aside, set up again, `make db`, then the NEW password works over verified
# TLS and the OLD password and the OLD CA are refused. The old folder is kept
# next to the new one (named .lab.old.<time>) so nothing is deleted.
# Needs docker compose and psql. Made-up data only.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$here"
export SC_LAB_DIR="${SC_LAB_DIR:-$here/.lab}"
port="${SC_PGPORT:-55488}"

fail() { printf 'lab_renew_check: FAIL %s\n' "$*" >&2; exit 1; }
pass() { printf 'lab_renew_check: ok   %s\n' "$*"; }

# login <ca dir> <password dir>: password goes by environment, never by argument.
login() {
  PGPASSWORD="$(cat "$2/sc_north.pw")" psql -X -tA \
    "host=localhost port=$port dbname=continuity_dev user=sc_north sslmode=verify-full sslrootcert=$1/ca.pem" \
    -c 'SELECT 1' 2>&1
}

scripts/lab_setup.sh >/dev/null
make -s db >/dev/null
[ "$(login "$SC_LAB_DIR" "$SC_LAB_DIR")" = "1" ] || fail "baseline login failed"
pass "baseline: login works with the current lab"

old="$SC_LAB_DIR.old.$(date +%s)"
mv "$SC_LAB_DIR" "$old"
scripts/lab_setup.sh >/dev/null
cmp -s "$old/sc_north.pw" "$SC_LAB_DIR/sc_north.pw" && fail "new lab has the same password"
make -s db >/dev/null

[ "$(login "$SC_LAB_DIR" "$SC_LAB_DIR")" = "1" ] || fail "new password and new CA do not work after renewal"
pass "new password over verified TLS works"

out="$(login "$SC_LAB_DIR" "$old" || true)"
case "$out" in *"password authentication failed"*) pass "old password is refused" ;; *) fail "old password not refused: $out" ;; esac

out="$(login "$old" "$SC_LAB_DIR" || true)"
case "$out" in *"certificate verify failed"*) pass "old CA no longer trusts the server" ;; *) fail "old CA not refused: $out" ;; esac
echo "lab_renew_check: all checks passed (old lab kept at $old)"
