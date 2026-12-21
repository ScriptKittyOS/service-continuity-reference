# Security case

This page says what the lab promises about security, who it protects against, and why we believe the promises hold. It covers the lab as it is: made-up data, one machine, one shared operator. It is our own argument, not an outside review.

## What you can and cannot expect

You can expect:

1. The page and the database answer on this machine only. The page speaks HTTPS only, the database TLS 1.3 only.
2. The application connects only to a database that shows the lab's own certificate.
3. No password or key is in the source, the logs or the release.
4. One desk cannot read or change another desk's bookings, even if the application has a fault in its own checks.
5. A window is never booked twice, and a booking is never stored without its event.

You cannot expect:

- Sign-in. Anyone who can open the page is the operator. Card 10 adds it.
- Protection from someone who already controls your user account, the administrator account or Docker on the machine.
- Protection from overload. Card 14 measures that.
- A record that an administrator cannot alter.

## Who we defend against

| Attacker | In scope | Main answer |
|---|---|---|
| Another machine on the network | Yes | Nothing listens outside this machine |
| A web page open in the same browser | Yes | Origin check, request tokens, strict headers, strict cookie |
| Wrong or hostile input to the page | Yes | Fixed lists in the code, rules again in the database |
| A stolen password of one database role | Partly | Each role can do one job only |
| A program that poses as the database | Yes | Certificate and name check |
| A bad package or build tool | Partly | Fixed versions, checksums, advisory checks |
| Another user on the same machine | Partly | `.lab/` is readable by you only. The page itself is open to every local user |
| Someone with your account, root or Docker | No | - |

## Where trust changes

| Boundary | What crosses it | Check |
|---|---|---|
| Browser to page | Clicks with a service, a slot and a ticket | HTTPS, origin, token, fixed lists |
| Page to database | SQL from four roles | TLS 1.3, certificate, password, role rights, row rules |
| Page to Rust helper | Two bytes out, one byte back | Fixed size, time limit, answer is only a hint |
| Internet to build | Packages, images, tools | Versions fixed by checksum, digest or commit |

The Rust helper runs as the same user. The boundary protects against a crash, not against hostile code.

## Design rules

| Rule | How it is applied |
|---|---|
| Keep it small | One application, one Makefile, four database roles, one helper file |
| Safe when something fails | Start-up stops if a secret or certificate is missing. It also stops on an Erlang release with a known certificate flaw |
| Check every time | Row rules in PostgreSQL run for every statement |
| Least rights | No application role owns a table. The delivery role sees event numbers only |
| No secret design | Everything but the files in `.lab/` is public |
| Separate duties | Booking, delivery and counting use different logins. The database administrator cannot log in over the network |
| Easy to use safely | `make setup` is the only way in, and it is the safe way |
| Accept known input only | Services, slots and ticket form are fixed lists |

## Common weaknesses and the answer to each

| Weakness | Answer | Shown by |
|---|---|---|
| SQL injection | Ecto sends values apart from the SQL text | Code review, Sobelow |
| Script injection | Templates escape text. The browser may only load the page's own files | test/secure_defaults_test.exs |
| Request forgery | Token, origin check, strict cookie | test/secure_defaults_test.exs |
| Missing access check | Row rules and role rights in the database | test/permissions_test.exs |
| Secrets in source | Secret scan of files and history, with a rule for plain passwords | `make check`, `make selftest` |
| Weak encryption | TLS 1.3 only. Plain connections are refused | test/secure_defaults_test.exs |
| Double booking under load | A unique index in the database | test/scheduling_property_test.exs, `make measure` |
| Memory errors | Elixir and safe Rust. The helper forbids `unsafe` | Compiler |
| Known flaws in packages | OSV and Hex checks, daily in the hosted run | `make check` |
| Changed build inputs | Fixed versions with checksums | scripts/checks/pins.py |

## What these checks do not show

- OSV and Hex know published problems in packages. They do not cover the Erlang runtime, Elixir or the database image. Those are followed by hand.
- The Erlang version is an exception with a known open flaw. CVE-2026-133565 has no fix in any OTP 28 release. It needs a packet size setting of 4294967293 or more, and this application does not set one.
- Coverage counts lines, not branches.
- No outside person has reviewed this page or the code. Card 15 is for that review. The project's own review is in [SECURITY_REVIEW.md](SECURITY_REVIEW.md).
- The certificate authority is made by the same script that uses it. It protects one lab on one machine and proves nothing to anyone else.
- The whole `.lab/` folder is visible to the administrator inside the database container while it starts. The database itself runs as another user and cannot read the page's key there.

## Keeping this page true

A change that adds a listener, a role, a secret, a package or an outside connection also changes this page. The pull request template asks about it.
