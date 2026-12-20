# 02 · Atomic reservations

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Make concurrent edits and retries deterministic within one service and one simulated day.

## Implementation

- Use Scheduling.reserve/3 and cancel/1 with fixed program and slot ranges.
- Enforce unique active occupancy and idempotency in PostgreSQL. Emit events in the same transaction.
- Make cancelled tickets terminal and allow new identifiers to reuse the window.

## Acceptance

- Race at least 20 clients and require one winner. Race duplicate keys and cancellations.
- Reject a reused key with a changed body. Roll back a write and prove both tables unchanged.

## Stop

- Any orphan event, lost acknowledged reservation, double occupancy or replay that revives a cancellation.

## Evidence

- Run scheduling_test.exs and preserve failure counts.
