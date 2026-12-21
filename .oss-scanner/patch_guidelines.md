<!--
SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# How we would like patches made

## Size and scope of a fix

- The smallest fix that removes the cause. No refactoring and no renaming.
- Fix the cause, not the symptom. If a rule is missing in the database, add it in the database (a new append-only migration in `priv/repo/`, listed in `migrate.sql`), not only in the Elixir code.
- Do not weaken a check, remove a test, or widen a database grant to make something pass.
- Do not add a dependency. If one is truly needed, say why, and keep `mix.lock` with both checksums.
- Do not add a listener, a role, a secret or an outside connection. If a fix needs one, say so in the description instead. `docs/ASSURANCE.md` must change with any of these.

## Code style

- Few comments. Only where the code is not obvious. Plain words, short sentences.
- Elixir: `mix format` clean and `mix credo --strict` clean. No new warnings (`--warnings-as-errors`).
- Rust: `rustfmt` and `clippy` clean. No `unsafe`.
- Every new file starts with the two SPDX lines used by the other files in that folder.
- Keep Sobelow clean. Do not add entries to `.sobelow-conf` or `.gitleaks.toml` to hide a finding.

## Tests

- Add one regression test that fails without the fix and passes with it.
- Put it in the nearest existing file under `test/`: `permissions_test.exs` for database rights, `secure_defaults_test.exs` for HTTP and TLS, `scheduling_test.exs` for booking rules.
- Run `make test` and show the summary line in the description. Coverage must stay at or above 90 percent.

## Branch and commit message

- Against `main`.
- Subject line: `component: what changed`, in the present tense. Example: `scheduling: refuse a slot number above 11`.
- Body: what was wrong, how the fix works, and how the test shows it. Keep it short.
