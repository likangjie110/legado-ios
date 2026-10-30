# 第二阶段 UX 优化方案（搜索/漫画/导入）

> 2026-08-08 排查。范围：书源导入、书籍搜索、书籍阅读、漫画搜索、漫画查看、搜索异步。
> 核心诉求：搜索异步递增加载——每源完成立即显示结果，而非全部源完成才展示。
> 本文为方案，未实施；每项标注现状证据（文件）与改动建议。

## 1. 现状排查

### 1.1 书源导入体验

| 现状 | 问题 | 证据 |
|------|------|------|
| 网络导入：7 个 CDN 镜像 + 自定义地址，**用户手动逐个点** | 镜像失效时用户不知该点哪个，逐个试错体验差；无"自动选可用镜像" | `BookSourceImportViews.swift`（`NetworkImportView` 镜像列表） |
| 导入无预览，直接写库 | 导入前看不到将导入哪些源/是否更新，误导入不可控 | `BookSourceImporter.swift`（`importFromNetwork` 解析后直接 `importFromJSON` 入库） |
| 结果仅 toast 数字（新增/更新） | 无明细（哪些源新增/更新/重复跳过） | `SourceManagementView.swift`（`toastMessage = "已导入 N 个书源…"`） |
| 二维码/粘贴/文件导入流程完整 | —（相机+相册兜底已做） | `BookSourceImportViews.swift` |

### 1.2 书籍搜索体验

| 现状 | 问题 | 证据 |
|------|------|------|
| 回车触发 → `WebBookSearch.searchAll` 并发 6-12 源 → **等全部完成**才返回 `Summary` | 慢源拖死整体（单源超时可 30s+），用户全程只见"搜索中…"转圈 | `WebBookSearch.swift:49`（`withTaskGroup` 聚合）、`SearchView.swift`（一次性 `results = summary.results`） |
| 搜索中无进度 | 不知道已完成几源、还有几个在搜 | `SearchView.swift`（仅 `ProgressView("搜索中…")`） |
| 无取消按钮 | 慢搜索无法中止 | `SearchView.swift` |
| 失败源仅最终 notice | 无法重试单个失败源 | `SearchView.swift`（`noticeMessage = "N/M 个书源失败"`） |
| 结果行无来源标识 | 多源结果混排，不知道结果来自哪个书源 | `SearchView.swift`（`SearchResultRow` 无 originName） |

### 1.3 书籍阅读体验（P0-P2 已优化部分）

已完成：失败重试、单页切章、页码、书签、切章遮罩、工具栏 Menu、夜间、TTS 时序、图片缓存。
剩余可优化：

| 现状 | 问题 | 证据 |
|------|------|------|
| 进度只存章索引 `durChapterIndex` | 退出重进回到章首，**页内位置不保存**（`durChapterPos` 未用） | `ReaderContainerView.swift`（`saveProgress` 仅存索引） |
| 字号仅滑块 | 无快捷预设（小/中/大） | `ReaderView.swift`（`ReaderSettingsView` Slider） |
| 无亮度调节/屏幕常亮 | 夜间阅读无亮度控制、阅读中可能熄屏 | `ReaderView.swift` |
| 网络书无下一章预加载 | 切章串行拉取，慢网络下等待明显 | `ReaderContainerView.swift`（`loadContent` 单章） |

### 1.4 漫画搜索体验

| 现状 | 问题 | 证据 |
|------|------|------|
| 漫画结果（type=2）与文字书混在文字列表 | 漫画核心信息是封面，48×64 缩略图过小；无网格浏览；无类型标识 | `SearchView.swift`（`SearchResultRow`）、`SearchBook.type` |
| 无来源/类型区分 | 混排难分辨 | 同上 |

### 1.5 漫画查看体验

| 现状 | 问题 | 证据 |
|------|------|------|
| 进页自动加载第一章，`imageURLs` 非空后目录列表消失 | **无目录切换**——看完第一章想选章只能退出重进 | `MediaDestinationViews.swift`（`MediaMangaView`） |
| 无章节进度/上一章下一章 | 长漫画无法导航 | 同上 |
| 图片失败仅灰块 | 无重试 | 同上（`CachedRemoteImage` failure 占位） |
| 无图片点击放大 | 细节看不清 | 同上 |
| 无下一章预加载 | 连续阅读等待明显 | 同上 |

### 1.6 搜索异步（贯穿 2/4 的核心）

`WebBookSearch.searchAll` 是**聚合式**：`withTaskGroup` 收集全部源结果后一次性返回 `Summary`。
异步递增需要一个**流式 API**：每个源完成即产出该源结果，UI 增量追加。

## 2. 优化方案

### P0-A 搜索异步递增加载（核心，先做）✅ 已完成（2026-08-08）

> 实施记录：`Sources/LegadoCore/WebBook/WebBookSearch.swift` 新增 `searchStream`（每源 yield + 取消传播）；`App/Views/SearchView.swift` 改增量消费（进度条"已完成 X/N 源 · 已找到 M 本"、取消按钮、`bookUrl` 去重、结果行来源标签）；`Tests/LegadoCoreTests/WebBookSearchTests.swift` 新增 3 个测试（每源 yield/消费者去重/提前终止）。`searchAll` 保留兼容。

**Core：`WebBookSearch` 新增流式 API**
```swift
/// 多源搜索流：每完成一个源 yield 一次 SourceResult，全部完成 finish()
public static func searchStream(
    sources: [BookSource],
    key: String,
    concurrency: Int = 6,
    context: WebBook.Context = .init()
) async -> AsyncStream<SourceResult>
```
- 复用现有 `withTaskGroup` 有界并发调度（6，避免打爆站点），每 `group.next()` 到一个结果立即 `continuation.yield`。
- 任务取消：`withTaskCancellationHandler` / `group` 的取消检查，`Task.isCancelled` 时 `continuation.finish()`（避免取消后仍发请求）。
- 保留 `searchAll`（改为基于 stream 聚合，兼容既有调用与测试）。

**App：`SearchView` 消费流**
- 状态：`results`（去重 append，`bookUrl` seen set）、`completedSources/totalSources`、`sourceStatus: [String: SourceStatus]`（等待/成功 N/失败）、`searchTask: Task?`（支持取消）。
- UI：
  - 顶部搜索进度条：`已完成 X/N 源 · 已找到 M 本`，可点击"取消"。
  - 结果按**到达顺序**增量插入（或按源分组小标题），行内加**来源标签**（originName）。
  - 失败源底部汇总，每项可"重试"（单独重搜该源并追加）。
  - 全部失败/无结果 → 空态（现有）。
- 复用 `@AppStorage("search_concurrency")`。

### P1-B 书籍搜索增强 ✅ 已完成（2026-08-08）

> 实施记录：结果行来源标签（P0-A 一并完成）；本轮补**搜索历史"清空"按钮**（Section header）+ **失败书源明细列表与单源重试**（`SearchView`：记录失败源名，`retrySource` 对单源重跑 `searchStream` 并追加去重结果）。

### 漫画打磨项 ✅ 已完成（2026-08-08）

> 实施记录：
> - `CachedRemoteImage` content 闭包新增 `retry` 回调（`reloadToken` 驱动重载），4 处调用点同步（封面/漫画×2/网格）。
> - `MediaMangaView`：单图失败可点击重试（"加载失败，点击重试"）；点击图片全屏放大查看器（`MangaImageViewer`：黑底 + 双指缩放 + 双击缩放 + 关闭）；加载完成后预取下一章内容。
> - 剩余可选：发现页（ExploreSourceView）漫画网格化（单源列表，收益低于搜索页，暂缓）。

- 结果行：来源标签 + 类型角标（漫画/音频/视频，按 `type` 位）。
- 搜索历史支持"清空全部"。
- 取消后显示"已取消"状态而非空态。

### P1-C 漫画搜索体验 ✅ 已完成（2026-08-08）

> 实施记录：`App/Views/SearchView.swift` 结果按 `type` 分流——漫画（type==2）走 **3 列 `LazyVGrid` 封面网格**（`ComicGridCell`：大封面+书名+来源），文字书保持列表；增量流复用 P0-A。
> type 语义核对：项目 v1 直接映射（文本 0/音频 1/图片 2/视频 3，见 `Rules.swift:getBookType` 注释），非 Android 位掩码，`type == 2` 判断安全。
> 发现页（ExploreSourceView）漫画网格化留待后续（单源列表，收益低于搜索页）。

### P1-D 漫画查看体验 ✅ 已完成（2026-08-08）

> 实施记录：`App/Views/Media/MediaDestinationViews.swift` 的 `MediaMangaView` 改造——
> 目录弹层（`MangaTOCView`，当前章高亮）、图片态工具栏"目录/上一章/下一章"、章节标题条、章节加载态、
> 章节进度保存（`durChapterIndex/durChapterTitle`）。
> **顺带修复缺口**：`loadImages` 原只读缓存，网络漫画书无缓存时图片地址永为空（看不了图）——现增加
> `WebBook.getContentAwait` 拉取章节内容（图片地址文本）并写缓存兜底。
> 待后续：单图失败重试、图片点击放大、下一章预加载（`CachedRemoteImage` 需先支持外部重试触发）。

- 搜索/发现结果按类型分流：`type` 漫画位 → **网格封面流**（3 列大封面 + 书名 + 来源，点击进详情）；文字书保持列表。
- 增量逻辑复用 P0-A 的流（网格同样逐源追加）。
- 注意 `type` 语义：Android 为位掩码（bit0 音频 / bit1 漫画 / bit2 视频），当前 `ReaderDestinationView` 用 `== 1/2/3` 判断；优化前先确认位掩码语义，避免误判多类型书。

### P1-D 漫画查看体验

- **目录弹层**（复用 `TOCView` 模式）：工具栏"目录"按钮，选章加载；上一章/下一章按钮。
- 章节标题栏 + 加载状态（当前无"加载中"，目录列表与图片区切换突兀）。
- 图片失败可重试（`CachedRemoteImage` 加失败点击重试，或整页"重新加载"）。
- 图片点击放大：轻量全屏查看器（`MagnificationGesture` + 双击缩放，iOS 16 兼容）。
- 下一章预加载：当前章图片加载完后预取下一章内容写缓存。

### P1-E 书源导入体验 ✅ 已完成（2026-08-08）

> 实施记录：
> - `Sources/LegadoCore/WebBook/BookSourceImporter.swift`：拆出 `parsedFromJSON`（只解析，预览用）与 `importParsed`（入库+统计），`importFromJSON` 复用二者（行为不变）。
> - `App/Views/BookSourceImportViews.swift` `NetworkImportView`：新增**"自动导入"**按钮（自定义地址优先 + 镜像按序尝试，首个解析成功即停）；解析成功后进入**预览确认** sheet（书源清单 + 新增/更新标记 + 确认导入/取消），确认后入库。
> - `Tests/LegadoUITests/LegadoUITests.swift` `importViaNetworkMirrors`：镜像点击后加预览确认步骤。
> - 结果明细：沿用现有 toast「新增 N · 更新 M」（策略为覆盖更新，无"跳过重复"概念）。
> 保留：粘贴/文件/二维码导入直接入库（用户已见内容，预览收益低）；自动导入无取消按钮（网络容错，最坏多镜像串行超时，可后续加）。

- 网络导入新增**"自动导入"**：按镜像顺序自动尝试，首个成功即停（含自定义地址优先）；保留手动镜像列表。
- **导入预览**：解析成功后（写库前）展示书源清单（名称 + 新增/更新标记 + 来源地址），用户确认后入库；避免误导入。
- 结果明细 toast：`新增 N · 更新 M · 跳过重复 K`（`BookSourceImportResult` 增加重复计数或复用现有字段）。

### P2-F 书籍阅读增强 ✅ 已完成（2026-08-08）

> 实施记录（`App/Views/Reader/ReaderView.swift`、`ReaderContainerView.swift`）：
> - **页内位置保存/恢复**：`ReaderView` 新增 `initialPage`/`onPageChange`；翻页回调 → 容器维护 `currentPage`，`saveProgress` 写入 `durChapterPos`，离开阅读器/切章前保存；进入时恢复上次页码。
> - **顺带修复既有 bug**：`ReaderView` 无 `onChange(of: content)`——切章后分页不重算，会拿旧章分页偏移切新章内容（空白/错位）。现 content 变化时重算分页并回到本章起始页。
> - **字号快捷预设**（小/中/大/特大）+ **亮度滑杆**（`UIScreen.brightness`）+ **"阅读时保持屏幕常亮"**开关（`isIdleTimerDisabled`，离开阅读器恢复）。
> - **下一章预加载**：网络书正文加载成功后预取下一章写入缓存（`prefetchNextChapter`），连续阅读不卡顿。

- **保存/恢复页内位置**：翻页更新 `book.durChapterPos = currentPage`，进入时恢复页码（`PageLayoutEngine` 页码即分页 index，改动小、收益明确）。
- 字号快捷预设（小/中/大/特大）+ 亮度滑杆 + "阅读时保持屏幕常亮"开关（`UIApplication.shared.isIdleTimerDisabled`）。
- 下一章预加载（网络书切章后预取下一章正文写缓存）。

## 3. 执行顺序与验证

1. **P0-A**（搜索流式 API + SearchView 增量）→ 核心诉求，先行。
2. P1-C（漫画网格搜索）→ 依赖 P0-A。
3. P1-D（漫画查看）→ 独立。
4. P1-E（书源导入）→ 独立。
5. P2-F（阅读增强）→ 收尾。

每步验证：`swift test`（Core 层，searchStream 单测：增量顺序/去重/取消）→ `xcodebuild build` → 相关 UITest 回归。

## 4. 注意事项

- **iOS 16 兼容**：网格用 `LazyVGrid`，放大查看器用 UIKit 手势，均可用；不用 iOS 17 API。
- **AsyncStream 取消**：搜索 Task 取消须停止 yield 并尽量中断进行中的请求；`searchStream` 需处理 `Task.isCancelled`。
- **UITest 适配**：搜索 UI 变化（进度/来源标签/取消）后检查 `testSearchResultsEndToEnd`（目前只等"加入书架"按钮，大概率兼容）；新增"自动导入"按钮不改现有镜像路径，避免 `importViaNetworkMirrors` 辅助失效。
- **type 位掩码**：漫画/音频/视频判断改为位运算前，先核对 Android `BookType` 语义，防止多类型书误路由。
- **去重策略**：增量去重按 `bookUrl` 保留首个命中；若同一书多源命中，可在行内显示"多源"或来源切换（暂缓，先保留首个）。
- **范围纪律**：搜索取消/进度是本次核心；图片缩放查看器、亮度/常亮属增强，按 P2 节奏推进，避免单轮 diff 过大。
