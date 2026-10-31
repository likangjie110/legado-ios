# Quality score

> Baseline: 2026-10-31 (R3 refresh). Scores describe evidence in the current workspace, not user-facing product quality. Recalculate after each Harness phase using the rubric below.

## Rubric

| Score | Evidence |
|---:|---|
| 1 | No current module map or reproducible verification for this area, or an unbounded high-impact gap is known. |
| 2 | Source and/or documentation exist, with some tests or manual checks; coverage or repeatability has a material gap. |
| 3 | A current module document and dedicated tests exist; the relevant suite passes locally, but hosted execution or path-specific evidence is incomplete. |
| 4 | Score 3 plus a successful hosted quality workflow, enforced architecture/document rules, and measured coverage for important paths. |
| 5 | Score 4 plus tested implementation mutations, stable performance/reliability budgets, and no unresolved P0/P1 debt in the area. |

Scores above 3 require a report or command output that can be independently reproduced. Local workflow success does not substitute for the first hosted run; unknown behavior is not scored as passing.

## Current baseline

| Area | Score | Evidence | Gap to next score |
|---|---:|---|---|
| Data and migrations | 3 | `01-data-layer.md`; migration, WAL snapshot, Widget read-only and backup-failure tests; Core 753/129; Data 68.04% line coverage; backup mutation killed | Validate remaining migration edge cases and hosted evidence |
| Rule engine | 3 | `02-rule-engine.md`; dictionary characterization, rule safety, parser, script-budget tests; Engine line floor and Core boundary gate; Core 753/129 passes; RuleAnalyzer mutation killed | Add mutation evidence for script-budget paths and hosted evidence |
| WebBook and source compatibility | 3 | `03-webbook.md`, `17-book-source-compatibility.md`; real-rule fixtures, mock HTTP, shared search / explore orchestration, WebBook line floor; Core 753/129 passes | Add controlled online compatibility samples and mutation evidence |
| HTTP foundation | 3 | `04-http-foundation.md`; URLProtocol / TLS-policy tests, OSV scan, Http line floor, timeout contract gate | Verify hosted advisory scans and expand transport failure tests |
| Parsers | 3 | `05-parsers.md`; TXT / EPUB / encoding suites and Parsers line floor | Add malformed / large input mutation evidence |
| Reader engine | 3 | `06-reader-engine.md`; pagination, UTF-16, state, policy tests, Reader line floor, architecture gate | Remove UI-framework imports from Core and preserve page-layout outputs |
| TTS and media Core | 2 | `07-tts-media-core.md`; state-machine and parser tests | Add device-level audio validation and explicit coverage report |
| RSS | 3 | `08-rss.md`; fetch, pagination, import, replacement tests and coverage gate | Add failure-injection and mutation evidence |
| Backup and sync | 3 | `09-backup-sync.md`; atomic restore, WebDAV security, Share / migration failure-path tests; Core 753/129; CI and coverage gate | Exercise real-server and signing/device paths before release |
| Local WebServer | 3 | `10-webserver.md`; request parser, router, security tests, CI and WebServer line floor; negative Content-Length mutation killed | Add resource-limit mutation evidence and hosted evidence |
| App shell | 2 | `11-app-shell.md`; App build and selected launch / integration tests | Add stable app-level automation in CI |
| App UI | 2 | `12-app-ui-core.md`; XCUITest coverage exists | Run deterministic suite in CI and report failures separately from network tests |
| Reader UI | 2 | `13-reader-ui.md`; reader tests and 2 reader snapshots exist | Run full deterministic UI suite and isolate platform font adapter |
| Media UI | 2 | `14-media-ui.md`; Core media tests and UI cases exist | Verify audio/video on supported devices and add stable UI gate |
| Widget and Share | 3 | `15-widget-share.md`; 40-test inbox / App Group / migration regression, Core 753/129, App build, and Share UI coverage | Verify system extension lifecycle and App Group behavior on device |
| Test infrastructure | 3 | `16-testing.md`; Core suite passes at 753 tests / 129 suites; 80.69% Core line coverage with overall and domain floors; full local CI, Xcode build, three Core runs, and three mutation checks succeed | Verify hosted execution and keep the mutation audit repeatable |
| Documentation | 3 | 18 numbered module documents; `check_docs.py` validates links, anchors, freshness, required sections, and index reachability with injected-failure tests | Verify hosted execution and schedule a repeatable documentation review |
| CI and governance | 3 | Local `scripts/ci.sh`, architecture / docs / quality / coverage checks, repository hooks, and GitHub workflows are configured and locally verified | Push to GitHub to verify hosted execution and record workflow results |
| Dependency security | 3 | OSV Scanner v2.7.0 scanned four locked packages with no advisory; PR and scheduled workflows are configured | Verify hosted scans after adding a GitHub remote and preserve advisory triage records |

## Recalculation

Update the score only with current command output, test reports, or source-backed evidence. For each change, record the date, evidence path, unresolved gap, and prior score in the corresponding execution plan. Do not raise a score because a tool was configured; first demonstrate that an injected violation is rejected.
