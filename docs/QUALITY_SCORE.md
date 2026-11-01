# Quality score

> Baseline: 2026-11-01. Scores describe evidence in the current workspace and the hosted CI run 41280797250 (private `likangjie110/legado-ios`, 37m1s) plus the dependency-security workflows. 5 still requires no unresolved P0/P1 debt, which the real-device and TestFlight items keep open.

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
| Data and migrations | 4 | `01-data-layer.md`; migration, WAL snapshot, Widget read-only and backup-failure tests; Core 818/141; Data 68.04% line coverage; backup mutation killed | Validate remaining migration edge cases and hosted evidence |
| Rule engine | 4 | `02-rule-engine.md`; dictionary characterization, rule safety, parser, script-budget tests; Engine line floor and Core boundary gate; Core 818/141 passes; RuleAnalyzer mutation killed | Add mutation evidence for script-budget paths and hosted evidence |
| WebBook and source compatibility | 4 | `03-webbook.md`, `17-book-source-compatibility.md`; real-rule fixtures, mock HTTP, shared search / explore orchestration, WebBook line floor; Core 818/141 passes | Add controlled online compatibility samples and mutation evidence |
| HTTP foundation | 4 | `04-http-foundation.md`; URLProtocol / TLS-policy tests, OSV scan, Http line floor, timeout contract gate | Verify hosted advisory scans and expand transport failure tests |
| Parsers | 4 | `05-parsers.md`; TXT / EPUB / encoding suites and Parsers line floor | Add malformed / large input mutation evidence |
| Reader engine | 4 | `06-reader-engine.md`; pagination, UTF-16, state, policy tests, Reader line floor, Core import boundary gate | Verify the first hosted workflow run and extend page-layout edge-case evidence |
| TTS and media Core | 4 | `07-tts-media-core.md`; state-machine, danmaku parser, lane-allocation, interruption-policy and audio-command-ownership tests; Media 95.79% and Tts 92.75% line coverage with enforced domain floors; Core 818/141 passes | Device-level audio validation and hosted evidence |
| RSS | 4 | `08-rss.md`; fetch, pagination, import, replacement tests and coverage gate | Add failure-injection and mutation evidence |
| Backup and sync | 4 | `09-backup-sync.md`; atomic restore, WebDAV security, Share / migration failure-path tests; Core 818/141; CI and coverage gate | Exercise real-server and signing/device paths before release |
| Local WebServer | 4 | `10-webserver.md`; request parser, router, security tests, CI and WebServer line floor; negative Content-Length mutation killed | Add resource-limit mutation evidence and hosted evidence |
| App shell | 4 | `11-app-shell.md`; App build, launch / integration tests, and three deterministic app-shell cases (deep-link tab selection, foreground state retention) pass in the local UI suite | Verify hosted execution and device lifecycle |
| App UI | 4 | `12-app-ui-core.md`; deterministic UI suite and snapshots pass locally through `scripts/ci.sh`; network-dependent cases are excluded | Verify hosted execution and keep network failures separate from deterministic results |
| Reader UI | 4 | `13-reader-ui.md`; reader tests and snapshots run in the locally passing deterministic UI suite; platform font adapter is in App | Verify hosted execution and check rendering on supported devices |
| Media UI | 4 | `14-media-ui.md`; media UI cases run in the locally passing deterministic UI suite; Core media tests are present | Verify real audio/video behavior on supported devices and hosted execution |
| Widget and Share | 4 | `15-widget-share.md`; 40-test inbox / App Group / migration regression, Core 818/141, App build, and Share UI coverage | Verify system extension lifecycle and App Group behavior on device |
| Test infrastructure | 4 | `16-testing.md`; Core suite passes at 818 tests / 141 suites; 81.42% Core line coverage with overall and domain floors; metrics and performance-budget gates; hosted CI run 41280797250 passes; three Core runs and three mutation checks succeed locally | Keep the mutation audit repeatable and add mutation evidence for new domains |
| Documentation | 4 | 18 numbered module documents; `check_docs.py` validates links, anchors, freshness, required sections, archive notice, and index reachability with injected-failure tests; weekly workflow is configured | Verify the first hosted scheduled or manual workflow run |
| CI and governance | 4 | Local `scripts/ci.sh`, architecture / docs / quality / coverage / metrics checks, repository hooks, and GitHub workflows verified locally; GitHub-hosted CI run 41280797250 passed after fixing runner-specific locale, coverage-path, and UI-test language/stability issues | Keep hosted runs green and extend mutation coverage |
| Dependency security | 4 | OSV Scanner v2.7.0 scanned four locked packages with no advisory; PR and scheduled workflows are configured | Verify hosted scans after adding a GitHub remote and preserve advisory triage records |

## Recalculation

Update the score only with current command output, test reports, or source-backed evidence. For each change, record the date, evidence path, unresolved gap, and prior score in the corresponding execution plan. Do not raise a score because a tool was configured; first demonstrate that an injected violation is rejected.
