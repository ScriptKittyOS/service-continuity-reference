# 07 · Fresh runtime recovery

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Demonstrate persistence across two independent BEAM invocations.

## Implementation

- scripts/lab.exs commits an appointment to continuity_test with delivery disabled, records a synthetic ticket locally and calls System.halt.
- Recover the UUID in a fresh VM, replay and drain twice.

## Acceptance

- make restart must find the pending event and booking before replay. The first drain inserts one row and the second inserts zero.

## Stop

- Missing committed rows, a second booking on replay or a result that depends on surviving VM memory.

## Evidence

- Run transcript. This is an application halt with PostgreSQL still healthy.
