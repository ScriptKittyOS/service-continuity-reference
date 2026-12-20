# 15 · Security and accessibility review

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Identify blockers before inviting outside reviewers.

## Implementation

- Review threat model, role management, non-owner service separation, secrets, log retention, browser origin policy and data exposure including small counts.
- Check dependency locks, SBOM, advisory status, licenses, pinned image digests and build provenance. Use isolated identities per service and harden sidecar resource limits.
- Perform keyboard, screen reader, zoom, contrast and interrupted-input testing. Include manual recovery instructions and a documented disclosure channel.

## Acceptance

- No open untriaged high-severity findings. Every unresolved issue has an owner and a dated disposition.
- Demonstrate credential rotation, restoration, response to revoked operators and cleanup.
- Publish test coverage and remaining accessibility issues.

## Stop

- Any real user data, unreviewed externally reachable endpoint, privilege escalation or implied certification. Return to private lab only.

## Evidence

- Provide risk register, dependency manifest, accessibility findings, privacy review and independent reviewer notes.
