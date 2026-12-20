# 11 · Downstream outage and retries

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Test delivery when a separate synthetic destination becomes unavailable or accepts a message and loses its reply.

## Implementation

- Add a behaviour with a fake destination on loopback and its own durable inbox. Keep the original local sink as the control.
- Add leases, bounded retry with jitter, expiry, failure categories, quarantine and reconciliation. Persist attempt number and next eligible time.
- Commit the lease before external I/O. Use a stable event key, support repeated calls and reject stale leases.
- Instrument queue age, high-water mark and worker counts. Define a disk limit and explicit admission policy before generating backlog.

## Acceptance

- Disconnect the sink for 60 seconds and record whether bookings continue.
- Inject acknowledgment loss and mid-lease worker death. Show at-least-once attempts and one simulated downstream effect per key.
- Prove poison messages terminate, lag drains and cancellations cannot appear before corresponding reservations.

## Stop

- Any unbounded retry, silent event loss, external call holding a DB transaction or claim of exactly-once remote delivery. Disable the adapter and retain the outbox.

## Evidence

- Save time series of accepted inputs, queue depth, retry count, terminal failures and reconciled outcomes.
