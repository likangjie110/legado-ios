# 08 RSS（抓取 / 导入 / URL 过滤 / 分类）

> 状态：已核实（2026-10-22，基于当前工作区源码）
> 来源：`Sources/LegadoCore/Rss/`（4 文件、约 306 行）；`Tests/LegadoCoreTests/Rss*Tests.swift`
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 职责与边界

RSS 源抓取与解析、源导入、正文 URL 黑白名单、分类解析。Core 层只处理数据，UI 在 `App/Views/RssViews.swift` / `RssEditViews.swift`（见 `12-app-ui-core.md`）。

## 2. RssFetcher

- 经 `BookSourceImporter.fetchText` 抓取（`Sources/LegadoCore/Rss/RssFetcher.swift:8-19`；`Sources/LegadoCore/WebBook/BookSourceImporter.swift:197`）。
- 正则解析 RSS2 `item` / Atom `entry`（`RssFetcher.swift:36-56`），link 优先 `href`（`:98-106`），处理 CDATA 与 HTML 实体（`:84-95`、`:109-129`），按 `link|title` 去重（`:53`），`order` 为合并序号。
- 分页仅识别标准 `rel="next"`（4 种属性顺序，`:22-33`），相对链接不解析。
- 注释明确的 v1 边界：`ruleArticles`/`ruleNextPage` 未实现（`RssFetcher.swift:4`、`:14`）。

## 3. RssSourceImporter

- 支持数组/单对象，`sourceUrl` 必填，仅映射 `rule*`/`searchUrl` 等子集（`RssSourceImporter.swift:18-34`）。
- 被 `Sources/LegadoCore/WebBook/ImportService.swift:30`、`App/DI/Container.swift:447`、`App/WebServerController.swift:216` 使用。

## 4. RssUrlFilter

- 黑名单优先，白名单空则放行；裸域精确 + 子域，`*.` 仅匹配 host，含 `://` 按完整 URL 前缀；nil URL 拒绝（`Sources/LegadoCore/Rss/RssUrlFilter.swift:47-99`）。
- 仅主框架导航生效（`App/Views/RssViews.swift:587-604`），子资源需 `WKContentRuleList`。
- 复审修复记录：通配规则仅按 host 判定，不再对完整 URL 做未锚定子串匹配（`docs/roadmap.md` 2026-08-24 条目）。

## 5. RssSortResolver

- JSON 对象 → 多分类；空 → 源 URL；单 URL → 「全部」；JS 动态分类未移植（`RssSortResolver.swift:20-34`、`:10`）。
- `sortUrl` 无导入/编辑入口（`RssSourceImporter.swift:23-32`；`App/Views/RssEditViews.swift:10-24`、`:84-94`），多分类实际不可达。

## 6. 依赖与数据模型

- 模型/仓库：`Sources/LegadoCore/Data/Records/Rss.swift:5`、`:147`；`Sources/LegadoCore/Data/Repositories/RssRepository.swift:33`、`:57`。
- `RssRepository.replaceArticles(origin:sort:articles:)` 在单事务内按固定分类删除+写入（`RssRepository.swift:83-94`）；`allArticles(origin:sort:)` 供分类读取/测试（`:62-69`）。App 刷新用请求代次 + 固定 sort 防止慢请求写错分类（`App/Views/RssViews.swift:347-399`）。
- 抓取复用 WebBook 的文本获取能力；无反向依赖。

## 7. 当前状态与限制

- 正文仅用 content/description 纯文本，`ruleContent` 不参与（`App/Views/RssViews.swift:452-461`）。
- 源 `header` 未用于抓取。
- 分页只认 `rel="next"`，相对链接不解析；`ruleArticles`/`ruleNextPage` v1 未实现。
- JS 动态分类留 v2；`sortUrl` 无 UI 入口。

## 8. 测试覆盖

- `RssFetcherTests.swift:6`、`RssPaginationTests.swift:5`、`RssSourceImporterTests.swift:6`、`RssUrlFilterTests.swift:5`、`RssSortResolverTests.swift:6`、`RssArticleReplaceTests.swift:6`（分类事务替换隔离）。
- 未覆盖真实网络抓取与相对分页链接。

## 9. 关键锚点

- `Sources/LegadoCore/Rss/RssFetcher.swift:22` — `rel=next` 分页提取
- `RssFetcher.swift:36` — RSS2/Atom 解析与去重
- `Sources/LegadoCore/Rss/RssSourceImporter.swift:18` — 源字段子集映射
- `Sources/LegadoCore/Rss/RssUrlFilter.swift:47` — 黑白名单放行决策
- `Sources/LegadoCore/Rss/RssSortResolver.swift:20` — `sortUrl` 分类解析
- `Sources/LegadoCore/WebBook/BookSourceImporter.swift:197` — RSS 抓取复用的 `fetchText`
