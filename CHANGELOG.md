# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). There is no public release yet.

If a release fixes a vulnerability that has a CVE, the notes for that release name the CVE.

## [Unreleased]

### Added
- `.oss-scanner/`: the build, threat model and report guidelines for Anthropic's OSS Scanner. The image builds offline-ready and runs all tests with no network.
- Architecture and supervision diagrams in the README.
- A narrated showcase video, made from one measured run: `scripts/showcase.exs` runs the scenario and `scripts/showcase/` records and assembles it.
- `make narration` and `scripts/narrate_video.py` add spoken narration (Piper, LJ Speech voice, public domain) and bottom subtitles to the demonstration video.
- `make video` records a short demonstration of booking, refusal, cancellation, delivery and recovery.
- Licence lines, a security policy and contact addresses.
- Every build input has a fixed version: Erlang, Elixir, Rust, the database image and the hosted actions. A check fails when one does not.
- The application refuses to start on an Erlang release with a known certificate flaw (CVE-2026-42789).
- A list of all parts (CycloneDX), made by `scripts/sbom.py`, and a daily check for known advisories.
- `make check` runs every check. `make selftest` shows that each one can fail.
- Property tests for booking, cancelling and retrying, and a test coverage floor of 90 percent.
- A release build that runs on the local machine only.
- Contribution guide, code of conduct, governance, roadmap and standards.
- `make repeat` builds the release twice from clean copies and checks that every file is identical. It runs on every pull request.
- The OpenSSF Best Practices badge in the README. The passing badge was earned on 21 December 2026.
- A written security review of the whole code base, in `docs/SECURITY_REVIEW.md`.
- `make tools` installs Hex and rebar3 at fixed versions, each checked against a SHA-512. The pin check fails on a tool fetched without one.

### Changed
- Rewrote the README as a front page: what the lab shows, its status, security and who does what. Setup is unchanged.
- Renamed the project to Service Continuity Reference. Database roles, databases and environment variables changed with it.
- Licensed as Apache-2.0.
- Retook the two screenshots under the new name.
- The page is served over HTTPS only. The database accepts encrypted connections only, and the application checks its certificate.
- Passwords and certificates are made at setup. None is in the source any more. Run `make setup` again on an existing checkout.
- Stricter browser security headers on every answer.
- The release stores no cookie file. Distribution is off, and the start script makes a fresh cookie each time. The release is compiled with the `deterministic` option, so it holds no build paths.

### Fixed
- The live connection accepts only pages on `localhost` and `127.0.0.1`, not any address the browser asked for.
- The release writes no crash dump, which would hold the lab passwords.
- The database container makes its copies of the secrets private from the start.
- Setup names a folder left by an interrupted run and says it may hold the CA key.
- Formatting of `mix.exs` after the rename.
- Setup failed, without saying why, when the lab folder path was longer than about 255 characters. A test now covers it.

### Security
- `plug` moves from 1.20.6 to 1.21.0 in `mix.lock`, for CVE-2026-155471 (EEF-CVE-2026-155471, low): every local user could read uploaded files in Plug's temporary directory. This application parses only `urlencoded` bodies and takes no uploads.

## [0.1.0] - 2026-12-19, imported prototype

First commit. The prototype was written for this purpose and imported unchanged. See [PROVENANCE.md](PROVENANCE.md).
