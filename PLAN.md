# Service Continuity Reference · delivery plan

**Decision to test** · Can a small agency team keep a synthetic appointment desk usable during partial failures, preserve the integrity of bookings, and explain what happened using ordinary open-source tools? Use the results to decide whether a comparative pilot is justified. No proprietary components, government data, identity records, live payments or external messaging.

## Demonstration contract

Use a fictional service center with fixed synthetic ticket numbers. Pick a program, reserve one appointment window, cancel it, inspect the resulting events and observe asynchronous confirmations in a local simulated inbox. Repeat a request after losing its response. Concurrent users must never reserve the same active program/window. A failed delivery must leave the booking intact. Only the owning desk can read its rows. A summary connection may see counts only. Faults are injected from a local test or shell, never through an unauthenticated web control.

**Scope choice** · One Phoenix application and a single PostgreSQL primary first. Keep scheduling, delivery, reporting and the native boundary separate. Prefer plain functions, database constraints and short transactions for business state. Use processes where there is a lifecycle or a queue. No process per permanent record. No attempt to emulate a complete agency or benchmark an unlabeled incumbent.

## Order of work

| Phase | Slices | Decision at the exit |
|---|---|---|
| Foundation | 00–02 | Can a new checkout reproduce the database, isolated roles and booking contract? |
| Vertical slice | 03–06 | Can two tabs see consistent state, process local confirmations and isolate a native failure? |
| Evidence | 07–09 | Can a reviewer reproduce the invariants and collect timings without privileged application access? |
| Wider PoC | 10–14 | Can the same contract survive revocation, real dependency outages, process loss and multi-node operation? |
| Decision | 15–17 | Does the comparison justify an agency sandbox, further work or stopping? |

Read [the slice register](docs/SLICES.md) in order. Each card gives dependencies, allowed work, acceptance checks and stop conditions. The register is the sole status ledger. Publish only claims backed by the [verification record](docs/VERIFICATION.md). An implemented slice may still have open evidence gates.

## Rules for every contributor

1. Pick the earliest ready card. Read its dependencies, [architecture](docs/ARCHITECTURE.md) and [experiment protocol](docs/EXPERIMENTS.md). Document any proposed scope change before editing.
2. Write one failing test or record the baseline behavior. Keep changes inside that boundary, add negative and failure tests, then run the fast checks and the affected integration scenarios.
3. Record commands, revision, machine, runtime, database version, seed, sample size, exclusions and actual results. Preserve failures. Update the register and link evidence before marking a card verified.
4. Stop on duplicate active bookings, inconsistent commits, leaked cross-desk rows, counterfeit actor identity, unbounded retry loops or silent loss of an acknowledged write. A fast run with a correctness violation is a failed run.
5. Never add production endpoints, real users, AI, credentials, payment providers, classified data or proprietary products to this baseline. Fork an integration experiment separately so the control stays useful.

## Review gates

- **Local walkthrough** requires the documented quick start and reproducible fault checks. Label untested environments.
- **Comparative trial** requires independent load generation, two equivalent implementations, repeated runs and a signed-off workload definition. No performance superiority claims from a single implementation.
- **Agency sandbox** requires security review, accessibility review, supply-chain review, a restore drill, agreed authorization scope and an accountable operator. This repository grants no authorization to operate.

If work resumes after a gap, start with the first unverified slice, inspect current evidence and rerun the invariant suite. Keep the default branch demonstrable at all times.
