# 12 · Node loss and reconnect

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Run two app instances with a shared DB, independently supervised helpers, and a defined inter-node trust boundary.

## Implementation

- Use isolated local containers, fixed peer allowlist and protected distribution if used. Keep the default build single node.
- Add readiness, liveness and a local proxy that drains healthy nodes. Persist operation keys across reconnects without exposing other principals.
- Implement bounded reconnection jitter, reconciliation after missed broadcasts, and clock-independent duplicate checks.

## Acceptance

- Stop either instance with active clients. Clients reconnect and match the ledger, with zero lost acknowledged writes.
- Partition pubsub while DB stays reachable, force concurrent submissions, then heal. Confirm no conflicting active rows or cross-tenant visibility.
- Repeat with both native helpers unavailable.

## Stop

- Exposure of distribution ports outside the lab, reliance on node-local locks for uniqueness or stale authorization on failover. Drain back to one instance.

## Evidence

- Save process map, reconnection distribution, divergence interval, failure timeline and ledger diffs.
