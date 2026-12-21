<!--
SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# Security review, December 2026

This is a review of the whole code base against the [security case](ASSURANCE.md). It was done by the project itself, not by an outside reviewer. The code was read with AI assistance, and every finding below was confirmed against the code, and where it applied against the library source, before it was accepted.

## What was read

All of `lib/`, `config/`, `rel/`, `mix.exs`, `native/capacity.rs`, `priv/repo/`, `compose.yaml`, the scripts in `scripts/` and the workflows in `.github/`. For each event the page accepts, the review asked what happens with unexpected types, sizes and values. For the database, it asked whether any role can reach another desk's rows or gain rights through functions, sequences, the search path or grants to PUBLIC.

## Result

No high or medium findings. The five promises in the security case hold. Five low findings were fixed in the same change as this page, and each fix has a test or a check that fails without it.

| # | Finding | Fix | Shown by |
|---|---|---|---|
| F1 | The live connection accepted any origin that matched the address the browser asked for (`check_origin: :conn`). A rebound name pointing at 127.0.0.1 would pass, behind a certificate warning. | Only pages on the host names `localhost` and `127.0.0.1` are accepted. The port is not part of the rule, so that the list stays literal and Sobelow can check it. Another local page on another port would also need the page's session token, which it cannot read. | `test/secure_defaults_test.exs`, "a live connection from a rebound name is refused" |
| F2 | The hosted run fetched rebar3 at whatever version hex.pm listed as latest, and Hex without a checksum of our own. | `make tools` installs Hex 2.8.0 and rebar3 3.28.0, each checked against a SHA-512 written in the repository. | `scripts/checks/pins.py`, with two self-test cases |
| F3 | A setup run killed at the wrong moment leaves the folder that holds the CA key. The next run refused it, but did not say what it was. | The refusal names the folder and says it may hold the CA key and should be deleted. | `test/secure_defaults_test.exs`, "a folder left by an interrupted run is refused" |
| F4 | The database container copied its passwords and key into place before making them private. | The copies are made private from the start (`umask 077`). | `compose.yaml` |
| F5 | A crash of the release would write a crash dump holding its settings, the passwords included. | The release writes no crash dump. | `scripts/release_check.sh`, "no crash dumps" |

## Kept as they are

- The `.lab` folder is found from the working folder unless `SC_LAB_DIR` is set. A release started in a folder controlled by another local user would read that user's files. Local users are only partly in scope; the release is started from the repository by its owner.
- The signing salts in the source are salts, not secrets. Safety rests on the 512-bit secret key made by `make setup`.
- The default database rights for PUBLIC (connect, temporary tables) stay. Only the four roles may connect, by the connection rules.
- Many open pages share one Rust helper. Under load the hint turns to "unavailable"; bookings are not affected. Overload is card 14.
- The helper process inherits the application's environment. It runs as the same user, as the security case already says.

## Next review

An outside review is card 15. A new review is due when a change adds a listener, a role, a secret, a package or an outside connection, and at least once a year.
