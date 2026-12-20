# 01 · Database boundaries

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Constrain what an authenticated database principal can do independently of web filters.

## Implementation

- Enable RLS for bookings, events and inbox. Use the login name as the desk.
- Give the worker only event numbers. Expose aggregate results via a view. Keep migration owner credentials outside the app.

## Acceptance

- Run permissions_test.exs against real roles. Prove unfiltered cross-desk reads and updates fail or return no rows.
- Verify summary reads work while base records, writes and role switching fail.

## Stop

- Any app login can become an owner, cross desks, forge history, or change a booking through the reporting role.

## Evidence

- Record grants and denial tests. State that all repos share a trust domain.
