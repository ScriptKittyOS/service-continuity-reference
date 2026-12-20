#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0
# Run every quality check once and print one line per check.
# usage: scripts/check.sh            (from anywhere; run `make db` first, the tests need it)
# Light checks run side by side. The mix checks run one after another, because
# they share _build. Exit 0 only if every check ran and passed.
set -u
cd "$(dirname "$0")/.."

OUT=$(mktemp -d)
trap '[ -n "${CHECK_KEEP:-}" ] || rm -r "$OUT"' EXIT

# Every check the summary must contain. A name with no result counts as failed.
NAMES="licences pins plan secrets advisories rust-build rust-fmt rust-clippy rust-test
format compile credo sobelow hex-audit test"

# run <name> <command...>: run it, keep its output, its exit code and its time.
run() {
  local name=$1 start=$EPOCHREALTIME rc
  shift
  "$@" >"$OUT/$name.log" 2>&1
  rc=$?
  echo "$rc" >"$OUT/$name.rc"
  awk -v a="$start" -v b="$EPOCHREALTIME" 'BEGIN { printf "%.1f", b - a }' >"$OUT/$name.time"
}

rust_clippy() {
  mkdir -p "$OUT/clippy"
  clippy-driver --edition 2021 -D warnings -W clippy::pedantic --crate-type bin \
    --emit=metadata --out-dir "$OUT/clippy" native/capacity.rs &&
    clippy-driver --edition 2021 --test -D warnings -W clippy::pedantic \
      --emit=metadata --out-dir "$OUT/clippy" native/capacity.rs
}

rust_test() {
  rustc --edition=2021 --test -D warnings native/capacity.rs -o "$OUT/capacity_test" &&
    "$OUT/capacity_test"
}

rust_build() {
  mkdir -p priv/bin &&
    rustc --edition=2021 -D warnings -O native/capacity.rs -o priv/bin/capacity
}

# The mix checks, in an order that never builds the same folder twice at once.
mix_chain() {
  run format mix format --check-formatted
  run compile mix compile --warnings-as-errors
  run credo mix credo --strict
  run sobelow mix sobelow
  run hex-audit mix hex.audit
  # The tests need the helper program that rust-build makes.
  while [ ! -e "$OUT/rust-build.rc" ]; do sleep 0.2; done
  MIX_ENV=test run test mix test --warnings-as-errors --cover
}

echo "check: running ${NAMES//$'\n'/ }"
run licences python3 scripts/checks/licences.py . &
run pins python3 scripts/checks/pins.py . &
run plan python3 scripts/check_plan.py &
run secrets scripts/checks/secrets.sh &
run advisories python3 scripts/checks/advisories.py mix.lock &
run rust-build rust_build &
run rust-fmt rustfmt --edition 2021 --check native/capacity.rs &
run rust-clippy rust_clippy &
run rust-test rust_test &
mix_chain &
wait

failed=0
for name in $NAMES; do
  if [ ! -e "$OUT/$name.rc" ]; then
    printf '%-12s MISSING (no result)\n' "$name"
    failed=1
  elif [ "$(cat "$OUT/$name.rc")" -eq 0 ]; then
    printf '%-12s pass  %6ss\n' "$name" "$(cat "$OUT/$name.time")"
  else
    printf '%-12s FAIL  %6ss  (exit %s)\n' "$name" "$(cat "$OUT/$name.time")" "$(cat "$OUT/$name.rc")"
    failed=1
  fi
done

for name in $NAMES; do
  if [ -e "$OUT/$name.rc" ] && [ "$(cat "$OUT/$name.rc")" -ne 0 ]; then
    echo
    echo "---- $name output ----"
    cat "$OUT/$name.log"
  fi
done

[ "$failed" -eq 0 ] && echo "check: all passed" || echo "check: FAILED"
exit "$failed"
