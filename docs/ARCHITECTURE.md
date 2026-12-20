# Architecture and safety boundaries

## How a request travels

```text
Browser (HTTPS)     <->  Bandit / Phoenix / DeskLive
                             |         |         |
                       Scheduling   Reporting   Capacity -- Port -- Rust
                             |         |                   12-bit mask only
                      sc_north      sc_counts
                             |         |
                       PostgreSQL 18  -- aggregate view
                             |
                bookings -- trigger --> events ----> inbox
                                         ^            ^
                                         | sc_delivery|
                              Clock -> Consumer -> drain
```

The root OTP supervisor uses one-for-one. It supervises independent repo pools, PubSub, the Capacity GenServer, an isolated delivery supervisor, and the endpoint. The delivery supervisor restarts both GenStage endpoints together. In tests the second desk repo starts, and the automatic pipeline stays off unless started by a test. No public fault routes or external writes exist.

## Encapsulation contracts

| Owner | Public operations | Private state and invariant |
|---|---|---|
| Scheduling | reserve/3, cancel/1, active/1, recent/0, subscribe/0 | Owns booking SQL. One active slot per desk and service. No desk parameter. |
| Delivery | drain/0 | At most eight event IDs inserted per statement. One local inbox row per event ID. |
| Reporting | counts/0 | Two integers from one aggregate view. No individual rows. |
| Capacity | hint/1 | One Port, one in-flight response, transient restart state. No write authority. |
| DeskLive | render and handle browser events | Current selection, transient request key, cached schedule, last request. Never authoritative. |
| PostgreSQL | constraints, privileges, trigger and policies | Durable state and transactional invariants under concurrent callers. |

Only Scheduling accepts booking mutations from the UI. Context functions return small, explicit results. The optional helper cannot choose an appointment, and its answer never bypasses the unique index. The worker is never required on the synchronous reservation path. Multiple BEAM processes in a VM can invoke any public module. Module boundaries do not withstand malicious code execution in that VM.

## Commands and state

- `reserve(uuid, service, slot)` accepts documents, benefits or permits, and an integer from 0 through 11. Each service has 12 half-hour slots starting at 09:00 on a fictional day. A new UUID with an open slot yields `{:ok, :created}`. A committed key with identical arguments yields `{:ok, :replayed}`, including after cancellation. Changing its arguments yields `{:error, :key_conflict}`. A different key on an occupied slot yields `{:error, :taken}`. Rejected attempts do not consume keys.
- `cancel(uuid)` transitions an active row to cancelled. The second cancellation yields replayed. A nonexistent or invisible key yields missing. A different ticket may use the released slot. UUIDs address records, never establish who is authorized.
- PostgreSQL resolves insert conflicts. After ON CONFLICT DO NOTHING the next READ COMMITTED statement identifies a replay or conflict. A cancellation racing a conflict can free the slot immediately afterward. The caller refreshes and tries a new request. The UI only retains the last key during its connected session.
- AFTER INSERT/UPDATE triggers append reservation or cancellation events before commit. A trigger failure rolls back the statement. PubSub broadcasts only invalidations after context commit. Events survive lost invalidations. Views reconcile every four seconds. Timeline ordering uses sequence ID, which need not match global commit order.
- On each demand permit the worker finds missing inbox entries and inserts a bounded batch in one statement. A unique key absorbs overlapping attempts. Maximum nominal polling rate is two batches per second. The DB backlog is durable but can still grow indefinitely. The anti-join can get more expensive as history grows. GenStage bounds permits, not total traffic, storage or all mailboxes.
- Capacity sends two big-endian bytes encoding a 12-bit mask. Rust returns the first index with two consecutive openings or 255. The owner closes a stalled Port after 200 ms and schedules a new one after 1.5 seconds. Callers fall back to unavailable after 350 ms. A helper shares the host user and environment. Isolation here covers crashes, not hostile code.

## Data and access

| Login | Permitted | Denied in tests or by grant |
|---|---|---|
| sc_north / sc_south | Own rows under RLS, insert ticket, service and slot, update cancelled | Other desks, direct event creation, arbitrary state edits |
| sc_delivery | Read numeric event IDs, insert inbox event IDs | Ticket fields and booking records |
| sc_counts | Read the two aggregate values across both desks | Base tables, writes and switching to the booking role |
| postgres | Install and own schema in isolated cluster, over the local socket | Any network login. Excluded from application settings |

Owner-context reporting view deliberately reads across desks. An aggregate count can still reveal activity in a small population. Ticket identifiers and event sequence gaps may reveal patterns. No claim of anonymization, confidentiality from the owner or tamper evidence. The trigger uses schema-qualified targets and restricted search path. Migrations are append-only, versioned SQL. Add new migration files and explicit conditional includes in migrate.sql. Practice restore on a new database before changing durable state.

## Failure assumptions

Shared cluster, a shared host, a compromised VM, invalid admin policies, repeated crashes exceeding supervisor restart limits or a broken network can affect all services. No database failover is configured. The desk refresh reads independent snapshots so counts and events may temporarily differ. DB failures can block refresh until query or pool timeout. The inbox contains IDs only. External delivery would need its own reconciliation. Browser reconnection restores durable records and may reset UI selection. Every local visitor can cancel any North booking. Passwords and certificates are made at setup for one lab on one machine. The authority that signs the certificates loses its key during setup, so it cannot sign anything later. No externally accessible deployment, real-data pilots or security certification is supported.
