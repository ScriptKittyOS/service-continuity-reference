# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). There is no public release yet.

If a release fixes a vulnerability that has a CVE, the notes for that release name the CVE.

## [Unreleased]

### Added
- Licence lines, a security policy and contact addresses.
- Every build input has a fixed version: Erlang, Elixir, Rust, the database image and the hosted actions. A check fails when one does not.
- The application refuses to start on an Erlang release with a known certificate flaw (CVE-2026-42789).
- A list of all parts (CycloneDX), made by `scripts/sbom.py`, and a daily check for known advisories.
- `make check` runs every check. `make selftest` shows that each one can fail.
- Property tests for booking, cancelling and retrying, and a test coverage floor of 90 percent.
- A release build that runs on the local machine only.
- Contribution guide, code of conduct, governance, roadmap and standards.

### Changed
- Rewrote the README as a front page: what the lab shows, its status, security and who does what. Setup is unchanged.
- Renamed the project to Service Continuity Reference. Database roles, databases and environment variables changed with it.
- Licensed as Apache-2.0.
- Retook the two screenshots under the new name.
- The page is served over HTTPS only. The database accepts encrypted connections only, and the application checks its certificate.
- Passwords and certificates are made at setup. None is in the source any more. Run `make setup` again on an existing checkout.
- Stricter browser security headers on every answer.

### Fixed
- Formatting of `mix.exs` after the rename.

## [0.1.0] - 2026-12-19, imported prototype

First commit. The prototype was written for this purpose and imported unchanged. See [PROVENANCE.md](PROVENANCE.md).
