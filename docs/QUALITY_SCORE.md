# Quality score

> Baseline: 2026-10-31. Scores describe evidence in the current workspace, not user-facing product quality. Recalculate after each Harness phase using the rubric below.

## Rubric

| Score | Evidence |
|---:|---|
| 1 | No current module map or reproducible verification for this area, or an unbounded high-impact gap is known. |
| 2 | Source and/or documentation exist, with some tests or manual checks; coverage or repeatability has a material gap. |
| 3 | A current module document and dedicated tests exist; the relevant Core suite passes locally. CI enforcement, coverage thresholds, or external-system verification is still missing. |
| 4 | Score 3 plus repeatable CI, enforced architecture/document rules, and measured coverage for important paths. |
| 5 | Score 4 plus tested failure injection, stable performance/reliability budgets, and no unresolved P0/P1 debt in the area. |

The score is capped at 3 while there is no automated CI. A higher score requires a report or command output that can be independently reproduced. Unknown behavior is not scored as passing.

## Current baseline

| Area | Score | Evidence | Gap to next score |
|---|---:|---|---|
| Data and migrations | 3 | `01-data-layer.md`; repository, migration, backup-failure tests; SwiftPM suite passed 746/746 | Add CI and coverage measurement; validate remaining migration edge cases |
| Rule engine | 3 | `02-rule-engine.md`; rule safety, parser, and script-budget tests | Enforce dependency rules and report branch coverage |
| WebBook and source compatibility | 3 | `03-webbook.md`, `17-book-source-compatibility.md`; real-rule fixtures and mock HTTP tests | Add CI and controlled online compatibility samples |
| HTTP foundation | 3 | `04-http-foundation.md`; URLProtocol and TLS-policy tests | Add automated dependency audit and transport gate |
| Parsers | 3 | `05-parsers.md`; TXT / EPUB / encoding regression suites | Measure coverage for malformed and large inputs |
| Reader engine | 3 | `06-reader-engine.md`; pagination, UTF-16, state, and policy tests | Remove UI-framework imports from Core; add architecture gate |
| TTS and media Core | 2 | `07-tts-media-core.md`; state-machine and parser tests | Add device-level audio validation and explicit coverage report |
| RSS | 3 | `08-rss.md`; fetch, pagination, import, and replacement tests | Add CI and failure-injection coverage report |
| Backup and sync | 3 | `09-backup-sync.md`; atomic restore and WebDAV security tests | Exercise real-server and signing/device paths before release |
| Local WebServer | 3 | `10-webserver.md`; request parser, router, and security tests | Add CI and resource-limit regression gate |
| App shell | 2 | `11-app-shell.md`; App build and selected launch / integration tests | Add stable app-level automation in CI |
| App UI | 2 | `12-app-ui-core.md`; XCUITest coverage exists | Run deterministic suite in CI and report failures separately from network tests |
| Reader UI | 2 | `13-reader-ui.md`; reader tests and 2 reader snapshots exist | Run full deterministic UI suite and isolate platform font adapter |
| Media UI | 2 | `14-media-ui.md`; Core media tests and UI cases exist | Verify audio/video on supported devices and add stable UI gate |
| Widget and Share | 2 | `15-widget-share.md`; Core inbox tests, App build, and Share UI coverage | Verify system extension lifecycle and App Group behavior on device |
| Test infrastructure | 3 | `16-testing.md`; 746 Core tests / 127 suites pass; Xcode build succeeds | Fix or retire excluded iOS Core bundle deliberately; add coverage and CI gates |
| Documentation | 2 | 18 numbered module documents and new top-level indexes exist | Run link / line-anchor linter and keep current-state claims fresh |
| CI and governance | 1 | Local `harnessing` branch and ignore rules now exist; no workflow or pre-commit gate | Implement local gate, architecture checks, and a hosted build/test workflow |
| Dependency security | 1 | Lockfile and package declarations exist; no dependency vulnerability scan was run | Run a reproducible advisory scan and track findings |

## Recalculation

Update the score only with current command output, test reports, or source-backed evidence. For each change, record the date, evidence path, unresolved gap, and prior score in the corresponding execution plan. Do not raise a score because a tool was configured; first demonstrate that an injected violation is rejected.
