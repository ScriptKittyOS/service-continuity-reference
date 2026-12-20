#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0
# Scan a folder for secrets, both the files as they are now and every commit.
# usage: secrets.sh [path]      (default: the repository this script lives in)
# The scanner image is pinned by digest, has no network and sees the folder
# read-only. Findings are redacted. Exit 0 only if both scans ran and are clean.
set -u

IMAGE=ghcr.io/gitleaks/gitleaks@sha256:c00b6bd0aeb3071cbcb79009cb16a60dd9e0a7c60e2be9ab65d25e6bc8abbb7f
HERE=$(cd "$(dirname "$0")/../.." && pwd)
TARGET=$(cd "${1:-$HERE}" && pwd) || { echo "secrets: cannot open ${1:-}"; exit 1; }
# The rules always come from this repository, even when scanning another folder.
CONFIG="$HERE/.gitleaks.toml"
[ -r "$CONFIG" ] || { echo "secrets: missing $CONFIG"; exit 1; }

scan() { # scan <dir|git> <folder>
  docker run --rm --network none --read-only -u "$(id -u):$(id -g)" \
    -v "$2":/repo:ro -v "$CONFIG":/rules.toml:ro \
    -e GIT_CONFIG_COUNT=1 -e GIT_CONFIG_KEY_0=safe.directory -e GIT_CONFIG_VALUE_0=/repo \
    "$IMAGE" "$1" /repo --config /rules.toml --redact --no-banner \
    --ignore-gitleaks-allow --exit-code 1 -v
}

fail=0
if git -C "$TARGET" rev-parse --git-dir >/dev/null 2>&1; then
  # Scan only the files git tracks. Fetched dependencies and build output
  # are not ours and would drown the result.
  COPY=$(mktemp -d)
  trap 'rm -r "$COPY"' EXIT
  git -C "$TARGET" ls-files -z | tar -C "$TARGET" --null -T - -cf - | tar -C "$COPY" -xf -
  echo "== secrets: current files"
  scan dir "$COPY" || fail=1
  echo "== secrets: every commit"
  scan git "$TARGET" || fail=1
else
  echo "secrets: $TARGET is not a git repository, so nothing was scanned"
  fail=1
fi
[ "$fail" -eq 0 ] && echo "secrets: clean" || echo "secrets: FAILED"
exit "$fail"
