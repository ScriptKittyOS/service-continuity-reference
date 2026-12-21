#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0
# Prove the checks can fail. Each check is run on a known-bad input and must
# reject it for the right reason (its output must say so), and must accept a
# good input. Nothing here changes the repository: bad inputs are made in a
# temporary folder or read from test/bad_examples.
# usage: scripts/checks/selftest.sh        (needs docker and the network)
# Exit 0 only if every case behaved as expected.
set -u
cd "$(dirname "$0")/../.."
ROOT=$PWD
OUT=$(mktemp -d)
trap '[ -n "${CHECK_KEEP:-}" ] || rm -r "$OUT"' EXIT

# case_ <name> <pass|fail> <pattern> <command...>
# pass: the command must exit 0. fail: it must exit non-zero AND its output
# must match the pattern, so a crash for some other reason does not count.
case_() {
  local name=$1 want=$2 pattern=$3 rc verdict=ok why=""
  shift 3
  "$@" >"$OUT/$name.log" 2>&1
  rc=$?
  if [ "$want" = pass ] && [ "$rc" -ne 0 ]; then
    verdict=WRONG
    why="expected exit 0, got $rc"
  elif [ "$want" = fail ]; then
    if [ "$rc" -eq 0 ]; then
      verdict=WRONG
      why="bad input was accepted"
    elif ! grep -Eq -- "$pattern" "$OUT/$name.log"; then
      verdict=WRONG
      why="rejected, but output lacks /$pattern/"
    fi
  fi
  printf '%s|%s|%s|%s\n' "$name" "$verdict" "rc=$rc" "$why" >"$OUT/$name.res"
}

# A tiny git repository holding the given files, for the checks that read git.
mkrepo() { # mkrepo <dir>
  mkdir -p "$1" && git -C "$1" init -q . &&
    git -C "$1" add -A &&
    git -C "$1" -c commit.gpgsign=false -c user.name=selftest -c user.email=selftest@example.invalid \
      commit -q --allow-empty -m "selftest"
}

SPDX1="SPDX-FileCopyrightText: 2026 Selftest"
SPDX2="SPDX-License-Identifier: Apache-2.0"

# ---- licences
L=$OUT/lic
mkdir -p "$L/good" "$L/nolines" "$L/wrongid" "$L/empty"
printf '# %s\n# %s\nx = 1\n' "$SPDX1" "$SPDX2" >"$L/good/a.exs"
printf 'x = 1\n' >"$L/nolines/a.exs"
printf '# %s\n# SPDX-License-Identifier: MIT\nx = 1\n' "$SPDX1" >"$L/wrongid/a.exs"
printf 'notes\n' >"$L/empty/README.md"
for d in good nolines wrongid empty; do mkrepo "$L/$d"; done
case_ licences-good pass "" python3 scripts/checks/licences.py "$L/good" &
case_ licences-missing fail "a.exs: missing SPDX" python3 scripts/checks/licences.py "$L/nolines" &
case_ licences-wrong-id fail "not Apache-2.0" python3 scripts/checks/licences.py "$L/wrongid" &
case_ licences-zero-files fail "zero source files" python3 scripts/checks/licences.py "$L/empty" &

# ---- advisories, against a local stand-in for the database
PORT=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
python3 scripts/checks/osv_stub.py "$PORT" &
STUB=$!
trap 'kill $STUB 2>/dev/null; [ -n "${CHECK_KEEP:-}" ] || rm -r "$OUT"' EXIT
sleep 0.5
printf '%%{\n  "jason": {:hex, :jason, "1.4.4", "x", [:mix], [], "hexpm", "y"},\n}\n' >"$OUT/clean.lock"
printf '%%{\n}\n' >"$OUT/zero.lock"
printf 'not a lock\n' >"$OUT/junk.lock"
export OSV_URL="http://127.0.0.1:$PORT/"
case_ advisories-bad fail "plug 1.3.0 STUB-0001" python3 scripts/checks/advisories.py test/bad_examples/advisories/mix.lock
grep -q "plug 1.3.0 STUB-0002" "$OUT/advisories-bad.log" ||
  printf 'advisories-bad|WRONG|rc=0|second page of advisories was not read\n' >"$OUT/advisories-bad.res"
case_ advisories-good pass "" python3 scripts/checks/advisories.py "$OUT/clean.lock"
case_ advisories-zero fail "zero Hex packages" python3 scripts/checks/advisories.py "$OUT/zero.lock"
case_ advisories-junk fail "not understood" python3 scripts/checks/advisories.py "$OUT/junk.lock"
case_ advisories-missing fail "cannot read lock" python3 scripts/checks/advisories.py "$OUT/none.lock"
kill $STUB 2>/dev/null
case_ advisories-no-answer fail "no answer from" python3 scripts/checks/advisories.py "$OUT/clean.lock"
unset OSV_URL

# ---- secrets (the bad files are made here, so the real scan never sees them)
S=$OUT/sec
mkdir -p "$S/bad" "$S/good"
printf 'config :a, password: "hunter2x"\n' >"$S/bad/config.exs"
printf 'services:\n  db:\n    environment:\n      POSTGRES_PASSWORD: hunter2x\n' >"$S/bad/compose.yaml"
printf "CREATE ROLE a LOGIN PASSWORD 'hunter2x';\n" >"$S/bad/roles.sql"
printf 'config :a, password: System.get_env("DB_PASS")\n' >"$S/good/config.exs"
printf 'services:\n  db:\n    environment:\n      POSTGRES_PASSWORD: ${DB_PASS}\n      POSTGRES_PASSWORD_FILE: /run/secrets/pg\n' >"$S/good/compose.yaml"
printf "CREATE ROLE a LOGIN PASSWORD :'pw';\n" >"$S/good/roles.sql"
mkrepo "$S/bad"
mkrepo "$S/good"
case_ secrets-good pass "" scripts/checks/secrets.sh "$S/good" &
case_ secrets-bad fail "password-literal" scripts/checks/secrets.sh "$S/bad" &
wait
# Each shape must be found on its own, not just one of the three.
for f in config.exs compose.yaml roles.sql; do
  grep -q "File: *\(/repo/\)\?$f" <(sed 's/\x1b\[[0-9;]*m//g' "$OUT/secrets-bad.log") ||
    printf 'secrets-bad|WRONG|rc=1|password in %s was not found\n' "$f" >"$OUT/secrets-bad-$f.res"
done

# ---- plan check, run on a copy of the plan files
P=$OUT/plan
mkdir -p "$P/good/scripts" "$P/bad/scripts"
for d in good bad; do
  cp -r docs "$P/$d/docs"
  cp scripts/check_plan.py "$P/$d/scripts/"
done
cp PLAN.md "$P/good/" 2>/dev/null
cp PLAN.md "$P/bad/" 2>/dev/null
# Slice 12 may not be ready while slices 10 and 11 are not verified.
sed -i 's/^| 12 | blocked |/| 12 | ready |/' "$P/bad/docs/SLICES.md"
case_ plan-good pass "" python3 "$P/good/scripts/check_plan.py"
case_ plan-bad fail "12: prerequisite missing" python3 "$P/bad/scripts/check_plan.py"

# ---- pins. Each case copies the real pinned files, changes ONE thing, and must
# be rejected with that exact message. PINS_BASE says where the files come from.
BASE=${PINS_BASE:-$ROOT}
PINS=${PINS_SCRIPT:-$ROOT/scripts/checks/pins.py}
pin_case() { # pin_case <name> <message pattern> <shell commands that make the change>
  local d=$OUT/pins/$1
  mkdir -p "$d"
  cp -r "$BASE/.github" "$BASE/compose.yaml" "$BASE/.tool-versions" \
    "$BASE/rust-toolchain.toml" "$BASE/mix.lock" "$d/"
  (cd "$d" && bash -c "$3") || { printf 'pins-%s|WRONG|rc=-|could not make the case\n' "$1" >"$OUT/pins-$1.res"; return; }
  case_ "pins-$1" fail "$2" python3 "$PINS" "$d"
}
HEXID='[0-9a-f]\{40\}'
WF=.github/workflows/check.yml
case_ pins-good pass "" python3 "$PINS" "$BASE"
pin_case tag 'check.yml:[0-9]+: uses is not a 40-hex commit id: actions/checkout@v4$' \
  "sed -i '0,/@$HEXID/s//@v4/' $WF"
pin_case short-id 'check.yml:[0-9]+: uses is not a 40-hex commit id: actions/checkout@3d3c42e$' \
  "sed -i '0,/@$HEXID/s//@3d3c42e/' $WF"
pin_case inline 'inline.yml:[0-9]+: uses is not a 40-hex commit id: actions/checkout@v1$' \
  "printf 'jobs:\n  a:\n    steps: [{uses: actions/checkout@v1}]\n' >.github/workflows/inline.yml"
pin_case composite 'actions/x/action.yml:[0-9]+: uses is not a 40-hex commit id: actions/checkout@v1$' \
  "mkdir -p .github/actions/x && printf 'runs:\n  using: composite\n  steps:\n    - uses: actions/checkout@v1\n' >.github/actions/x/action.yml"
pin_case docker-uses 'docker:// without @sha256 digest: docker://alpine:3$' \
  "printf 'jobs:\n  a:\n    steps:\n      - uses: docker://alpine:3\n' >.github/workflows/d.yml"
pin_case workflow-service 'svc.yml:[0-9]+: image has no @sha256 digest: postgres:18$' \
  "printf 'jobs:\n  a:\n    services:\n      db:\n        image: postgres:18\n' >.github/workflows/svc.yml"
pin_case second-compose 'compose.test.yaml:[0-9]+: image has no @sha256 digest: redis:7$' \
  "printf 'services:\n  c:\n    image: redis:7\n' >compose.test.yaml"
pin_case dockerfile 'Dockerfile:[0-9]+: image has no @sha256 digest: debian:12$' \
  "printf 'FROM debian:12\n' >Dockerfile"
pin_case tool-latest '.tool-versions:[0-9]+: not an exact version: erlang latest$' \
  "sed -i 's/^erlang .*/erlang latest/' .tool-versions"
pin_case tool-empty '.tool-versions:1: no version for erlang$' ": >.tool-versions"
pin_case rust-stable 'rust-toolchain.toml:[0-9]+: channel is not an exact version: stable$' \
  "sed -i 's/^channel = .*/channel = \"stable\"/' rust-toolchain.toml"
pin_case lock-git 'mix.lock:[0-9]+: entry is not a :hex package with inner and outer checksums$' \
  "sed -i '\$i\\  \"x\": {:git, \"https://example.invalid/x.git\", \"abc\", []},' mix.lock"
pin_case lock-garbage 'mix.lock:[0-9]+: entry is not a :hex package with inner and outer checksums$' \
  "sed -i '\$i\\  garbage line' mix.lock"
pin_case lock-empty 'mix.lock:1: no packages found' "printf '%%{\n}\n' >mix.lock"
pin_case tool-unpinned 'check.yml:[0-9]+: build tool fetched without --sha512: mix local.rebar --force$' \
  "sed -i 's/^\( *\)make tools$/\1mix local.rebar --force/' $WF"
pin_case tool-short-sum 'scripts/t.sh:2: build tool fetched without --sha512: mix archive.install https://x.invalid/hex.ez --sha512 abc --force$' \
  "mkdir -p scripts && printf '#!/bin/sh\nmix archive.install https://x.invalid/hex.ez --sha512 abc --force\n' >scripts/t.sh"
pin_case no-workflows 'workflows:1: no workflows found' "rm -r .github/workflows"
pin_case no-images ':1: no images found' "rm compose.yaml"

# ---- rust
R=$OUT/rust
mkdir -p "$R"
case_ rust-fmt-good pass "" rustfmt --edition 2021 --check native/capacity.rs
cp test/bad_examples/rust/unformatted.rs.txt "$R/unformatted.rs"
cp test/bad_examples/rust/pedantic.rs.txt "$R/pedantic.rs"
cp test/bad_examples/rust/failing_test.rs.txt "$R/failing_test.rs"
case_ rust-fmt-bad fail "Diff in" rustfmt --edition 2021 --check "$R/unformatted.rs"
case_ rust-clippy-bad fail "cast_possible_truncation|may truncate" \
  clippy-driver --edition 2021 -D warnings -W clippy::pedantic --emit=metadata --out-dir "$R" "$R/pedantic.rs"
rustc --edition=2021 --test "$R/failing_test.rs" -o "$R/failing_test" >/dev/null 2>&1
case_ rust-test-bad fail "test result: FAILED. 0 passed; 1 failed" "$R/failing_test"
# The same command line that check.sh uses to build the helper must refuse a warning.
printf 'fn main() {\n    let unused = 1;\n}\n' >"$R/warns.rs"
case_ rust-build-bad fail "unused variable: .unused." rustc --edition=2021 -D warnings -O "$R/warns.rs" -o "$R/warns"

# ---- mix checks, one after another.
M=$OUT/mix
mkdir -p "$M/lib" "$M/test"
printf 'defmodule Ugly do\ndef f( x ),do: x\nend\n' >"$M/ugly.ex"
printf 'defmodule Good do\n  @moduledoc false\n  def f(x), do: x\nend\n' >"$M/good.ex"
case_ format-good pass "" mix format --check-formatted "$M/good.ex"
case_ format-bad fail "mix format failed due to --check-formatted" mix format --check-formatted "$M/ugly.ex"

# A throwaway project with no dependencies, for the compile and coverage checks.
cat >"$M/mix.exs" <<'MIXEOF'
defmodule Tiny.MixProject do
  use Mix.Project
  def project, do: [app: :tiny, version: "0.1.0", test_coverage: [summary: [threshold: 90]]]
end
MIXEOF
printf 'defmodule Tiny do\n  def f(x) do\n    unused = 1\n    x\n  end\nend\n' >"$M/lib/tiny.ex"
printf 'ExUnit.start()\n' >"$M/test/test_helper.exs"
(cd "$M" && case_ compile-bad fail "variable .unused. is unused" mix compile --warnings-as-errors)
printf 'defmodule Tiny do\n  def f(x), do: x\n  def g(x), do: x + 1\n  def h(x), do: x + 2\nend\n' >"$M/lib/tiny.ex"
printf 'defmodule TinyTest do\n  use ExUnit.Case\n  test "f", do: assert(Tiny.f(1) == 1)\nend\n' >"$M/test/tiny_test.exs"
(cd "$M" && case_ coverage-bad fail "Coverage test failed, threshold not met" mix test --cover)

cp test/bad_examples/credo/bad.ex.txt "$M/credo_bad.ex"
case_ credo-bad fail "calls to .IO.inspect" mix credo --strict "$M/credo_bad.ex"
case_ credo-good pass "" mix credo --strict "$M/good.ex"

# Sobelow reads .sobelow-conf by itself, so these runs pass no options: the
# repository's own settings file decides what fails.
W=$M/web
mkdir -p "$W/lib/demo_web/controllers" "$W/lib/demo_web"
cp .sobelow-conf "$W/.sobelow-conf"
printf 'defmodule Demo.MixProject do\n  use Mix.Project\n  def project, do: [app: :demo, version: "0.1.0"]\nend\n' >"$W/mix.exs"
printf 'defmodule DemoWeb.Router do\n  use Phoenix.Router\n  get "/", DemoWeb.PageController, :index\nend\n' >"$W/lib/demo_web/router.ex"
cp test/bad_examples/sobelow/high_controller.ex.txt "$W/lib/demo_web/controllers/page_controller.ex"
case_ sobelow-high fail "RCE.CodeModule" mix sobelow --root "$W"
cp test/bad_examples/sobelow/low_controller.ex.txt "$W/lib/demo_web/controllers/page_controller.ex"
case_ sobelow-low fail "Traversal.FileModule" mix sobelow --root "$W"
cp test/bad_examples/sobelow/good_controller.ex.txt "$W/lib/demo_web/controllers/page_controller.ex"
case_ sobelow-good pass "" mix sobelow --root "$W"

# hex.audit asks the Hex servers, so this case needs the network. This version
# was withdrawn by its authors because of a security flaw.
A=$OUT/audit
mkdir -p "$A"
printf 'defmodule Audit.MixProject do\n  use Mix.Project\n  def project, do: [app: :audit, version: "0.1.0"]\nend\n' >"$A/mix.exs"
ZERO=$(printf '0%.0s' {1..64})
printf '%%{\n  "phoenix_html": {:hex, :phoenix_html, "3.0.0", "%s", [:mix], [], "hexpm", "%s"},\n}\n' "$ZERO" "$ZERO" >"$A/mix.lock"
(cd "$A" && case_ hex-audit-bad fail "phoenix_html +3.0.0" mix hex.audit)

# ---- report
failed=0
for f in "$OUT"/*.res; do
  IFS='|' read -r name verdict rc why <"$f"
  if [ "$verdict" = ok ]; then
    printf 'ok     %-24s %s\n' "$name" "$rc"
  else
    printf 'WRONG  %-24s %s %s\n' "$name" "$rc" "$why"
    echo "---- $name output ----"
    cat "$OUT/$name.log" 2>/dev/null | tail -20
    failed=1
  fi
done
[ "$failed" -eq 0 ] && echo "selftest: every check rejected its bad example and passed its good one" || echo "selftest: FAILED"
exit "$failed"
