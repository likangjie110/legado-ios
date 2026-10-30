# 17 书源兼容性矩阵（规则能力 / 字段消费 / 回归样本）

> 状态：已核实（2026-10-22，基于当前工作区源码与 `swift test`）
> 来源：`Sources/LegadoCore/Engine/`、`Sources/LegadoCore/WebBook/`、`App/`、`Tests/LegadoCoreTests/BookSourceCompatibilityTests.swift` 等
> 维护：消费/新增书源字段或规则模式后同批更新矩阵与回归样本；映射表见根目录 `AGENTS.md`。

## 1. 口径

- **支持**：有代码消费、有自动化回归（或等价纯逻辑测试）。
- **部分支持**：主路径可用，但存在明确边界（仅内联脚本、仅 App 注入、仅部分规则字段等）。
- **不支持**：字段/模式可导入导出但不参与运行，或明确返回空。
- 本矩阵描述**当前实现**；真实书源在线回归尚未纳入自动化，样本以本地 fixture/mock 为准。

## 2. 规则能力矩阵

| 能力 | 级别 | 说明与锚点 | 回归样本 |
|---|---|---|---|
| 搜索 / 发现 / 详情 / 目录 / 正文 / 媒体 | 支持 | `WebBook.searchBookAwait`、`exploreBookAwait`、`getBookInfoAwait`、`getChapterListResultAwait`、`getContentAwait`、`getMediaContentAwait`（`Sources/LegadoCore/WebBook/WebBook.swift:69-296`） | `WebBookTests`、`WebBookFixTests`、`KuwoRuleTests`、`MediaTypeAndContentRuleTests` |
| 默认 / JSON / XPath / 正则 / JS 规则 | 支持 | `AnalyzeRule` 按 `Mode` 分派（`AnalyzeRule.swift:307-343`） | `EngineRuleTests`、`EngineXPathTests`、`EngineJsoupAndScriptTests` |
| 列表规则模板 `{{...}}` / `@get:` / `$n` | 支持 | `getElements` 先 `makeUpRule`（`AnalyzeRule.swift:278-303`，模板调用 `:287`） | `BookSourceCompatibilityTests/listRuleTemplateIsExpandedBeforeDispatch` |
| 规则级 `@js:` / `<js>…</js>` | 支持 | `splitSourceRule` 切分后 `evalJS`（`AnalyzeRule.swift:408-424`、`:347-357`） | `WebBookFixTests/loginCheckJsRuns`、`formatJsTitles` |
| URL 级 `webView` / `webJs` 选项 | 部分支持 | 需 App 注入 `WebJsExecutor`；Core 无执行器时返回 `code=-7` 空 body（`AnalyzeUrl.swift:291-305`、`WebBook.swift:13-14`） | `WebBookFixTests/webJsWiring` |
| 规则级 `@webjs:` | 不支持（可诊断） | 分派返回 nil 并调用 `source.log` 输出 “规则级 @webjs 暂不支持”（`AnalyzeRule.swift:326`、`:344`、`:353-357`）；AnalyzeRule 为同步 API，无法安全驱动 WKWebView | `RuleAnalyzerSafetyTests/ruleLevelWebJsReportsUnsupportedDiagnostic` |
| 失衡规则（未闭合 `[]`/`()`） | 支持（容错） | `RuleAnalyzer` 记录 `parseError`、剩余文本作为末段规则返回，不崩溃（`RuleAnalyzer.swift:20-26`、`:205-211`、`:256-262`） | `RuleAnalyzerSafetyTests/unbalancedFilterReportsErrorInsteadOfCrashing` |
| 空内容 / 空规则 | 支持（容错） | `setContent(nil)` 按空内容处理（`AnalyzeRule.swift:82-91`）；`RegexAnalyzer` 空规则返回空（`RegexAnalyzer.swift:12`、`:27`） | `RuleAnalyzerSafetyTests/setContentNilIsSafeAndReadsEmpty`、`templateRuleExpandingToEmptyDoesNotCrash` |
| 目录多页 `nextTocUrl` | 支持 | `maxTocPages = 20`，跨页索引连续、URL 去重、成环停止、`truncated` 标记（`WebBook.swift:142-213`） | `WebBookTocPaginationTests` |

## 3. 书源字段消费矩阵

| 字段 | 级别 | 说明与锚点 |
|---|---|---|
| `bookSourceUrl` / `bookSourceName` / `bookSourceGroup` / `enabled` / `customOrder` | 支持 | 仓库与 UI 主流程；见 `03-webbook.md`、`12-app-ui-core.md` |
| `bookUrlPattern` | 支持 | `WebBook.matchSource`（`WebBook.swift:60-65`） |
| `searchUrl` / `ruleSearch` / `exploreUrl` / `ruleExplore` / `ruleBookInfo` / `ruleToc` / `ruleContent` | 支持 | 各 analyze 链路（`WebBook.swift:69-292`、`:364-383`、`:419-480`、`:484-535`、`:544-572`） |
| `header` | 支持 | JSON 请求头应用到 AnalyzeUrl（`WebBook.swift:354-373`）与 `java.ajax/connect`（`DefaultJavaSourceBridge.swift:21-88`）；登录 Cookie 优先覆盖 |
| `jsLib` | 支持（内联/远程） | 内联脚本在任意规则 JS 前求值；`http(s)://` 远程脚本由 `prepareRemoteJsLib` 异步预取（携带 source.header/Cookie）并按 URL 缓存在 bridge（`WebBook.swift:338-346`、`:375-391`）；抓取/求值失败静默跳过，本地文件路径不支持 | `BookSourceCompatibilityTests/jsLibFunctionsAreAvailableInRuleJS`、`remoteJsLibIsFetchedBeforeRuleJS` |
| `loginUrl` / `loginUi` | 部分支持 | App 登录页与 Cookie 抓取（`12-app-ui-core.md`），Core 不自动登录 |
| `loginCheckJs` | 部分支持 | 仅搜索/发现/详情调用，且 JS 返回 `StrResponse` 才替换响应（`WebBook.swift:430-442`） |
| `coverRule` | 支持 | 封面规则优先于标准 coverUrl（`WebBook.swift:526-537`、`:697-709`） |
| `coverDecodeJs` | 不支持 | 字段可导入导出，运行未消费 |
| `enabledCookieJar` | 不支持 | Cookie 注入不检查该开关（`WebBook.swift:351-357`） |
| `concurrentRate` | 不支持 | 未参与并发/限速 |
| `bookSourceComment` / `variableComment` | 支持（展示） | 编辑页展示，不参与解析 |
| `ruleReview` | 部分支持 | 模型与编辑存在；阅读主链路未消费 |
| `ContentRule`：`content` / `subContent` | 支持 | 正文与媒体弹幕/歌词（`WebBook.swift:663-691`、`:241-296`） |
| `ContentRule`：`title` / `nextContentUrl` / `sourceRegex` / `replaceRegex` / `imageStyle` / `imageDecode` / `payAction` / `callBackJs` | 部分支持/不支持 | 字段建模可导入导出；主链路仅 `content/subContent` 与替换净化（`ContentProcessor`）有消费，其余未见运行消费 |
| `ruleToc.formatJs` | 支持 | 逐章求值 `gInt/index/title`（`WebBook.swift:632-646`） |

## 4. 回归样本与后续

- 本地回归：`BookSourceCompatibilityTests`（列表模板、header→AnalyzeUrl、header→java.ajax、内联/远程 jsLib、非法 header JSON 容错）、`WebBookFixTests`（loginCheckJs、bridge 持久化、init、formatJs、webJs）、`KuwoRuleTests`、`WebBookTocPaginationTests`、`RuleAnalyzerSafetyTests`。
- 内置真实书源回归：`DefaultBookSourceRegressionTests` 读取随包发布的 `defaultBookSources.json`（真实听书源「消消乐听书」），固定网络响应后跑通搜索（`ruleSearch` 含 `@js:`/`@put`/URL 选项）与目录（`ruleToc.chapterUrl` 内嵌 `{{...}}` + java 桥状态），并校验规则 JSON 可解码、header 合法。
- 真实站点在线回归：`testNetworkImportEndToEnd`（公共书源列表镜像导入）与 `testSearchResultsEndToEnd`（多源真实搜索）本机均通过；默认听书源的登录态/目录/音频播放仍需真实账号手动验证。
- 矩阵更新规则：新增字段消费时同时补测试并更新本表；仅导入导出不改变级别。

## 5. 关键锚点

- `Sources/LegadoCore/Engine/AnalyzeRule.swift:278` — `getElements`（列表模板）
- `AnalyzeRule.swift:322` — 规则级 webJs 返回 nil 并诊断
- `Sources/LegadoCore/Engine/RuleAnalyzer.swift:207` — 不平衡容错
- `Sources/LegadoCore/WebBook/WebBook.swift:142` — 目录分页上限/结果
- `WebBook.swift:328` — `makeEngine`（header/jsLib 内联+远程）
- `WebBook.swift:354` — `makeAnalyzeUrl`（header/Cookie）
- `WebBook.swift:375` — `prepareRemoteJsLib`（异步预取）
- `Sources/LegadoCore/Engine/DefaultJavaSourceBridge.swift:21` — `defaultHeaders`
- `Tests/LegadoCoreTests/BookSourceCompatibilityTests.swift:33` — 兼容性回归套件
- `Tests/LegadoCoreTests/DefaultBookSourceRegressionTests.swift:30` — 内置真实书源回归
