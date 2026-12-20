# OpenSSF Best Practices answers

This is how the project stands against the passing and silver criteria of the [OpenSSF Best Practices badge](https://www.bestpractices.dev/en/criteria). It is our own answer. No badge has been requested or earned. The aim is gold, which needs at least two maintainers.

**Not yet** means the criterion is not met today. **Maintainer** means only a person can answer.

## Passing

67 criteria: 47 met, 17 not yet, 3 do not apply.

| Criterion | Level | Answer | Where or why |
|---|---|---|---|
| description_good | MUST | Met | First lines of README.md. |
| interact | MUST | Not yet | README.md, CONTRIBUTING.md and SECURITY.md say how. The public address does not exist yet. |
| contribution | MUST | Met | CONTRIBUTING.md. |
| contribution_requirements | SHOULD | Met | CONTRIBUTING.md and docs/STANDARDS.md. |
| floss_license | MUST | Met | Apache-2.0. |
| floss_license_osi | SUGGESTED | Met | Apache-2.0 is approved by the Open Source Initiative. |
| license_location | MUST | Met | LICENSE in the top folder. |
| documentation_basics | MUST | Met | README.md, docs/DEMO.md, docs/ARCHITECTURE.md. |
| documentation_interface | MUST | Met | docs/ARCHITECTURE.md, "Commands and state". |
| sites_https | MUST | Not yet | Needs the public repository. |
| discussion | MUST | Not yet | Needs the public repository. Its issues and pull requests will serve. |
| english | SHOULD | Met | All documents are in English. |
| maintained | MUST | Met | CHANGELOG.md and ROADMAP.md show current work. |
| repo_public | MUST | Not yet | Needs the public repository. |
| repo_track | MUST | Met | git. |
| repo_interim | MUST | Not yet | Needs the public repository. Work between releases will be visible there. |
| repo_distributed | SUGGESTED | Met | git. |
| version_unique | MUST | Met | mix.exs holds the version. CHANGELOG.md lists each one. |
| version_semver | SUGGESTED | Met | CHANGELOG.md follows Semantic Versioning. |
| version_tags | SUGGESTED | Not yet | No release has been published yet. |
| release_notes | MUST | Not yet | No release has been published yet. CHANGELOG.md is ready for it. |
| release_notes_vulns | MUST | Not yet | No release has been published yet. |
| report_process | MUST | Met | CONTRIBUTING.md and the issue forms in .github/ISSUE_TEMPLATE. |
| report_tracker | SHOULD | Not yet | Needs the public repository. |
| report_responses | MUST | Not yet | No public reports exist to answer yet. |
| enhancement_responses | SHOULD | Not yet | No public requests exist to answer yet. |
| report_archive | MUST | Not yet | Needs the public repository. |
| vulnerability_report_process | MUST | Not yet | Written in SECURITY.md. Needs the public repository. |
| vulnerability_report_private | MUST | Met | SECURITY.md gives a private mail address. |
| vulnerability_report_response | MUST | Does not apply | No report has been received. |
| build | MUST | Met | `make setup` and `make release`. |
| build_common_tools | SUGGESTED | Met | GNU Make, Mix and rustc. |
| build_floss_tools | SHOULD | Met | Every build tool is open source. |
| test | MUST | Met | `make test` and `make check`, described in README.md. |
| test_invocation | SHOULD | Met | `mix test`. |
| test_most | SUGGESTED | Met | Line coverage is 91.85% with 66 tests on 2026-12-20. The tool counts lines, not branches. |
| test_continuous_integration | SUGGESTED | Not yet | .github/workflows/check.yml is written. It has never run on a public host. |
| test_policy | MUST | Met | CONTRIBUTING.md, "Tests". |
| tests_are_added | MUST | Met | test/secure_defaults_test.exs, test/scheduling_property_test.exs and the runtime floor tests came with the features they cover. |
| tests_documented_added | SUGGESTED | Met | CONTRIBUTING.md and the pull request template. |
| warnings | MUST | Met | Elixir and Rust warnings, Credo and Clippy. |
| warnings_fixed | MUST | Met | Any warning fails `make check`. |
| warnings_strict | SUGGESTED | Met | Warnings are errors, Credo is strict and Clippy is pedantic. |
| know_secure_design | MUST | Met | Confirmed by the maintainer, 2026-12-20. |
| know_common_errors | MUST | Met | Confirmed by the maintainer, 2026-12-20. |
| crypto_published | MUST | Met | TLS 1.3 and SCRAM-SHA-256. |
| crypto_call | SHOULD | Met | Erlang ssl and crypto, PostgreSQL and OpenSSL. No own cryptography. |
| crypto_floss | MUST | Met | All of these are open source. |
| crypto_keylength | MUST | Met | P-256 keys and random passwords of 256 bits. |
| crypto_working | MUST | Met | TLS 1.3 only, so no older cipher can be chosen. |
| crypto_weaknesses | SHOULD | Met | TLS 1.3 only. |
| crypto_pfs | SHOULD | Met | Every TLS 1.3 connection here uses a fresh key exchange. |
| crypto_password_storage | MUST | Does not apply | There are no user accounts yet. Card 10 adds sign-in. |
| crypto_random | MUST | Met | OpenSSL makes passwords and keys. Erlang crypto makes tickets. |
| delivery_mitm | MUST | Not yet | Needs the public repository. It will be served over HTTPS. |
| delivery_unsigned | MUST | Met | Hex and container downloads use HTTPS and are checked against checksums in this repository. |
| vulnerabilities_fixed_60_days | MUST | Met | On 2026-12-20, OSV and the Hex retirement list found nothing for the 30 locked packages. The Erlang version is above the floor in docs/DECISIONS.md, D10. The limits of these checks are in docs/ASSURANCE.md. |
| vulnerabilities_critical_fixed | SHOULD | Met | None known. |
| no_leaked_credentials | MUST | Not yet | The current files are clean. The history before publication holds old fixed lab passwords, so the public repository starts from one new commit, which is scanned first. |
| static_analysis | MUST | Met | Credo, Sobelow and Clippy in `make check`. |
| static_analysis_common_vulnerabilities | SUGGESTED | Met | Sobelow looks for common Phoenix security mistakes. |
| static_analysis_fixed | MUST | Met | Any finding fails `make check`. |
| static_analysis_often | SUGGESTED | Not yet | Runs in `make check` today. The hosted run on every push needs the public repository. |
| dynamic_analysis | SUGGESTED | Met | StreamData runs random sequences of actions against a model of the rules, with a real database. |
| dynamic_analysis_unsafe | SUGGESTED | Does not apply | No memory-unsafe code. The Rust helper forbids `unsafe`. |
| dynamic_analysis_enable_assertions | SUGGESTED | Met | The property tests compare every answer and the stored state after every step. |
| dynamic_analysis_fixed | MUST | Met | None found so far. |

## Silver

55 criteria: 39 met, 11 not yet, 5 do not apply.

| Criterion | Level | Answer | Where or why |
|---|---|---|---|
| achieve_passing | MUST | Not yet | See the first table. |
| contribution_requirements | MUST | Met | CONTRIBUTING.md and docs/STANDARDS.md. |
| dco | SHOULD | Met | CONTRIBUTING.md asks for a sign-off on every commit. |
| governance | MUST | Met | GOVERNANCE.md. |
| code_of_conduct | MUST | Met | CODE_OF_CONDUCT.md. |
| roles_responsibilities | MUST | Met | GOVERNANCE.md, "Roles". |
| access_continuity | MUST | Met | Two maintainers can each manage issues, merge and release. GOVERNANCE.md, "Continuity of access". |
| bus_factor | SHOULD | Not yet | Two maintainers, but only one has made significant contributions so far. |
| documentation_roadmap | MUST | Met | ROADMAP.md. |
| documentation_architecture | MUST | Met | docs/ARCHITECTURE.md. |
| documentation_security | MUST | Met | docs/ASSURANCE.md and SECURITY.md. |
| documentation_quick_start | MUST | Met | README.md. |
| documentation_current | MUST | Met | Documents change in the same commit as the code. The pull request template asks for it. |
| documentation_achievements | MUST | Not yet | No badge has been earned yet. |
| accessibility_best_practices | SHOULD | Not yet | The page uses labels and normal HTML controls. Nobody has reviewed it with assistive tools. Card 15 does that. |
| internationalization | SHOULD | Not yet | The page is in English only. |
| sites_password_security | MUST | Does not apply | The project sites will not store passwords of their own. |
| maintenance_or_update | MUST | Does not apply | No release exists to upgrade from. |
| report_tracker | MUST | Not yet | Needs the public repository. |
| vulnerability_report_credit | MUST | Does not apply | No report has been resolved. |
| vulnerability_response_process | MUST | Met | SECURITY.md and GOVERNANCE.md. |
| coding_standards | MUST | Met | docs/STANDARDS.md. |
| coding_standards_enforced | MUST | Met | `mix format`, Credo, rustfmt and Clippy in `make check`. |
| build_standard_variables | MUST | Met | `make native` passes RUSTFLAGS to rustc. |
| build_preserve_debug | SHOULD | Met | Nothing is stripped when RUSTFLAGS asks for debug information. |
| build_non_recursive | MUST | Met | One Makefile and one Mix project. |
| build_repeatable | MUST | Not yet | Not tested yet. |
| installation_common | MUST | Met | README.md, "Quick start" and "Remove it". |
| installation_standard_variables | MUST | Does not apply | The lab runs from its checkout. Nothing is installed elsewhere. |
| installation_development_quick | MUST | Met | `make setup`. |
| external_dependencies | MUST | Met | mix.lock, .tool-versions, rust-toolchain.toml, and a CycloneDX list from scripts/sbom.py. |
| dependency_monitoring | MUST | Met | `make check` asks the OSV database and the Hex retirement list. A daily hosted run is ready. |
| updateable_reused_components | MUST | Met | Packages come from Hex with a lock file. None are copied, except the two browser files that ship inside the Phoenix packages. |
| interfaces_current | SHOULD | Met | A deprecation warning fails the build. |
| automated_integration_testing | MUST | Not yet | The hosted workflow has never run on a public host. |
| regression_tests_added50 | MUST | Not yet | Not counted yet. |
| test_statement_coverage80 | MUST | Met | Line coverage is 91.85% with 66 tests on 2026-12-20. `make check` fails below 90%. |
| test_policy_mandated | MUST | Met | CONTRIBUTING.md, "Tests". |
| tests_documented_added | MUST | Met | CONTRIBUTING.md. |
| warnings_strict | MUST | Met | Warnings are errors, Credo is strict and Clippy is pedantic. |
| implement_secure_design | MUST | Met | docs/ASSURANCE.md, "Design rules". |
| crypto_weaknesses | MUST | Met | TLS 1.3 only. |
| crypto_algorithm_agility | SHOULD | Met | TLS 1.3 offers AES and ChaCha20 suites. The choice is in configuration. |
| crypto_credential_agility | MUST | Met | Passwords and keys are separate files in .lab/. `make setup` replaces them without a rebuild of the code. |
| crypto_used_network | SHOULD | Met | HTTPS only for the page and TLS only for the database. |
| crypto_tls12 | SHOULD | Met | TLS 1.3 is newer than the required 1.2. |
| crypto_certificate_verification | MUST | Met | The application checks the database certificate and its name. Tests show that a wrong one is refused. |
| crypto_verification_private | MUST | Met | The application sends nothing to the database before that check passes. |
| signed_releases | MUST | Not yet | No release has been published yet. |
| version_tags_signed | SUGGESTED | Not yet | No release has been published yet. |
| input_validation | MUST | Met | Scheduling accepts a ticket in one form, three service names and slots 0 to 11. The database repeats the rules. |
| hardening | SHOULD | Met | Strict browser headers, row rules in the database, and the limits of the Rust helper. |
| assurance_case | MUST | Met | docs/ASSURANCE.md. |
| static_analysis_common_vulnerabilities | MUST | Met | Sobelow. |
| dynamic_analysis_unsafe | MUST | Does not apply | No memory-unsafe code. |
