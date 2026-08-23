# Batch B · B9 子计划：漫画横向分页

## Goal

给 `MediaMangaView` 增加「横向分页」阅读模式（与既有竖向自动滚动并存）：横向左右翻页浏览图片。Android `ReadManga` 支持横向分页 + 双指缩放；本切片做横向分页（放大查看器已有）。

> 范围说明：媒体功能在模拟器难自动化验证，横向分页为**渲染/交互**改动；验收以 build + 既有 `testMediaMangaDispatch` 回归为主，翻页手感为手动。

## Architecture / Tech Stack

- `App/Views/Media/MediaDestinationViews.swift` 的 `MediaMangaView`（既有竖向 `ScrollView`+`LazyVStack` + `CachedRemoteImage` + `MangaImageViewer` + `goChapter`）。
- 复用 `CachedRemoteImage`/`MangaImageViewer`，不改它们。

## Baseline / Authority Refs

- `docs/gap-analysis.md` 3.7 漫画（横向分页缺失）
- `docs/aegis/plans/2026-08-22-unfinished-backlog-roadmap.md` B9
- `App/Views/Media/MediaDestinationViews.swift`（`MediaMangaView`）

## Compatibility Boundary

- 不改 `CachedRemoteImage`/`MangaImageViewer`/章节目录/`goChapter`。
- 默认保持竖向（现有行为）；「横向」作新增模式切换。
- 增大查看器、图片缓存逻辑不动。

## TDD Route

- Mode: off / Decision: skipped / Strict authority: not applicable
- Test posture: post-change regression（build + `testMediaMangaDispatch` 回归）
- Verification: `xcodegen generate && xcodebuild build`；`xcodebuild test -only-testing:LegadoUITests/LegadoUITests/testMediaMangaDispatch`。

## Tasks

### B9-1：横向分页模式
- `MediaMangaView` 加 `@AppStorage("manga_page_mode") private var pageMode = 0`（0 竖向 / 1 横向）。
- `body` 的图片区改为：`pageMode == 1 ? horizontalPager : verticalScroll`。
- `horizontalPager`：`TabView(selection: $currentImageIndex)` + `.tabViewStyle(.page(indexDisplayMode: .never))`，`ForEach(Array(imageURLs.enumerated()), id:\.offset) { i, url in CachedRemoteImage(...).tag(i) }`；`currentImageIndex` 由滚动/点击联动；无图时显示占位。
- 工具栏（已有「自动滚动」区）加一个竖向/横向 `Picker`（`accessibilityLabel("阅读方向")`）或用 `Menu`。
- 横向模式下不显示自动滚动（竖向才有意义）；`startAutoScroll` 若在横向模式则禁用。

### B9-2：联动
- 横向翻到章末一页 → 触发 `goChapter(currentIndex+1)`（复用既有）；竖向滚动到 feed 末同理（已存在）。
- 横向模式的章内页数 = `imageURLs.count`；显示「第 N/M 页」可作页码（选加）。

## Risks / Rollback

- 单切片一次提交；`MediaMangaView` 改动尽量局部（新增 `horizontalPager`，不动既有竖向逻辑）。
- `TabView(.page)` 在 `imageURLs` 变化（切章）时需重绑定 selection（用 `currentImageIndex` 幂等置 0）。

## Retirement / Self-Review

- 无旧路径退役；竖向模式保留为默认。
- 不改 `CachedRemoteImage`/`MangaImageViewer`；复用既有 `goChapter`/`MangaImageViewer`。
