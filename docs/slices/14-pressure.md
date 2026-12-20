# 14 · Independent load and saturation

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Establish where the service ceases to be usable under genuine client demand.

## Implementation

- Build an external client using a shared test contract and a fixed synthetic random seed. Instrument Phoenix, DB pool wait, release memory, scheduler utilization, mailbox depth and notification lag.
- Capture actual requests, errors and timeouts. Test quiet, ramp, burst, slow downstream and soak periods with explicit ceilings.
- Add load shedding at ingress, coalesce UI refreshes, and compare bounded queues to the current polling design. Evaluate Broadway only if a real streaming adapter or batching need warrants it.

## Acceptance

- Publish arrival and completion rates, concurrency, p50/p95/p99, rejected attempts, reconnect time and recovery to baseline.
- Repeat each profile five or more times in randomized order with fresh fixtures and identical resource quotas.
- Preserve correctness checks during overload.

## Stop

- Out-of-memory, unbounded queue growth, generator saturation, uncontrolled costs, correctness failure or traffic leaving loopback/private test network.

## Evidence

- Save raw traces, load generator version, conditions, seeds, capacity limits and failed runs alongside summary.
