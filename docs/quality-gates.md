# Quality gates

This page records the checks that run before changes enter the repository and in GitHub Actions. Use [`scripts/ci.sh`](../scripts/ci.sh) as the local source of truth.

## Gate inventory

| Check | Trigger | Failure means | Repair |
|---|---|---|---|
| Commit message format and validation record | Commit-msg hook | The header is not Conventional Commits, or the body omits rationale / validation status | Write a scoped conventional header, explain intent and impact, add `[已测试]` or `[未测试]`, and include a `验证：` line |
| Markdown links, index reachability, required sections, module freshness, source anchors | Pre-commit; local CI; GitHub CI | A documentation reference is broken, missing, stale, or outside its source file | Run `python3 -B scripts/check_docs.py`; fix the reported link, index entry, heading, date, or line anchor |
| Xcode target edges and product imports | Pre-commit; local CI; GitHub CI | A target or product depends across an unapproved boundary | Run `python3 -B scripts/check_architecture.py`; remove the edge or review the boundary and update the rule with it |
| Swift file size, logging, type names, external JSON shape parsing, forced subscript access, duplicate private helpers, unsafe calls, and critical timeout / expiration contracts | Pre-commit; local CI; GitHub CI | A taste invariant regressed, a baseline exception drifted, or an exception expired | Run `python3 -B scripts/check_quality.py`; use UpperCamelCase, decode or validate input at the boundary, guard optional values, extract the shared helper, preserve the timeout / cancellation contract, or remove a stale exception |
| Swift formatting | Pre-commit; local CI; GitHub CI | A changed Swift file does not follow `.swift-format` | Run `xcrun swift-format format --in-place --configuration .swift-format <file>` |
| Python gate tests | Pre-commit; local CI; GitHub CI | A quality or architecture rule regressed | Run `python3 -B -m unittest discover -s scripts/tests -v` and repair the checker or its test |
| OSV dependency scan | Full local CI; GitHub dependency-security workflow | A locked dependency has a known advisory, or the scanner could not complete | Run `scripts/security_scan.sh`; review the advisory and upgrade the affected dependency or record a reviewed exception |
| SwiftPM build and Core tests | Pre-push; full local CI; GitHub CI | Core no longer builds or a regression test fails | Run `swift build --scratch-path .build-harness` and `swift test --scratch-path .build-harness`; fix the compiler or test failure |
| Overall and critical-domain Core line coverage | Full local CI; GitHub CI | The current SwiftPM coverage report falls below a reviewed floor or omits a required domain | Run `swift test --enable-code-coverage --scratch-path .build-harness` and `python3 -B scripts/check_coverage.py`; add focused tests or review `scripts/coverage-thresholds.json` against a fresh report |
| XcodeGen and generic iOS Simulator build | Pre-push; full local CI; GitHub CI | The Xcode project cannot be generated or App/Widget/Share do not build | Run `xcodegen generate` and the `xcodebuild` command in `scripts/ci.sh`; repair the source project or target configuration |
| Deterministic iOS Simulator UI tests and snapshots | Full local CI; GitHub CI | An App flow or visual baseline regressed | Run `scripts/ci.sh`; it runs 70 offline UI tests and all 6 snapshots with simulator signing enabled. The six public-network book-source cases are excluded |
| Implementation mutation audit | Phase 5 audit | A focused regression test no longer detects a broken contract | Run `scripts/mutation_smoke.sh`; it mutates three Core contracts in temporary copies and requires all three test runs to fail |

## Run locally

```bash
scripts/ci.sh
```

The command runs the dependency scan using `osv-scanner` when installed, or the pinned `ghcr.io/google/osv-scanner:v2.7.0` image through Docker. It requires Python 3, Swift/Xcode, XcodeGen, an available iPhone simulator, and either OSV Scanner or Docker. If `xcode-select` points to CommandLineTools, the script selects `/Applications/Xcode.app` when available; otherwise set `DEVELOPER_DIR` to an installed Xcode Developer directory.

Install the repository hooks once:

```bash
scripts/install-hooks.sh
```

The installer sets this repository's `core.hooksPath` to `scripts/hooks`. Commit-msg checks the message format and validation record. Pre-commit runs documentation, architecture, quality, checker tests, and changed-file formatting. Pre-push runs the complete local gate. The installer changes only local Git configuration.

## GitHub Actions

- `.github/workflows/ci.yml` runs on pushes, pull requests, and manual dispatch on `macos-26`. It invokes `scripts/ci.sh --skip-security-scan`, including the deterministic 70-test UI subset and 6 snapshots; the separate dependency workflow is required for the security result.
- `.github/workflows/dependency-security.yml` runs an OSV diff scan for pull requests and a full-tree scan on pushes, weekly, and manual dispatch. It uses the OSV Scanner v2.7.0 reusable workflows pinned to a full commit SHA.
- `.github/workflows/docs-gardening.yml` runs the document freshness / link / anchor checks and their regression tests weekly and on manual dispatch. It reports drift for maintainers to repair; it does not edit files or open pull requests.
- The workflows run quality checks and builds only. They do not package or publish a Tauri or iOS release.
- This local repository has no Git remote. GitHub-hosted execution cannot be observed until the branch is pushed to a GitHub repository.

## Baselines and limits

- Formatting is strict for changed Swift files. A full-repository format run currently reports thousands of pre-existing diagnostics, so unchanged files are not made a prerequisite for unrelated work. New or edited Swift files must pass.
- The architecture check fixes the current Xcode target graph and prevents Core, App, Widget, and Share from importing sibling products across their established boundaries. Core UI-framework import exceptions are limited to the two existing `PageLayoutEngine.swift` adapters and expire on 2027-01-31, in `scripts/quality-exemptions.json`.
- Existing over-limit Swift files, logging calls, unsafe-call counts, untyped JSON parse helpers, and two identical private-helper pairs are individually listed with a reason and expiry. The check fails if a count grows, a duplicate is introduced, an exception drifts, or an exception expires.
- T3 checks UpperCamelCase declarations; T4 rejects newly added JSON parse sites without a nearby cast / decoder / guard; T5 rejects forced subscripting; T6 detects identical private helper bodies across files. T8 pins the existing HTTP timeout, script deadline, and background task expiration cancellation contracts. These source checks are intentionally lexical; behavioral guarantees still require the focused tests.
- Latest full 2026-10-31 SwiftPM run after R1–R4: LegadoCore sources cover 8,917 of 11,054 executable lines (80.67%). `scripts/coverage-thresholds.json` enforces 80.0% overall and floors for Data, Engine, Http, Parsers, Reader, WebBook, and WebServer.
- XCUITest coverage in CI intentionally excludes `testBookDetailEnhancements`, `testBookDetailPage`, `testNetworkBookFirstPageShowsText`, `testNetworkImportEndToEnd`, `testSearchResultsEndToEnd`, and `testSearchShelfToggleAndDetailState`; these depend on public book-source mirrors or network availability and remain a separately reported check.
