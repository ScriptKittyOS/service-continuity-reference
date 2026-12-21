#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0
#
# Builds the release twice, each time from a new clean copy of the committed
# source, and compares every file of both results. Passes only if the two
# builds are identical, bit for bit.
#
# Both builds use the same folder path. The path is part of the build
# environment, like the tool versions: some dependencies keep their source path
# in compiled code (Elixir's quote location: :keep), so a build in another
# folder differs in those files. Everything else is compiled with the
# deterministic option and holds no build path.
#
# Uses the dependencies already in deps/ (fetched against mix.lock), so it needs
# no network. Uncommitted changes are not part of the build.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ -d "$here/deps" ] || { echo "repeat_build: run mix deps.get first" >&2; exit 1; }
export ERL_COMPILER_OPTIONS="${ERL_COMPILER_OPTIONS:-deterministic}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
src="$work/src"

sums() { (cd "$1" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum); }

for n in 1 2; do
  rm -rf "$src"
  git clone -q "$here" "$src"
  cp -R "$here/deps" "$src/deps"
  if ! (cd "$src" && make -s native && MIX_ENV=prod mix release --overwrite) >"$work/build$n.log" 2>&1; then
    cat "$work/build$n.log" >&2
    echo "repeat_build: FAIL, build $n did not finish" >&2
    exit 1
  fi
  { sums "$src/_build/prod/rel/service_continuity"
    sha256sum <"$src/priv/bin/capacity"; } >"$work/build$n.sums"
done

if diff "$work/build1.sums" "$work/build2.sums" >"$work/diff"; then
  echo "repeat_build: two builds identical, $(wc -l <"$work/build1.sums") files compared"
else
  echo "repeat_build: FAIL, these files differ between the two builds:" >&2
  grep '^<' "$work/diff" | awk '{print "  " $3}' >&2
  exit 1
fi
