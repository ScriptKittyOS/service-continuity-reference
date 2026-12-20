# Decision log

| ID | Decision | Reason | Re-open when |
|---|---|---|---|
| D01 | One Mix application with explicit contexts | Show runtime ownership without introducing network boundaries that obscure attribution. | A service needs an independent trust domain, failure budget or release cadence. |
| D02 | PostgreSQL owns reservations | A per-process check cannot cover concurrent app instances, restarts or direct SQL. | Write throughput or geography changes the consistency model. |
| D03 | Append event via trigger | A raw permitted insert must also create a pending notification, including on process death. | Event schemas need versioning or new workflows. Preserve atomicity. |
| D04 | GenStage demand controls local polling | Keep demand visible and testable. No broker, fan-out or batching adapter required. | Consider Broadway for partitioning and acknowledgments against a real broker or batch source. |
| D05 | Native helper has a non-authoritative role | Exercise Port lifecycle and crash recovery without making availability dependent on native code. | Compare this trivial calculation against an Elixir implementation before retaining Rust beyond the fault demo. |
| D06 | Two distinct database logins for synthetic desks | Test cross-desk restrictions independently of an application filter. | Add trusted membership and separate secrets before more desks or real identity. |
| D07 | Exclude proprietary systems and AI | Attribute outcomes to specific framework, database and design choices. | Freeze the baseline and run a separate instrumented integration experiment. |
| D08 | Single simulated day and closed service list | Eliminate personal data, time zones, entitlement policy and accidental external actions. | Add a separate date-aware slice with clock and daylight saving tests after the admission controls. |
| D09 | Cards 10 and 11 run side by side. Cards 12 and 13 need both, and 14 needs 12 and 13 | Identity and an outside system that is down do not depend on each other. Losing a machine or the database is only meaningful once both exist. | A card turns out to need the result of another. |
| D10 | Refuse to start below Erlang/OTP 28.5.0.8, or 29.1.2 on the 29 line | Older releases accept a certificate from something that is not a certificate authority (CVE-2026-42789), and the database link relies on that check. | A newer advisory affects a function this project uses. |
| D11 | Encrypted links and generated passwords from the first setup | People copy examples. A plain-text default would be copied too. | A wider deployment needs certificates from a managed authority. |
| D12 | The release listens on the local machine only, and no setting changes that | There is no sign-in yet. | Card 10 is verified and a written exception names the deployment. |
