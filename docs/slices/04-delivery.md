# 04 · Demand-driven local delivery

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Deliver queued work to a synthetic inbox independently of the original web request.

## Implementation

- Use a GenStage producer that sends poll permits under demand and a consumer that writes at most eight local effects per permit.
- Keep the permanent queue in PostgreSQL. Use an event ID as the unique local effect key.

## Acceptance

- With worker absent, reserve successfully. Start the worker and verify eventual inbox entry.
- Run concurrent drainers and verify bounded batch size and no duplicate effects.

## Stop

- Polling accumulates unbounded in-memory work, a duplicate is visible, or a failed worker reverses a committed booking.

## Evidence

- Record delivery test results and qualify all delivery guarantees as local only.
