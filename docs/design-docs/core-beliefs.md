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

Evidence anchors: `Sources/LegadoCore/Reader/PageLayoutEngine.swift:1-21`, `App/Views/Reader/ReaderPaginationFontAdapter.swift:1-32`, `scripts/check_architecture.py:23-29`, `Sources/LegadoCore/Data/Database.swift:9-18`, `Sources/LegadoCore/Data/Migrations.swift:13-35`, `Sources/LegadoCore/Data/ShareImportInbox.swift:8`, `Sources/LegadoCore/Http/HttpClient.swift:38-60`, `Sources/LegadoCore/Backup/WebDavClient.swift:90-110`, `Tests/LegadoCoreTests/BackupRestoreFailureTests.swift:1`.
