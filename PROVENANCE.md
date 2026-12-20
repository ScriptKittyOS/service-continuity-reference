# Where this code comes from

This project is written to judge a set of open-source tools on their own. It is a clean room:
no code, design, text or idea comes from any other project of its authors.

## Sources

| Part | Source |
|---|---|
| Application, tests, scripts and documents | The "Civic Bench 0.1.0" prototype, written for this purpose and imported unchanged in the first commit |
| Names | Changed from "Civic Bench" to "Service Continuity Reference" after the import. Database roles, databases and environment variables changed with it |
| Libraries | Public packages from hex.pm, at the versions in `mix.lock` |
| Browser scripts | Served from the locked Phoenix and LiveView packages |
| Licence text | Apache License 2.0, unmodified |

`docs/provenance/prototype-0.1.0.sha256` lists the SHA-256 of every prototype file before the import.
The files in `docs/evidence/` are captured output of that prototype. They keep its old names and are never edited.

## Rule for contributors

Write new work for this repository, or name its public source and licence in the change.
Do not paste code from a private or employer project. If a file cannot be traced, it does not go in.
