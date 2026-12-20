# 00 · Reproducible lab

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Run a synthetic-only desk without production secrets or compiled artifacts in source.

## Implementation

- Pin Mix dependencies with mix.lock. Keep the Rust helper dependency-free.
- Create the two databases in priv/repo/bootstrap.sql, with numbered migrations, loopback ports and a distinct deployment identity.
- Provide Compose and a plain psql route.

## Acceptance

- Bootstrap twice on a blank dedicated PostgreSQL 18 cluster. Confirm the version row is written once.
- Compile with warnings treated as errors. Confirm test and web environments use different databases.

## Stop

- Any non-loopback dependency at runtime, production mode or admin database credential in application config.

## Evidence

- Record the tested toolchain, migration count and each untested installer path.
