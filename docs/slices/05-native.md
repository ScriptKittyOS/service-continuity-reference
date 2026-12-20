# 05 · Native helper boundary

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Exercise a real OS process outside the VM without delegating a booking decision.

## Implementation

- Implement a two-byte occupancy mask to one-byte adjacent-pair hint in native/capacity.rs.
- Maintain a single Port through Capacity. Time out and re-open after failure. Do not send ticket IDs or launch through a shell.

## Acceptance

- Check all 4096 masks against a simple reference.
- Kill the helper, reserve during its absence, then prove hints recover.

## Stop

- Scheduler waits indefinitely, incorrect availability becomes authoritative or port termination kills the VM.

## Evidence

- Capture rustc test output and the OS-process failure test.
