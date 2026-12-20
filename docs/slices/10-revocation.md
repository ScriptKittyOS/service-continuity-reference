# 10 · Identity and live revocation

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Replace the single shared operator assumption inside the lab using synthetic principals. Test revocation through an existing socket.

## Implementation

- First add test/revocation_test.exs with two operators in one desk, a different desk and a revoked session.
- Add an Identity context with a server-side session, expiry and membership revision. Bind the desk to a trusted principal, never a form parameter.
- Re-check authorization inside the write transaction under a lock shared with revocation. Treat socket disconnect as cleanup.
- Invalidate active clients, clear stale rows on loss of access, and deny unreadable policy state. Use a local test identity adapter. Leave external IdP integration out.

## Acceptance

- Replay old cookies and queued events after revocation. Zero post-revocation commits for the revoked principal, including with PubSub disabled.
- Exercise simultaneous revoke and commit with controlled interleavings. Explain the ordering rule.
- Record time to clear visible data independently from time to reject mutations.

## Stop

- Any cross-desk read, reliance on UI hiding, acceptance after revocation commit or anonymous fallback. Return to local single-desk mode until fixed.

## Evidence

- Attach per-principal operation matrix, transaction ordering proof, disconnect timings, and identity boundary diagram.
