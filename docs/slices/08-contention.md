# 08 · Contention measurements

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Collect raw, repeatable outcome counts with a narrowly defined workload.

## Implementation

- Run a fixed series of ten waves each at 1, 8 and 32 contenders. Time the context function per call and each whole wave.
- Check active count, cancel and measure delayed inbox drain. Preserve all samples, including cold-start effects.

## Acceptance

- 410 attempts, 30 created, 380 expected conflicts, 60 inbox deliveries. Each wave independently asserts one winner.
- JSON contains source fingerprint, environment fields, outcomes and durations.

## Stop

- Unexpected errors, omitted samples, or any speed claim based solely on this test.

## Evidence

- Attach the generated JSON and describe which parts of the system the timer excludes.
