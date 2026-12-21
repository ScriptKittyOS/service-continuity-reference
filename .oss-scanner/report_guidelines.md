<!--
SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# How we would like reports written

## Layout and length

- Plain text. Short sentences. Under one page.
- Use these headings, in this order: Summary, Severity, Reproduction, Impact, Suggested fix.
- One root cause per report. If two bugs share a cause, write one report.
- Start the title with the part that is wrong, for example "Scheduling: ..." or "DeskLive: ..." or "compose.yaml: ...".

## What every report should state

- The file and line, and the commit you looked at.
- Which of the five promises in `threat_model.md` is broken, or why the finding is outside them.
- The attacker's starting position: another machine, a web page in the same browser, a visitor of the page, or the holder of one database password. Nothing more than that.
- The severity, using the scale in `threat_model.md`, and one sentence why.
- A reproducer we can run. A failing test is best. Otherwise give exact commands for `scripts/lab_setup.sh`, `sc-db start` and `make test`, or a short `psql` or `curl` session. If you could not reproduce it, say so and rate it low.

## Style

- No tables. No long background. Do not repeat what `docs/ASSURANCE.md` already says.
- Say what you ran and what you saw. Do not say "might" when you tested it.
- Do not report anything the threat model lists as out of scope or to leave alone: no sign-in yet, local administrator or Docker access, the demo and showcase tooling, test code.
- No secrets in the report. Everything in this lab is made up, but do not paste the contents of `.lab/`.
- Be calm and exact. No alarm words.
