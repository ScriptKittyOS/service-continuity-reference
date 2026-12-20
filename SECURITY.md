# Security policy

Service Continuity Reference is a local lab with made-up data. It is not meant to be reachable from a network or to
hold real records. Security reports are still welcome, because others may copy this code.

## Report a problem privately

Write to **security@scriptkittyos.com**. Please do not open a public issue first. Include:

- what an attacker could do,
- the steps or a test that shows it,
- the commit you used.

You get a first answer within 14 days. We agree on a date to publish with you, and credit you in the release notes
unless you prefer otherwise.

## Supported versions

There is no public release yet. Until there is one, only the newest commit on `main` gets fixes.

## Known limits

[ARCHITECTURE.md](docs/ARCHITECTURE.md) and [ASSURANCE.md](docs/ASSURANCE.md) list what the lab does and does not protect against. [BADGE.md](docs/BADGE.md) answers the OpenSSF Best Practices criteria. Today there is one shared
operator and no sign-in. The links to the page and to the database are encrypted, and passwords are made at setup.
