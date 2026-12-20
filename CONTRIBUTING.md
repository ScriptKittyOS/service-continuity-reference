# Contributing

Thank you for helping. This is a local lab with made-up data. Read [PLAN.md](PLAN.md) and [AGENTS.md](AGENTS.md) first. They define scope and working rules. This file only covers how to get a change in.

## Propose a change

1. Open an issue that says what you want to change and why. Use a template. Wait for a maintainer to agree on the scope before you write much code.
2. Work on a branch of your own fork or clone. Take one card from [the register](docs/SLICES.md) per branch, for example `slice/10-revocation`.
3. Open a pull request against `main`. Fill in the pull request template.
4. Security problems do not go in an issue. See [SECURITY.md](SECURITY.md).

## Sign off every commit

We use the [Developer Certificate of Origin](https://developercertificate.org/), version 1.1. By signing off, you state that you wrote the change or have the right to submit it under the project licence (Apache-2.0).

Add the sign-off with `git commit -s`. It adds a line like this:

```
Signed-off-by: Your Name <you@example.org>
```

Use a name you are known by. A pull request with unsigned commits will not be merged.

## Clean room

Write new work for this repository, or name its public source and licence in the change. Do not paste code from a private or employer project. See [PROVENANCE.md](PROVENANCE.md).

## Tests

- New behaviour comes with an automated test.
- Every bug fix comes with a test that reproduces the bug.
- Show the test failing before the change and passing after it. Say how in the pull request.
- Do not weaken or delete a test to make a change pass. If a check fails, report it.
- New failure boundaries need a negative test and a recovery test (see [AGENTS.md](AGENTS.md)).

## Run the checks

Setup steps are in the [README](README.md). Then, from the repository root:

| Command | What it does |
|---|---|
| `make setup` | Create the lab's passwords and certificates, start the database, build the native helper, fetch locked dependencies |
| `make check` | Every check in one command: format, warnings, lint, security lint, known advisories, secret scan, licence lines, fixed build inputs, Rust, and all tests with coverage |
| `make selftest` | Run the checks against known-bad input to show they can fail |
| `make restart` | Two runtime launches with a pending event across the restart |
| `make measure` | 30 contention waves, raw JSON in `artifacts/` |

Run one of these at a time against the same lab database. Coding rules are in [docs/STANDARDS.md](docs/STANDARDS.md).

## What a reviewer looks for

- The change stays inside one card, or says why it does not.
- A test that failed first and now passes.
- The checks above pass, and the pull request lists what was run.
- No real personal data, credentials, cloud accounts, AI services or proprietary components.
- Source files carry the two SPDX lines used in the existing files.
- Plain code and short comments that say why.
- Docs and the register are updated. A card is marked verified only with a linked result in [docs/VERIFICATION.md](docs/VERIFICATION.md).

## Commit messages

Use [Conventional Commits](https://www.conventionalcommits.org/): `type(scope): short subject`, for example `fix(delivery): stop retry after final failure`. Common types are `feat`, `fix`, `docs`, `test`, `refactor`, `build`, `chore`. Mark a breaking change with `!`.
