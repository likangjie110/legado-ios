# Core beliefs

These principles resolve recurring implementation choices. `AGENTS.md` is the short entry map; `ARCHITECTURE.md` and the module documents carry evidence and detail. Executable checks own rules that can be tested mechanically.

1. **Preserve reader behavior.** Refactors preserve existing output, import/export compatibility, reading progress, source-rule semantics, and database contents. A bug fix or product behavior change gets its own debt item and commit.
2. **Keep Core independent of UI frameworks.** UIKit, SwiftUI, and AppKit types stay in App adapters behind narrow interfaces. Core's existing system-framework imports are inventoried in `ARCHITECTURE.md`; additions need a reason and a test boundary.
3. **Parse at input edges.** Validate book sources, rule text, URLs, HTTP framing, backups, and imported files before they reach domain logic. Invalid external input returns a diagnostic result instead of crashing.
4. **Keep persistence behind repositories.** Use the shared serialized `DatabaseQueue`; append migrations for schema changes and preserve the meaning of released schemas.
5. **Make security policy explicit.** Book-source transport retains its compatibility policy. Updates and WebDAV use standard TLS; WebDAV plaintext HTTP requires an explicit opt-in.
6. **Make failures retryable where data can be lost.** Share tasks survive failed import; backup/import writes are atomic; errors remain visible to the owning flow.
7. **Verify through the public seam.** Tests exercise real modules and observable behavior. Mocks replace external systems, not the implementation under test.
8. **Treat documents as current contracts.** Each module document points to source lines; implementation changes update its documentation and index in the same change.
9. **Make every governance change traceable.** Work on `harnessing`; each commit carries one concern, its evidence, and the validation command. Local state and generated outputs stay ignored.
10. **Automate stable rules.** Architecture edges, document links, size limits, and coverage thresholds belong in executable checks once their baseline and false-positive policy are defined.
11. **Work by domain in small steps.** Establish the relevant tests and gates before refactoring; keep each change rollbackable and separate behavior fixes from structural work.
12. **Keep agent context focused.** Maintain a short repository map, put durable decisions in versioned files, and disclose deeper references when the task reaches them.
13. **Close feedback loops.** Turn recurring review findings and agent blockers into documented guidance or executable checks; periodically refresh stale documents, quality scores, and debt records. The weekly document freshness audit runs through `.github/workflows/docs-gardening.yml`; maintainers review and repair any reported drift.
14. **Let people own intent.** Humans set goals, product meaning, and risk boundaries. When repository evidence cannot settle product semantics, ask instead of guessing.
15. **Prefer inspectable dependencies and boundaries.** Choose stable, understandable tools and explicit data types; isolate behavior that cannot be reasoned about through a small, testable interface.

The agent-first approach follows OpenAI's *Harness engineering: leveraging Codex in an agent-first world* (2026-02-11), adapted to this existing iOS codebase and its measured constraints.

## Rejected designs

These options were evaluated and remain closed; re-opening one needs new evidence, not a renewed preference.

| Rejected option | Why it stays rejected | Evidence |
|---|---|---|
| Recover the original Git history | No `.git` or recoverable copy existed above the workspace; the current repository starts from the imported baseline commit | `docs/exec-plans/completed/harness-migration-2026-10-31.md` §4 G0; TD-GOV-001 |
| Keep the Harness construction blueprint permanently at the repository root | It is a one-time blueprint; the completed migration archived it with a banner, and durable rules live in `AGENTS.md`, `ARCHITECTURE.md`, and this document | `docs/exec-plans/completed/harness-2026-10-31.md:3`; migration plan §12 |
| Add Tauri multi-platform packaging or a Release workflow | The project is a native SwiftPM/XcodeGen iOS app, not Tauri; release remains a manual TestFlight path | `docs/CI.md` §1 and §6 |
| Run UI/snapshot tests with `CODE_SIGNING_ALLOWED=NO` | It disables the App Group entitlement, so the shared-container assertion fires and tests crash on launch | `docs/testing.md:38`; `docs/client_doc/16-testing.md:85` |
| Re-record snapshot baselines for the hosted renderer | Hosted runner font rendering differs from the committed fixed-render baselines; the reviewed 0.99 precision absorbs rendering noise, and re-recording would hide real regressions | `Tests/LegadoSnapshotTests/LegadoSnapshotTests.swift:64`; `docs/CI.md` §5 |
| Let the docs-gardening workflow edit documents | It must report drift only; auto-fixes would bypass review and could mask staleness | `docs/CI.md` §6 |
| Raise the duplication budget without review | `--write-baseline` refuses unreviewed growth; reviewed exceptions carry a reason and expiry | `scripts/check_metrics.py`; `docs/quality-gates.md` |
| Use the Engram graph as architecture or acceptance evidence | It contains no Swift nodes or node descriptions and fails portability checks | `docs/exec-plans/completed/harness-migration-2026-10-31.md` §12 |

Evidence anchors: `Sources/LegadoCore/Reader/PageLayoutEngine.swift:1-21`, `App/Views/Reader/ReaderPaginationFontAdapter.swift:1-32`, `scripts/check_architecture.py:23-29`, `Sources/LegadoCore/Data/Database.swift:9-18`, `Sources/LegadoCore/Data/Migrations.swift:13-35`, `Sources/LegadoCore/Data/ShareImportInbox.swift:8`, `Sources/LegadoCore/Http/HttpClient.swift:38-60`, `Sources/LegadoCore/Backup/WebDavClient.swift:90-110`, `Tests/LegadoCoreTests/BackupRestoreFailureTests.swift:1`.
