# 03 · Two live clients

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Show the same durable schedule in independent browsers.

## Implementation

- Keep UI state in DeskLive, booking rules in Scheduling and summaries in Reporting.
- Broadcast change notices after commit and poll for missed events.
- Retain a last-key replay action for the current connected view.

## Acceptance

- Reserve, replay, reload and cancel across two clients. Confirm a stale or invented UI key fails.
- Check both phone-width and desktop layouts, visible connection status and button labels.

## Stop

- UI claims a write succeeded before commit, a stale schedule permits edits while known offline, or private records enter the summary query.

## Evidence

- Run desk_live_test.exs and browser_smoke.py. Capture any browser exceptions.
