# 08 RSS（抓取 / 导入 / URL 过滤 / 子资源规则 / 分类 / 布局）

> 状态：已核实（2026-12-22，基于当前工作区源码）
> 来源：`Sources/LegadoCore/Rss/`（6 文件、约 565 行）；`Tests/LegadoCoreTests/Rss*Tests.swift`
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 职责与边界

RSS 源抓取与解析、源导入、正文 URL 黑白名单（导航级 + 子资源级）、分类解析、文章布局映射。Core 层只处理数据与纯映射，UI 在 `App/Views/RssViews.swift` / `App/Views/RssArticleWebView.swift` / `RssEditViews.swift`（见 `12-app-ui-core.md`）。

## 2. RssFetcher

- 经 `BookSourceImporter.fetchText` 抓取（`Sources/LegadoCore/Rss/RssFetcher.swift:8-19`；`Sources/LegadoCore/WebBook/BookSourceImporter.swift:197`）。
- 正则解析 RSS2 `item` / Atom `entry`（`RssFetcher.swift:36-57`），link 优先 `href`（`:120-128`），处理 CDATA 与 HTML 实体（`:106-117`、`:131-151`），按 `link|title` 去重（`:54`），`order` 为合并序号。
- 分页仅识别标准 `rel="next"`（4 种属性顺序，`:22-33`），相对链接不解析。
- 封面图（样式 1/3 用）：`imageURL(in:)` 依次取 `media:thumbnail`、`itunes:image`、图片型 `media:content`、图片型 `enclosure`、item 内首个 `<img src>`（`RssFetcher.swift:64`）；只取绝对地址，音频/视频 `enclosure` 不算封面。
- 注释明确的 v1 边界：`ruleArticles`/`ruleNextPage`/`ruleImage` 未实现（`RssFetcher.swift:4`、`:15`），封面走上面这套标准字段推断。

## 3. RssSourceImporter

- 支持数组/单对象，`sourceUrl` 必填，仅映射 `rule*`/`searchUrl` 等子集（`RssSourceImporter.swift:18-34`）。
- 被 `Sources/LegadoCore/WebBook/ImportService.swift:30`、`App/DI/Container.swift:458`、`App/WebServerController.swift:216` 使用。

## 4. RssUrlFilter（导航级）

- 黑名单优先，白名单空则放行；裸域精确 + 子域，`*.` 仅匹配 host，含 `://` 按完整 URL 前缀；nil URL 拒绝（`Sources/LegadoCore/Rss/RssUrlFilter.swift:47-99`）。
- 只覆盖主框架 / 子框架导航（`App/Views/RssArticleWebView.swift:118` 的 `decidePolicyFor`），图片、脚本、样式等子资源不触发该回调。
- 复审修复记录：通配规则仅按 host 判定，不再对完整 URL 做未锚定子串匹配（`docs/roadmap.md` 2026-08-24 条目）。

## 5. RssContentRuleList（子资源规则列表）

把同一份 `RssUrlFilter.Config` 编译成 `WKContentRuleList` 兼容 JSON，让子资源也遵守黑白名单（`Sources/LegadoCore/Rss/RssContentRuleList.swift:69`）。

- 语义与导航级一致：黑名单命中一律 block；白名单非空时 block 所有未命中项；两者皆空 → 返回 `nil`，App 不注入规则列表，退化为仅导航级过滤。
- JSON 顺序即语义（WebKit 按顺序应用动作，`ignore-previous-rules` 作废它之前的动作）：
  1. `{"url-filter":".*","resource-type":[...],"action":{"type":"block"}}` —— block 全部子资源类型；
  2. 每条白名单规则一条 `ignore-previous-rules`（命中即放行）；
  3. 每条黑名单规则一条 `block`，排在最后，保证「黑名单优先」在放行之后仍生效。
- `resource-type` 为 `image/style-sheet/script/font/raw/svg-document/media/popup`，**显式排除 `document`**：正文用 `loadHTMLString` 加载且没有真实 URL，一并 block 会白屏；文档导航仍由导航级拦截（`RssContentRuleList.swift:61`）。
- 规则是域名 / URL 前缀而非正则：逐字符转义 `.`、`+`、`*`、`?`、`(`、`)`、`[`、`]`、`{`、`}`、`^`、`$`、`\`、`|`（`RssContentRuleList.swift:163`）。host 规则锚定成 `^https?://([A-Za-z0-9._@-]*\.)?<host>[:/?#]` 与 `$` 两条，子域前缀只允许 host 字符，避免跨 `/`、`?` 把路径或 query 里的域名当日志（`:137`）。
- 无法表达的规则整条跳过，与导航级「永不命中」一致：非 ASCII 规则（URL 会被百分号编码）、无 scheme 却带路径/端口的「host 规则」（`:124`）。
- 内容指纹 `identifier(json:)`（FNV-1a 64）作编译缓存键（`:109`）；`RssUrlFilter` 的设置改动会产生新指纹。
- App 时序：WebView 创建时编译，`WKUserContentController.add(ruleList)` 完成后才 `loadHTMLString`（`App/Views/RssArticleWebView.swift:69`、`:104`）；编译失败或 2 秒超时只降级为导航级过滤，正文照常渲染（`:98`）。

## 6. RssSortResolver

- JSON 对象 → 多分类；空 → 源 URL；单 URL → 「全部」；JS 动态分类未移植（`RssSortResolver.swift:20-34`、`:10`）。
- `sortUrl` 无导入/编辑入口（`RssSourceImporter.swift:23-32`；`App/Views/RssEditViews.swift:10-24`、`:84-94`），多分类实际不可达。

## 7. 文章布局（`articleStyle`）

映射抽成 Core 纯函数 `RssArticleLayout`（`Sources/LegadoCore/Rss/RssArticleLayout.swift:19`），App 只做渲染；越界值一律回退列表：

| 样式值 | 布局 | 列数 | App 视图 |
| --- | --- | --- | --- |
| 0 | 列表（标题 + 日期） | 1 | `List`（`App/Views/RssViews.swift` 的 `list`） |
| 1 | 单列大图卡片（封面 + 标题 + 摘要） | 1 | `largeCardList`（`:268`） |
| 2 | 双列网格 | 2 | `gridList` |
| 3 | 自适应瀑布流（不等高） | 1–4（按宽度） | `waterfallList`（`:308`） |
| 4 | 三列网格 | 3 | `gridList` |

- 列数：`fixedColumnCount` 给 1/2/3（`RssArticleLayout.swift:27`）；瀑布流用 `waterfallColumns(forWidth:)`，阈值 `<340→1`、`<600→2`、`<900→3`、其余 `4`（`:41`）。
- 瀑布流分列用 `distribute(weights:columnCount:)`：按预估高度把条目放进当前最矮的一列（`:49`），App 侧的权重 = `130 + min(标题字数,40)*6 + min(摘要字数,120)*3`（`App/Views/RssViews.swift:352`）。
- 菜单写回 `RssSource.articleStyle`（`App/Views/RssViews.swift:457` 的 `layoutMenu`）；打开列表时读回并做越界回退（`RssArticleLayout.swift:19`）。

## 8. 依赖与数据模型

- 模型/仓库：`Sources/LegadoCore/Data/Records/Rss.swift:5`、`:147`；`Sources/LegadoCore/Data/Repositories/RssRepository.swift:33`、`:57`。
- `RssRepository.replaceArticles(origin:sort:articles:)` 在单事务内按固定分类删除+写入（`RssRepository.swift:83-94`）；`allArticles(origin:sort:)` 供分类读取/测试（`:62-69`）。App 刷新用请求代次 + 固定 sort 防止慢请求写错分类（`App/Views/RssViews.swift:495-516`）。
- 抓取复用 WebBook 的文本获取能力；无反向依赖。`RssContentRuleList` 只依赖 `RssUrlFilter.Config`，不 import WebKit（Core 边界）。

## 9. 当前状态与限制

- 正文仍用 content/description 纯文本转义渲染（`App/Views/RssViews.swift:620`），`ruleContent` 不参与；因此封面只能来自 §2 的标准字段推断，没有封面时卡片显示占位块。
- 规则列表在进入阅读页时编译一次：阅读页内修改过滤设置，需要重新进入才生效；不重建 WebView。
- 规则列表只作用于子资源，文档导航仍由导航级 `decidePolicyFor` 拦截；两级语义一致但不共用同一段匹配代码（导航级用 `NSRegularExpression`，子资源级用 WebKit 正则子集）。
- 源 `header` 未用于抓取；分页只认 `rel="next"`，相对链接不解析；JS 动态分类留 v2；`sortUrl` 无 UI 入口。

## 10. 测试覆盖

- `RssFetcherTests.swift`（含封面提取）、`RssPaginationTests.swift`、`RssSourceImporterTests.swift`、`RssUrlFilterTests.swift`、`RssContentRuleListTests.swift`（黑名单 / 白名单 / 组合优先级 / 空配置 / 转义与不可表达规则 / JSON 结构 / 指纹）、`RssArticleLayoutTests.swift`（5 种映射、越界回退、列数、瀑布流分列）、`RssArticleReplaceTests.swift`（分类事务替换隔离）、`RssSortResolverTests.swift`。
- 命令：`swift test --scratch-path .build-rss --filter Rss`。
- 未覆盖：真实网络抓取、相对分页链接、真实 WKWebView 中的规则列表命中（需模拟器/设备手测）。

## 11. 关键锚点

- `Sources/LegadoCore/Rss/RssFetcher.swift:22` — `rel=next` 分页提取
- `RssFetcher.swift:36` — RSS2/Atom 解析与去重
- `RssFetcher.swift:64` — 封面图推断
- `Sources/LegadoCore/Rss/RssSourceImporter.swift:18` — 源字段子集映射
- `Sources/LegadoCore/Rss/RssUrlFilter.swift:47` — 黑白名单放行决策（导航级）
- `Sources/LegadoCore/Rss/RssContentRuleList.swift:69` — 子资源规则列表生成
- `Sources/LegadoCore/Rss/RssArticleLayout.swift:19` — 样式值 → 布局映射
- `Sources/LegadoCore/Rss/RssSortResolver.swift:20` — `sortUrl` 分类解析
- `App/Views/RssArticleWebView.swift:69` — 规则列表编译并注入
- `Sources/LegadoCore/WebBook/BookSourceImporter.swift:197` — RSS 抓取复用的 `fetchText`
