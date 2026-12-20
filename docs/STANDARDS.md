# Standards

Rules for code and for review. [CONTRIBUTING.md](../CONTRIBUTING.md) covers the process. [AGENTS.md](../AGENTS.md) covers structure.

## Everywhere

- `make check` enforces the format and lint rules below.
- Every source file starts with the two SPDX lines used in existing files.
- Plain code. Short comments that say why, not what.
- No real personal data, secrets or cloud credentials.

## Elixir

- Format with the official formatter: `mix format --check-formatted` must pass.
- Compile with `--warnings-as-errors`.
- Credo in strict mode and Sobelow, the Phoenix security lint, must report nothing.
- Business writes go through Scheduling, delivery through Delivery and summary reads through Reporting. Views never call the repo.
- Use database constraints and short transactions for business state.

## Rust

- Format with `rustfmt`.
- Lint with Clippy and treat warnings as errors.
- Unsafe code is forbidden. Keep `#![forbid(unsafe_code)]` in each file.
- The native helper stays non-authoritative: the lab must work when it is gone.

## SQL

- Migrations and bootstrap scripts can be run twice without harm where practical.
- Constraints belong in the database, not only in the app.
- App logins get the least rights that work. Never grant elevated rights to them.

## Python

- Python 3.10 or newer, standard library first.
- Scripts are for checks and smoke tests only, never for the running service.
- A script exits non-zero when a check fails.

## Shell

- Start scripts with `set -eu` (and `pipefail` where the shell supports it). Quote variables.
- Do not delete or reset shared storage. Name the target explicitly.

## Review

A reviewer checks:

- The change fits one card or explains why not.
- A test exists, failed first, and passes now.
- `make check` passes, plus any scenario command the card names. Results are quoted, not summarised.
- No check was weakened.
- Licence lines, sign-off and provenance are in order.

Who may approve: a maintainer, who is not the author of the change. A maintainer's own changes have no second approver today, because there is only one maintainer. The requirement for independent review is therefore **not yet met**. Until then, a maintainer's own change is marked as self-reviewed in the pull request, and a card is not called independently reviewed.
