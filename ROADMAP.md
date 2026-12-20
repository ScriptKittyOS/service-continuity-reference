# Roadmap

This is the order of work and the limits of the project for the year from December 2026. It gives no dates for single cards. The [register](docs/SLICES.md) is the status record, and [PLAN.md](PLAN.md) holds the scope.

Cards 00 to 09 are verified (see [docs/VERIFICATION.md](docs/VERIFICATION.md)). Cards 10 and 11 are ready. The others wait for the cards they need.

## Will do, in this order

| Card | Work |
|---|---|
| 10 | Identity and live revocation, using synthetic principals |
| 11 | Downstream outage and retries |
| 12 | Node loss and reconnect |
| 13 | Database interruption and recovery |
| 14 | Independent load and saturation |
| 15 | Security and accessibility review |
| 16 | A matched reference implementation to compare against |
| 17 | A pilot decision and handover |

A card starts only when the cards it needs are verified. A failed invariant reopens earlier work.

Also wanted, not tied to a card: independent review, and significant contributions from more than one person (see [GOVERNANCE.md](GOVERNANCE.md)).

## Will not do

- Use real data, real people or identity records.
- Run in production. The release build serves made-up data on the local machine only.
- Depend on a cloud service. The lab runs on one machine. A public demonstration with made-up data may be hosted later. It needs its own written decision first (see D12 in [docs/DECISIONS.md](docs/DECISIONS.md)).
- Use AI or model calls.
- Add proprietary components, payment providers or external messaging.
- Claim that one implementation is faster than another from a single implementation.
- Grant any authorization to operate in an agency. That needs its own review and operator.
