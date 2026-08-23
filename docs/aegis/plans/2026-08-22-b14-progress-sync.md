# Batch B · B14 子计划：阅读进度同步（WebDAV）

## Goal

把书架各书阅读进度（`durChapterIndex/durChapterTitle/durChapterPos` + 最近阅读时间）经 WebDAV 在设备间同步：备份时上传进度 JSON，手动「同步阅读进度」拉取远端与本地合并。纯合并逻辑可单测。

## Architecture / Tech Stack

- Core：`Sources/LegadoCore/Backup/ProgressSync.swift`（`ProgressEntry` 模型 + 序列化 + 合并纯逻辑）。
- App：`App/WebDavAutoBackup.swift`（备份时一并上传进度）；`App/Views/ToolViews.swift` 的 `WebDavSettingsView`（「同步阅读进度」按钮 + 结果提示）。
- 复用：`WebDavClient`（`get/put`）、`container.books`（`bookUrl/durChapter*`）、`WebDavSettings`。`Book` 有 `durChapterIndex/durChapterTitle/durChapterPos`。

## Baseline / Authority Refs

- `docs/gap-analysis.md` 3.5 WebDAV 备份「阅读进度同步（v2）」
- `docs/aegis/plans/2026-08-22-unfinished-backlog-roadmap.md` B14
- `Sources/LegadoCore/Backup/WebDavBackupScheduler.swift`、`App/WebDavAutoBackup.swift`、`App/Views/ToolViews.swift`

## Compatibility Boundary

- 不改 `Book`/`ReadRecord` 模型/表；不改 `WebDavClient`/自动备份核心；不改书架排序。
- 进度文件独立于备份 JSON（`/legado-backup/legado-progress.json`），不干扰现有备份/恢复。
- 默认不自动合并（手动按钮触发），避免破坏本地进度。

## TDD Route

- Mode: off / Decision: skipped / Strict authority: not applicable
- Test posture: post-change regression（Core 合并纯逻辑单测 + build；WebDAV 端到端为手动）
- Verification: `swift test --filter ProgressSync`；`xcodegen generate && xcodebuild build`；`swift test`（全量）。

## Tasks

### B14-1：Core `ProgressSync`（纯逻辑，可单测）
```swift
public struct ProgressEntry: Codable, Equatable {
    public var bookUrl: String
    public var name: String
    public var durChapterIndex: Int64
    public var durChapterTitle: String
    public var durChapterPos: Int64
    public var lastReadMs: Int64
}

public enum ProgressSync {
    /// 从书架书生成进度条目（durChapterIndex>0 或 lastReadMs>0 才收？v1 收全部网络书）
    public static func entries(from books: [Book]) -> [ProgressEntry]
    /// 合并本地/远端：按 bookUrl 去重，取 lastReadMs 较大者
    public static func merge(local: [ProgressEntry], remote: [ProgressEntry]) -> [ProgressEntry]
    /// 把合并结果写回书库（只更新 durChapter* 与 lastRead 相关；bookUrl 命中才写）
    public static func apply(_ entries: [ProgressEntry], into repo: BookRepository) throws
}
```
- `merge` 按 `bookUrl` 聚合、`lastReadMs` 大者优先；`entries` 用 `book.lastCheckTime`/无则 0 作 lastReadMs（可用 `book.latestChapterTime` 兜底）。
- `Tests/LegadoCoreTests/ProgressSyncTests.swift`：merge 取最新（本地较新/远端较新/仅一端）、entries 生成、apply 命中断言（写入 `durChapterIndex`，未命中的书不动）。

### B14-2：备份时上传进度
- `WebDavAutoBackup.runIfNeeded`：在备份 JSON 上传后，额外 `client.put("/legado-backup/legado-progress.json", data: ProgressSync.entries(from: books))`（用 `container.books.allBooks()`）；失败静默（不阻断备份）。

### B14-3：手动「同步阅读进度」
- `WebDavSettingsView` 加「同步阅读进度」按钮：`WebDavClient.get("/legado-backup/legado-progress.json")` → 解码 `[ProgressEntry]` → `ProgressSync.merge(local: 当前 books, remote: 远端)` → `ProgressSync.apply(合并结果, repo)` → toast 结果（成功/失败/无远端）。
- 若无远端文件则提示「远端无进度文件」。

## Risks / Rollback

- 单切片一次提交；进度同步为显式手动触发，不自动覆盖本地。
- `merge` 的 lastReadMs 若本地恒 0，则远端作为最新、可能覆盖本地——需在 `entries` 用真实「最近阅读时间」（如 `book.lastCheckTime` 或 ReadRecord 的时间；v1 先以 `max(book.lastCheckTime, latestChapterTime)` 近似，注释注明）。
- WebDAV 端到端为真实凭据手动验证；合并为纯逻辑单测覆盖。

## Retirement / Self-Review

- 无旧路径退役；进度文件独立，不强制迁移。
- `merge` 为单一事实合并策略；`apply` 只写书库 `durChapter*`，不建表。
