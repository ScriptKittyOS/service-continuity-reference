# 13 · Database interruption and recovery

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Make the difference between a restart, a restore and primary failover measurable.

## Implementation

- Start with an isolated database snapshot and a known ledger. Add fault scenarios only in disposable infrastructure.
- Test a stopped database, ambiguous commit and a read-only standby. Recheck authorization after reconnect and never report uncertain results as failure or success.
- Add a rehearsed restore, then fenced promotion with one writer and an explicit replication policy. Record recovery point and time objectives before running.

## Acceptance

- With storage unavailable, show a clearly stale or unavailable screen and no false successful commits.
- Reconcile both sides of an interrupted commit by key. Compare pre-fault accepted UUIDs and event/inbox sets after restore and failover.
- Prove old writer isolation before accepting a new writer.

## Stop

- Any possible split brain, lost acknowledged transaction under a zero-loss claim or restore into a shared DB. Stop writes, preserve snapshots and report the failure.

## Evidence

- Include backup verification, recovery timeline, lost-key list, observed RPO/RTO and operator steps.
