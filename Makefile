# SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
# SPDX-License-Identifier: Apache-2.0
SHELL := /bin/bash
.DEFAULT_GOAL := help
.PHONY: help tools setup lab db native test check selftest demo restart measure browser video narration stop release repeat
help:
	@echo "make tools | setup | demo | check | selftest | restart | measure | browser | video | narration | release | repeat | stop"
tools:
	scripts/install_build_tools.sh
setup: lab db native
	mix deps.get --check-locked
	mix compile --warnings-as-errors
lab:
	scripts/lab_setup.sh
# The container copies the lab files when it starts. If .lab was renewed or
# moved, that copy is stale, so recreate the container (never the volume).
db:
	docker compose up -d --wait db
	lab="$${SC_LAB_DIR:-.lab}"; for f in db.crt postgres.pw sc_north.pw; do \
	  docker compose exec -T db cat /run/sc/$$f | cmp -s - "$$lab/$$f" || stale=1; done; \
	  if [ -n "$$stale" ]; then docker compose up -d --wait --force-recreate db; fi
	docker compose exec -T -u postgres db psql -X -d postgres -f /sql/bootstrap.sql
native:
	mkdir -p priv/bin
	rustc --edition=2021 -D warnings -O $(RUSTFLAGS) native/capacity.rs -o priv/bin/capacity
demo: native
	mix phx.server
test: native
	rustc --edition=2021 --test -D warnings native/capacity.rs -o priv/bin/capacity_test
	priv/bin/capacity_test
	MIX_ENV=test mix test --warnings-as-errors --cover
# Every quality check, one line each. Needs the database from `make db`.
check:
	scripts/check.sh
# Proves each check rejects a known-bad input.
selftest:
	scripts/checks/selftest.sh
restart: native
	MIX_ENV=test mix run scripts/lab.exs commit
	MIX_ENV=test mix run scripts/lab.exs recover
measure: native
	MIX_ENV=test mix run scripts/lab.exs measure
browser:
	python3 scripts/browser_smoke.py
video:
	python3 scripts/demo_video.py
# Spoken narration clips for the video. Needs the piper-tts package and a Piper voice.
#   PIPER_VOICE    path to the voice .onnx file (its .onnx.json sits next to it)
#   NARRATION_DIR  folder for the clips and durations.json (default artifacts/narration)
# Then record with NARRATION_DIR set, and join with: python3 scripts/narrate_video.py mux <video_dir> <voices_dir>
narration:
	python3 scripts/narrate_video.py voices $${NARRATION_DIR:-artifacts/narration}
stop:
	docker compose stop db
release: native
	scripts/release_check.sh
# Builds the release twice from clean copies and compares every file.
repeat:
	scripts/repeat_build.sh
