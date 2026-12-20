# Delivery register

The [plan](../PLAN.md) defines scope. Each linked card is a separate, reviewable unit. A verified card covers only the checks on that card. The final decision stays open until a second operator reproduces the evidence.

## Delivery register

| ID | State | Needs | Work card | Evidence path |
|---|---|---|---|---|
| 00 | verified | - | [Reproducible lab](slices/00-bootstrap.md) | docs/VERIFICATION.md |
| 01 | verified | 00 | [Database boundaries](slices/01-roles.md) | docs/VERIFICATION.md |
| 02 | verified | 01 | [Atomic reservations](slices/02-booking.md) | docs/VERIFICATION.md |
| 03 | verified | 02 | [Two live clients](slices/03-desk.md) | docs/VERIFICATION.md |
| 04 | verified | 02 | [Demand-driven local delivery](slices/04-delivery.md) | docs/VERIFICATION.md |
| 05 | verified | 02 | [Native helper boundary](slices/05-native.md) | docs/VERIFICATION.md |
| 06 | verified | 03,04,05 | [Isolated worker recovery](slices/06-supervision.md) | docs/VERIFICATION.md |
| 07 | verified | 06 | [Fresh runtime recovery](slices/07-restart.md) | docs/VERIFICATION.md |
| 08 | verified | 07 | [Contention measurements](slices/08-contention.md) | docs/VERIFICATION.md |
| 09 | verified | 08 | [Local demonstration handoff](slices/09-handoff.md) | docs/VERIFICATION.md |
| 10 | ready | 09 | [Identity and live revocation](slices/10-revocation.md) | - |
| 11 | ready | 09 | [Downstream outage and retries](slices/11-outage.md) | - |
| 12 | blocked | 10,11 | [Node loss and reconnect](slices/12-nodes.md) | - |
| 13 | blocked | 10,11 | [Database interruption and recovery](slices/13-database.md) | - |
| 14 | blocked | 12,13 | [Independent load and saturation](slices/14-pressure.md) | - |
| 15 | blocked | 14 | [Security and accessibility review](slices/15-security.md) | - |
| 16 | blocked | 15 | [Matched reference implementation](slices/16-comparison.md) | - |
| 17 | blocked | 16 | [Pilot decision and handover](slices/17-handover.md) | - |

**States** · blocked → ready → active → review → verified. Move a card to ready only once every prerequisite is verified. A failed invariant reopens the relevant work and blocks its dependents. The checker validates structure, not scientific quality. Use one branch per card, for example `slice/10-revocation`. Append the corresponding numbered section to the evidence record when promoting a card.

**Next action** · Start the identity card with a failing two-session revocation test. Keep the actor identity distinct from the North/South database boundary. Preserve the original fixed-desk prototype as a control.
