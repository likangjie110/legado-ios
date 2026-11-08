# Quality gates

This page records the checks that run before changes enter the repository and in GitHub Actions. Use [`scripts/ci.sh`](../scripts/ci.sh) as the local source of truth.

## Gate inventory

| Check | Trigger | Failure means | Repair |
|---|---|---|---|
| Commit message format and validation record | Commit-msg hook | The header is not Conventional Commits, or the body omits rationale / validation status | Write a scoped conventional header, explain intent and impact, add `[已测试]` or `[未测试]`, and include a `验证：` line |
| Markdown links, index reachability, required sections, module freshness, source anchors | Pre-commit; local CI; GitHub CI | A documentation reference is broken, missing, stale, or outside its source file | Run `python3 -B scripts/check_docs.py`; fix the reported link, index entry, heading, date, or line anchor |
| Xcode target edges and product imports | Pre-commit; local CI; GitHub CI | A target or product depends across an unapproved boundary | Run `python3 -B scripts/check_architecture.py`; remove the edge or review the boundary and update the rule with it |
| Swift file size, logging, type names, external JSON shape parsing, forced subscript access, duplicate private helpers, unsafe calls, and critical timeout / expiration contracts | Pre-commit; local CI; GitHub CI | A taste invariant regressed, a baseline exception drifted, or an exception expired | Run `python3 -B scripts/check_quality.py`; use UpperCamelCase, decode or validate input at the boundary, guard optional values, extract the shared helper, preserve the timeout / cancellation contract, or remove a stale exception |
| Function length, approximate cyclomatic complexity, and cross-file duplication | Pre-push; local CI; GitHub CI | A function exceeds 120 lines or complexity 20, unexempted 5-line duplicate windows exceed the reviewed budget, or a metrics exemption grew / went stale / expired | Run `python3 -B scripts/check_metrics.py`; extract cohesive helpers or a shared fixture, record a deliberate case in `scripts/metrics-exemptions.json` with a reason and expiry, and refresh `scripts/metrics-baseline.json` with `--write-baseline` only after review (`--accept-duplication-growth` raises the duplication budget) |
| Swift formatting | Pre-commit; local CI; GitHub CI | A changed Swift file does not follow `.swift-format` | Run `xcrun swift-format format --in-place --configuration .swift-format <file>` |
| Python gate tests | Pre-commit; local CI; GitHub CI | A quality or architecture rule regressed | Run `python3 -B -m unittest discover -s scripts/tests -v` and repair the checker or its test |
| OSV dependency scan | Full local CI; GitHub dependency-security workflow | A locked dependency has a known advisory, or the scanner could not complete | Run `scripts/security_scan.sh`; review the advisory and upgrade the affected dependency or record a reviewed exception |
| SwiftPM build and Core tests | Pre-push; full local CI; GitHub CI | Core no longer builds, a regression test fails, or the committed `Package.resolved` is not the lockfile CI builds with | Run `swift build --disable-automatic-resolution --scratch-path .build-harness` and `swift test --disable-automatic-resolution --enable-code-coverage --scratch-path .build-harness`; fix the compiler or test failure, and commit the lockfile if `scripts/ci.sh` reports a drift |
| Overall and critical-domain Core line coverage | Full local CI; GitHub CI | The current SwiftPM coverage report falls below a reviewed floor or omits a required domain | Run `swift test --enable-code-coverage --scratch-path .build-harness` and `python3 -B scripts/check_coverage.py`; add focused tests or review `scripts/coverage-thresholds.json` against a fresh report |
| XcodeGen and generic iOS Simulator build | Pre-push; full local CI; GitHub CI | The Xcode project cannot be generated or App/Widget/Share do not build | Run `xcodegen generate` and the `xcodebuild` command in `scripts/ci.sh`; repair the source project or target configuration |
| Deterministic iOS Simulator UI tests and snapshots | Full local CI; GitHub CI | An App flow or visual baseline regressed | Run `scripts/ci.sh`; it runs 76 offline UI tests with simulator signing enabled and excludes the six public-network book-source cases. Snapshots are skipped by default because hosted runner font rendering does not match the committed baselines; run `scripts/ci.sh --snapshots` on the fixed-render Xcode/iOS pair to execute the six snapshot tests |
| Implementation mutation audit | Phase 5 audit | A focused regression test no longer detects a broken contract | Run `scripts/mutation_smoke.sh`; it mutates three Core contracts in temporary copies and requires all three test runs to fail |

## Run locally

```bash
scripts/ci.sh
scripts/ci.sh --snapshots   # fixed-render snapshot suite (default gate skips snapshots)
```

The command runs the dependency scan using `osv-scanner` when installed, or the pinned `ghcr.io/google/osv-scanner:v2.7.0` image through Docker. It requires Python 3, Swift/Xcode, XcodeGen, an available iPhone simulator, and either OSV Scanner or Docker. If `xcode-select` points to CommandLineTools, the script selects `/Applications/Xcode.app` when available; otherwise set `DEVELOPER_DIR` to an installed Xcode Developer directory.

Run the metrics gate on its own with `python3 -B scripts/check_metrics.py`; it prints the measured summary and writes nothing. `--write-baseline` records a new reviewed baseline and refuses to raise the duplication budget unless `--accept-duplication-growth` is passed too. The Swift performance budgets run with `swift test --filter PerformanceBudget`.

Install the repository hooks once:

```bash
scripts/install-hooks.sh
```

The installer sets this repository's `core.hooksPath` to `scripts/hooks`. Commit-msg checks the message format and validation record. Pre-commit runs documentation, architecture, quality, checker tests, and changed-file formatting. Pre-push runs the complete local gate. The installer changes only local Git configuration.

## GitHub Actions

- `.github/workflows/ci.yml` runs on pushes, pull requests, and manual dispatch on `macos-26`. It invokes `scripts/ci.sh --skip-security-scan`, including the deterministic 76-test UI subset; `scripts/ci.sh` skips the six snapshot tests (fixed-render only) and the six public-network cases. The separate dependency workflow is required for the security result.
- `.github/workflows/dependency-security.yml` runs an OSV diff scan for pull requests and a full-tree scan on pushes, weekly, and manual dispatch. It uses the OSV Scanner v2.7.0 reusable workflows pinned to a full commit SHA.
- `.github/workflows/docs-gardening.yml` runs the document freshness / link / anchor checks and their regression tests weekly and on manual dispatch. On drift it writes a report (`python3 -B scripts/docs_drift_report.py`) to the fixed branch `docs/drift-report`, opens or updates a draft pull request, and fails the run; it never edits documents or source. No drift means no report, no branch change, and no pull request.
- The workflows run quality checks and builds only. They do not package or publish a Tauri or iOS release.
- The repository has a private remote (`likangjie110/legado-ios`). GitHub-hosted CI run 41280797250 and the dependency scans passed on 2026-11-01; later documentation-only pushes did not start because of an account billing limit (job annotation on run 41283233494). `docs-gardening` is not on the default branch yet, so its hosted path is unverified.

## Baselines and limits

- Formatting is strict for changed Swift files. A full-repository format run currently reports thousands of pre-existing diagnostics, so unchanged files are not made a prerequisite for unrelated work. New or edited Swift files must pass.
- The architecture check fixes the current Xcode target graph and prevents Core, App, Widget, and Share from importing sibling products across their established boundaries. Core UI-framework import exceptions are limited to the two existing `PageLayoutEngine.swift` adapters and expire on 2027-01-31, in `scripts/quality-exemptions.json`.
- Existing over-limit Swift files, logging calls, unsafe-call counts, untyped JSON parse helpers, and two identical private-helper pairs are individually listed with a reason and expiry. The check fails if a count grows, a duplicate is introduced, an exception drifts, or an exception expires.
- T3 checks UpperCamelCase declarations; T4 rejects newly added JSON parse sites without a nearby cast / decoder / guard; T5 rejects forced subscripting; T6 detects identical private helper bodies across files. T8 pins the existing HTTP timeout, script deadline, and background task expiration cancellation contracts. These source checks are intentionally lexical; behavioral guarantees still require the focused tests.
- `scripts/check_metrics.py` masks Swift comments and string bodies, then measures every `func` / `init` body: line count, approximate cyclomatic complexity (base 1 plus `if` / `guard` / `for` / `while` / `repeat` / `case` / `catch` / `&&` / `||` / `??`; preprocessor `#if` is excluded), and brace nesting depth. A 5-line window is normalized from non-comment code and counted only when it holds at least 25 identifier tokens and no lone closing delimiter, so SwiftUI modifier chains and brace runs do not dominate the ratio.
- Metrics baseline 2026-11-01: 2,574 functions in 331 Swift files; the longest function is 175 lines (`App/WebServerController.swift`, `buildRouter`) and the highest complexity is 73 (`Sources/LegadoCore/WebServer/WebServerRouter.swift`, `handle`). 55 of 3,244 informative 5-line windows repeat across files (1.70%) in 37 file pairs, and the reviewed duplication budget is 55; exceeding it fails unless the file pair has its own exemption. Twelve functions (13 measurements, because `buildRouter` exceeds both limits) are exempted until 2027-01-31 in `scripts/metrics-exemptions.json`. The gate fails when a measurement grows past its exemption, an exemption goes stale because the function is gone or within budget, or an exemption expires.
- `swift test --filter PerformanceBudget` pins loose deterministic ceilings on three pure-logic paths: `PageLayoutEngine.paginate` (116,000 characters → 400 pages), `AnalyzeRule` HTML rule evaluation (1,000 rounds × 3 rules), and `ChineseConverter` simplified-to-traditional (85,000 characters). Measured Debug medians on 2026-11-01 were about 150 ms, 190–200 ms, and 7–9 ms against budgets of 2,000 ms, 2,000 ms, and 100 ms (≈8–10×). Each test prints its measured duration; the budgets exist to catch order-of-magnitude regressions, not to compare machines.
- Latest full 2026-11-01 SwiftPM run: LegadoCore sources cover 9,393 of 11,536 executable lines (81.42%). `scripts/coverage-thresholds.json` enforces 80.0% overall and floors for Data, Engine, Http, Media, Parsers, Reader, Tts, WebBook, and WebServer.
- XCUITest coverage in CI intentionally excludes `testBookDetailEnhancements`, `testBookDetailPage`, `testNetworkBookFirstPageShowsText`, `testNetworkImportEndToEnd`, `testSearchResultsEndToEnd`, and `testSearchShelfToggleAndDetailState`; these depend on public book-source mirrors or network availability and remain a separately reported check.
