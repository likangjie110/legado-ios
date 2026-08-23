# B1 设置中心其他项 · 子计划 S3：预下载章数

## Goal

阅读网络书时向前预取正文的章数可配置（`pre_download_chapter_count`，0–10，默认 1）。原来 `ReaderContainerView.prefetchNextChapter()` 固定只预取下一章 1 章；现改为按配置预取前 N 章（越界忽略，0 = 关闭）。

## Architecture / Tech Stack

- Core：`Sources/LegadoCore/Reader/PreDownloadPolicy.swift`（新增，纯逻辑）。
- App：`App/Views/Reader/ReaderContainerView.swift`（泛化 `prefetchNextChapter` + 抽 `prefetch(_:)`）；`App/Views/Phase3Views.swift`（`ConfigSettingsView` 加「预下载章数」Stepper）。

## Baseline / Authority Refs

- `docs/gap-analysis.md` 3.6 设置中心其他项「预下载章数」
- `docs/aegis/plans/2026-08-22-unfinished-backlog-roadmap.md` B1 / S3
- `App/Views/Reader/ReaderContainerView.swift`（既有 `prefetchNextChapter`）

## Compatibility Boundary

- 不改 `WebBook`/`ChapterContentStore`/`BookRepository` 契约。
- 默认值 1（`PreDownloadPolicy.defaultCount`），保留原有「预取下一章」行为；设为 0 关闭预取。
- 设置全局生效（`@AppStorage`），阅读器每次切章读当前值。

## TDD Route

- Mode: off
- Decision: skipped
- Strict authority: not applicable
- Test posture: post-change regression（Core 纯逻辑单测 + build + 配置中心 UI 回归）
- Reason: 预取索引计算是纯逻辑可先单测；项目 TDD off。
- Verification: `swift test --filter PreDownloadPolicy`；`xcodegen generate && xcodebuild build`；`xcodebuild test -only-testing:LegadoUITests/LegadoUITests/testConfigSettings`。

## Scope Check

- **Fact**：`prefetchNextChapter` 现只取 `chapters[currentIndex+1]` 一章。
- **Assumption**：预取章数是一个全局配置；越界自动忽略；已缓存章节跳过。
- **Unknown**：无。
- **Decision**：code-change。

### Change Necessity
- User-visible need: Android 可配置预下载章数，iOS 固定 1。
- No-change option: 无。
- Why code change necessary: 需读配置 + 泛化预取循环。
- Minimum change boundary: `PreDownloadPolicy`（Core）+ `prefetchNextChapter`（App）+ 配置 UI。
- Decision: code-change

### Existence Check
- New surface: `PreDownloadPolicy`（Core 纯逻辑，仿 `ShelfAutoRefreshPolicy`）。
- Reuse candidate: 复用 `WebBook.getContentAwait`/`contentStore.save`。
- Decision: add-with-proof（规格 B1/S3 指定）。

### Architecture Integrity Lens
- Invariant: 预取入口 = `prefetchNextChapter`；是否预取/预取哪几章由 `PreDownloadPolicy` 决定。
- Canonical owner: `PreDownloadPolicy`（索引）+ `ReaderContainerView`（执行）。
- Verdict: pass

### Plan Pressure Test
- Owner/contract: 不改 WebBook/仓库；默认 1 保持原行为。
- Verification: Core 单测 + build + 配置中心 UI。
- Result: proceed

## Tasks（已实施）

### S3-1 Core `PreDownloadPolicy`
- `clampCount(_:)`：0..10 夹紧；`nextIndices(currentIndex:chapterCount:count:)`：返回接下来要预取的章节索引（越界忽略）。
- `PreDownloadPolicyTests`：默认取 1 / 多章到界 / 末章空 / 0 与负数关闭 / 夹紧上限（5 用例）。

### S3-2 App 泛化预取
- `ReaderContainerView.prefetchNextChapter()`：读 `pre_download_chapter_count`（默认 1），按 `PreDownloadPolicy.nextIndices` 取索引，逐章 `prefetch(_:)`（写缓存），已缓存跳过。
- `ConfigSettingsView`：「阅读器默认」Section 加「预下载章数」Stepper（0–10，默认 1）。

## Risks / Rollback

- 单切片一次提交。
- 增大预取章数会加大网络并发与缓存占用；默认 1 不改变行为；用户显式调大才生效。

## Retirement / Self-Review

- 无旧路径退役；原「只预取下一章」逻辑被超集替换（默认 1 等价）。
- `BookExporter`/`WebBook`/仓库未改；配置 UI 加在既有「阅读器默认」Section，未破坏既有项。
