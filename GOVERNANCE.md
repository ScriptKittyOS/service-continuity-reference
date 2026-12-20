# Governance

This page says how the project is run today, not how we wish it were run.

## Current state

There are two maintainers. There is no steering group and no foundation.

| GitHub account | Roles | Repository rights |
|---|---|---|
| `HackTuah` | Maintainer, security contact, owner of releases | Administrator |
| `minitru` | Maintainer, reviewer | Maintain: merge, manage issues and pull requests, publish releases |

## Roles

| Role | Duties |
|---|---|
| Maintainer | Sets scope with [PLAN.md](PLAN.md) and the [register](docs/SLICES.md). Merges changes. Keeps the default branch demonstrable. Owns releases. |
| Reviewer | Reads pull requests against the list in [CONTRIBUTING.md](CONTRIBUTING.md). Says plainly what was and was not checked. |
| Contributor | Proposes changes, signs off commits, adds tests, and answers review comments. |
| Security contact | Reads mail sent to the address in [SECURITY.md](SECURITY.md), replies within 14 days and coordinates a fix and its disclosure. |

## How decisions are made

- Day-to-day changes are decided in the pull request. The maintainer merges when the checks pass and review is done.
- Changes to scope, invariants or the list of things the project will not do are written in [docs/DECISIONS.md](docs/DECISIONS.md) with a reason and a "re-open when" condition.
- Disagreement is settled in the open on the issue or pull request. The maintainer decides, and records the reason.
- A card is marked verified only with a linked result.

## Becoming a maintainer

Contributors who have had several changes merged, reviewed others' work well and followed the rules here may be invited by the existing maintainer. A new maintainer is added by a commit to this file. Access is given only after the person agrees to the code of conduct and the security process.

## Continuity of access

What is in place:

- Either maintainer can create and close issues, merge changes and publish a release, so work goes on if one of them is unavailable.

What is NOT in place yet:

- Only the administrator can change repository settings or its visibility.
- Only the first maintainer reads the project mail, security reports included.
- This page does not yet name anyone else who could recover access to the project mail or the signing keys.

The licence lets anyone fork and continue.
