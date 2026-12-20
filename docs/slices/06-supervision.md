# 06 · Isolated worker recovery

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Show the expected restart radius under one local fault at a time.

## Implementation

- Isolate the delivery pair with one-for-all and keep other children under one-for-one.
- Stop the consumer with a pending event. Inspect process identities before and after.
- Check that the appointment stays booked and delivery resumes.

## Acceptance

- Fresh consumer PID and same desk repo PID. Exactly one recovered inbox row.
- Native loss leaves the scheduling path operational.

## Stop

- Unrelated work is lost or test requires a manual restart.

## Evidence

- Record test/resilience_test.exs and the scope of termination.
