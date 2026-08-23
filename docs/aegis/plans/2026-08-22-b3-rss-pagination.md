# Batch B · B3：RSS 分页加载

## Goal

为 RSS 文章列表（`RssArticlesView` / Android `分页加载`）补「加载更多」：抓取标准 feed 的 `<link rel="next">`（Atom / RSS）翻页，滚动/点按钮追加下一页文章，去重合并。

> 范围说明：`RssFetcher` v1 只解析标准 RSS 2.0 / Atom（既有注释「自定义规则源走后续阶段」），故分页也按标准 `<link rel="next">` 实现；Android 的 `ruleNextPage` 自定义规则解析留作后续。

## Architecture / Tech Stack

- Core：`Sources/LegadoCore/Rss/RssFetcher.swift`（加 `fetchPage` / `nextPageLink` / `firstMatch`）。
- App：`App/Views/RssViews.swift`（`RssArticlesView`：`fetchCategory` 改用 `fetchPage`，新增 `loadMore` + 「加载更多」行）。
- 测试：`Tests/LegadoCoreTests/RssPaginationTests.swift`（纯字符串解析，无网络）。

## Baseline / Authority Refs

- `docs/gap-analysis.md` 3.4 RSS「分页加载」
- `docs/aegis/plans/2026-08-22-unfinished-backlog-roadmap.md` B3
- `Sources/LegadoCore/Rss/RssFetcher.swift`（既有标准格式解析）
- `App/Views/RssViews.swift`（`RssArticlesView` 既有分类 Tab / 布局切换）

## Compatibility Boundary

- 不改 `RssSource` / `RssArticle` 模型；不改 `RssRepository`；不改既有分类 Tab / 布局切换。
- 只新增标准 feed 分页路径；无 `<link rel="next">` 的源行为不变（不出现「加载更多」）。
- 自定义 `ruleNextPage` 规则解析（Android）不实现，留后续。

## TDD Route

- Mode: off
- Decision: skipped
- Strict authority: not applicable
- Test posture: post-change regression（Core 解析单测 + build + 既有 RSS UI 测试）
- Reason: `nextPageLink` 为纯字符串解析可先单测；项目 TDD off，按最小改动 + 单测 + 回归处理。
- Verification: `swift test --filter RssPagination`；`xcodegen generate && xcodebuild build`；`xcodebuild test -only-testing:LegadoUITests/LegadoUITests/testRSSSourcesAndArticles`。

## Scope Check

- **Fact**：`fetchCategory` 原只抓单页；`RssFetcher.fetch` 无翻页；`RssSource` 有 `ruleNextPage` 字段但 RssFetcher v1 不走自定义规则。
- **Assumption**：分页按标准 `<link rel="next">`；同一分类文章去重合并（primary key origin+link 已去重）。
- **Unknown**：无。
- **Decision**：code-change。

### Change Necessity
- User-visible need: Android 支持 RSS 分页加载，iOS 只抓首页。
- No-change option: 无。
- Why code change necessary: 需 Core 翻页解析 + App 加载更多接线。
- Minimum change boundary: `RssFetcher`（+2 方法）+ `RssArticlesView`（+状态/接口/行）。
- Decision: code-change

### Existence Check
- New surface: `nextPageLink`/`fetchPage`（`RssFetcher` 内，复用既有 owner）；无新类。
- Reuse candidate: `RssFetcher.fetch`（单页）与 `parse`（复用）；`BookSourceImporter.fetchText`（复用）。
- Decision: reuse-existing

### Architecture Integrity Lens
- Invariant: 翻页归一点 = `RssFetcher`；App 只做「把文章写库 + 记住下一页」。
- Canonical owner: `RssFetcher`（解析）+ `RssRepository`（持久化）。
- Responsibility overlap: 无。
- Verdict: pass

### Plan Pressure Test
- Owner/contract/retirement: 不加新 owner；不改模型/仓库。
- Verification: Core 单测 + build + 既有 RSS UI 测试。
- Executability: Core + 单视图改动，清晰。
- Result: proceed

### Complexity Check
- Target files: `RssFetcher.swift`（+~30 行）、`RssArticlesView`（+~50 行）、`RssPaginationTests.swift`（~40 行）。
- Complexity: 低；`RssFetcher` 单文件加两个方法，`RssArticlesView` 加状态与一行。
- Recommendation: edit-in-place。

### Execution Readiness View
- Intent Lock: 仅 RSS 分页加载。
- Scope Fence: 标准 feed 分页；自定义 ruleNextPage 不实现；不改模型/仓库。
- Baseline Lock: gap-analysis 3.4 + RssFetcher 既有。
- Test Obligations: `swift test --filter RssPagination`；build；`testRSSSourcesAndArticles`。
- Review Gates: Core 单测全绿 + build + 既有 RSS UI 测试通过。
- Drift/Rewind: 单切片一次提交。
- Evidence: 4 条 Core 单测 + build SUCCEEDED + RSS UI 测试通过。
- Advisory Boundary: 执行前投影。

## Tasks（已实施）

### B3-1 Core：`RssFetcher` 翻页
- `fetchPage(url:client:)`：抓一页文本 → `parse` + `nextPageLink` → 返回 `([RssArticle], String?)`。
- `nextPageLink(from:)`：匹配 `<atom:link rel="next" href>` / `<link rel="next" href>`（属性顺序不限，4 个正则）。
- `firstMatch(_:in:)` 私有 helper。
- `RssPaginationTests`：Atom / RSS / href-before-rel / 无 next → nil（4 用例）。

### B3-2 App：`RssArticlesView` 分页加载
- 状态：`nextPageURL: String?`、`loadingMore: Bool`。
- `fetchCategory(url:)`：改用 `fetchPage`，开头 `nextPageURL = nil`、`loadingMore = false`；写库前 `deleteArticles(origin:sort:)`；末尾 `nextPageURL = next`。
- `loadMore()`：若 `nextPageURL` 存在且未在加载，抓下一页、写库（append，去重由主键承担）、更新 `nextPageURL`。
- `loadMoreRow`：列表 `List` 与网格 `LazyVGrid` 底部各加一个「加载更多」按钮（带 `ProgressView` 加载态，accessibilityLabel「加载更多」）。

## Risks / Rollback

- 单切片一次提交。
- 分页依赖标准 `<link rel="next">`；大量源无此标签，只会加载首页（行为不变）。
- 自动加载受限于列表当前高度（按钮式触发），网络失败会把 `nextPageURL` 清空，需下拉刷新重来。

## Retirement

- 无旧路径退役；`RssFetcher.fetch`（单页）保留，`fetchPage` 是超集。
- 无 ADR 信号。

## Self-Review

- Spec coverage：gap-analysis 3.4「分页加载」→ B3-1/B3-2；分类 Tab / 布局切换未动。
- Placeholder scan：无 TBD/TODO。
- Type consistency：`fetchPage` 返回元组与 App 使用一致；`nextPageLink` 返回 `String?`。
- Compatibility：标准 feed 分页，无 next 行为不变；不改模型/仓库。
- Verification：每任务列精确命令。
