# 03 书源调度（WebBook / AnalyzeUrl / 导入与检测）

> 状态：已核实（2026-10-31，基于当前工作区源码与 R2 全量 Core 测试）
> 来源：`Sources/LegadoCore/WebBook/`（20 文件、约 2687 行）；`Tests/LegadoCoreTests/WebBook*Tests.swift`、`BookSourceImportTests.swift` 等
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 职责与边界

`WebBook/` 是 LegadoCore 的书源运行时：解析 legado 书源 JSON 规则，调度搜索、发现、详情、目录、正文，并提供导入、检测、多源聚合与书架辅助。仅依赖 Engine（AnalyzeRule/JavaScriptCore/java 桥）、Http（HttpClient）与 Data（GRDB 记录），无 UIKit；WKWebView 与登录 Cookie 经 `WebBook.Context` 注入（`WebBook.swift:10-27`）。App 层负责书源启用筛选与 UI（`App/Views/SearchView.swift:282`），Core 不判 `enabled`。

## 2. AnalyzeUrl

- `initUrl()` 顺序为 `analyzeJs → replaceKeyPageJs → analyzeUrl`（`Sources/LegadoCore/WebBook/AnalyzeUrl.swift:71-76`）。
- `@js:` / `<js>…</js>` 正则多段求值，`@result` 引用前段结果（`AnalyzeUrl.swift:79-105`）。
- `{{js}}` 经 `RuleAnalyzer.innerRule`，整数 Double 去小数（`:108-120`）；`<1,2,3>` 按 page 取第 page 项、越界取末项（`:121-136`）。
- `url,{json}` 以 `\s*,\s*(?=\{)` 切开（`:140-152`）；选项 `method/headers/body/charset/retry/type/webView/webJs/bodyJs/js`（`:157-186`），`method` 仅 GET/POST/HEAD（`:160-166`）。
- 相对 URL 用最终 URL 的 `scheme://host/` 或构造 `baseUrl` 解析，`data:` 直通（`:318-332`）。
- GET/HEAD 仅在 `charset` 非空时百分号重编码 query；POST 非 JSON/XML 且无显式 `Content-Type` 时按表单编码（`:189-201`、`:207-222`）。`charset` 只是“是否编码”开关，不做 GBK 转码；响应端才按 `charset` 解码（`Sources/LegadoCore/Http/HttpClient.swift:187-200`）。
- `getStrResponse()` 处理 POST 表单/JSON/空体；`webView`/`webJs` 先发网络请求再交执行器，无执行器返回 `code=-7` 空 body；否则可选 `bodyJs`（`AnalyzeUrl.swift:264-311`）。
- `evalJS` 注入 `java`/`source`/`result`/`baseUrl`/`page`/`key`（`:232-244`）。

## 3. WebBook 主调度

- `Context` 含 `client`/`onLog`/`webJsExecutor`/`cookieProvider`（`WebBook.swift:10-27`）；每源经 `SourceBridgeRegistry` 复用 bridge（`:328-352`），`makeEngine` 先写入 `bridge.defaultHeaders = source.header`（`:334`）并在任意规则 JS 前求值 `jsLib`（内联/远程缓存，`:338-346`）；远程脚本由 `prepareRemoteJsLib` 异步预取（`:375-391`）；`makeAnalyzeUrl` 注入 source.header 与 Cookie 头（`:354-373`）。
- 搜索：`searchUrl` 为空抛 `searchUrlEmpty`（`:84-86`）；搜索与发现都经 `loadBookList` 共享远程 jsLib 预取、bridge / engine、URL 初始化、响应登录检查和列表解析流程（`:78-129`），搜索携带 `key` 并标记 `isSearch: true`（`:87-91`），发现不携带 key 并标记 `false`（`:96-106`）。
- 发现：同一 `loadBookList` 链路；详情相对目录、封面等链接以最终响应 `finalRes.url` 为基址，书籍持久身份 `bookUrl` 保持原值（`Sources/LegadoCore/WebBook/WebBook.swift:124-128`；`Tests/LegadoCoreTests/WebBookDetailRedirectTests.swift:19`）。
- 目录：先执行 `preUpdateJs`（`:166-169`）；`tocUrl` 取 `book.tocUrl` 或 `bookUrl`；`getChapterListResultAwait` 在 `maxTocPages = 20`（`:142`）内逐页抓取，返回 `ChapterListResult { chapters, truncated }`（`:145-208`）：跨页统一重排 `chapter.index`、按 URL 去重、`nextTocUrl` 成环即停止；达到页数上限仍有 next 时 `truncated = true`。旧 `getChapterListAwait` 委托返回 chapters（`:210-217`）。next 本身是规则，对当前 body 求值（`:648-653`）。
- 正文：`getContentAwait → analyzeContentAwait`（`:222-231`、`:300-324`）；非媒体书 `subContent` 换行拼接（`:663-691`）；媒体走 `getMediaContentAwait`（`:241-296`）：直链媒体且无 content 规则直接返回（`:250-252`），无规则回退 `chapter.url`（`:254-272`），JSON 数组取首项、多行取首行（`:261-272`），`subContent` 为 http 时再拉取作弹幕/歌词（`:276-293`）。
- 列表解析：`ruleList` 前导 `-` 反转、`+` 去除；按 `bookUrl` 去重；列表为空且无 `bookUrlPattern` 时整页当详情项（`:444-502`）。`getSearchItem` 填 name/author/kind/wordCount/lastChapter/intro/bookUrl/cover，`tocUrl = bookUrl`（`:504-536`）。
- 聚合：`WebBookSearch.searchAll` 有界并发（默认 6），单源失败记 failures，按 `bookUrl` 去重（`WebBookSearch.swift:44-82`）；`searchStream` 每源增量 yield，取消经 `onTermination` 传播（`:88-126`）。`SearchResultAggregator` 按 `name|author` 分组，代表项 `originOrder` 最小，按 exact/kind/contains/other 分桶、桶内命中源数降序（`SearchResultAggregator.swift:22-24`、`:48-106`），`merge` 全量重聚（`:109-122`）。

## 4. Rules 模型

- `ruleSearch/ruleExplore/ruleBookInfo/ruleToc/ruleContent` 均以 JSON 字符串存取，getter 用 `JSONDecoder` 容错解码（`Sources/LegadoCore/WebBook/Rules.swift:176-200`、`:237-241`）。
- `BookListRule`：bookList/name/author/intro/kind/lastChapter/updateTime/bookUrl/coverUrl/wordCount（`Rules.swift:6-33`）；`SearchRule` 额外 `checkKeyWord` 并可转 `BookListRule`（`:36-71`）；`BookInfoRule` 的 `init` 经 `CodingKeys` 映射（`:74-110`）；`TocRule` 含 preUpdateJs/chapterList/chapterName/chapterUrl/formatJs/isVolume/isVip/isPay/updateTime/nextTocUrl（`:113-140`）；`ContentRule` 含 content/subContent/title/nextContentUrl/webJs/sourceRegex/replaceRegex/imageStyle/imageDecode/payAction/callBackJs（`:143-172`）。
- 消费点：列表（`WebBook.swift:444-502`）、详情（`:538`）、目录（`:603`）、正文（`:663`）。
- `getBookType`：Android 离散 0/1/2 直映、3→0、4→3，离散集外用位标志回退（`Rules.swift:202-235`）；原 `bookSourceType` 不改写，导出 roundtrip 保留（`BookSourceImporter.swift:106`）。

## 5. 导入链路

- `BookSourceImporter.parse` 支持数组或单对象，`bookSourceUrl` 为空则丢弃（`BookSourceImporter.swift:7-17`、`:30-34`）；rule 字段字符串原样、对象/数组序列化为字符串（`:71-78`）；export 反向还原为对象（`:20-26`、`:101-142`）。
- 网络导入仅接受 http(s)（`:191-194`）；`rawData + TextDecoder` 自动编码（`:197-208`）；`importParsed` 先快照已有 `bookSourceUrl`，逐条计 new/updated 并 upsert（`:228-255`）；主键 `bookSourceUrl`，仓库用 `grdbUpsert`（`BookSourceRepository.swift:61-64`）。二维码/粘贴由 `importScanned` 按 http 前缀路由（`:266-276`）。
- `ImportRecognizer` 按字段判型（`ImportRecognizer.swift:31-64`）；六类 `ImportService` 导入在目标仓库单事务提交，失败返回错误和 0，避免部分写入或成功误报（`Sources/LegadoCore/WebBook/ImportService.swift:24`、`:91`）。订阅复用 `RuleSubscriptionService.apply`，只返回真实提交条数，失败不推进更新时间（`Sources/LegadoCore/WebBook/RuleSubscriptionService.swift:13`、`App/DI/Container.swift:442`、`App/RuleSubAutoRefresher.swift:51`）。
- `DefaultData` 仅在书源表为空时安装内置 `defaultBookSources.json`（`DefaultData.swift:8-18`；资源已由 `Package.swift:33-38` 声明并进入 bundle）。TXT 目录默认 4 条、按 name 幂等补缺（`:21-61`）；默认词典规则（`:66-88`）。
- `CheckSource` 默认 180s、关键词“我的”（`CheckSource.swift:4-33`）；搜索 → 发现 → 详情 → 目录首章 → 正文（`:69-171`）；域检查仅判 http(s)（`:80-85`）；发现直接拉 `exploreUrl`，不解析 `exploreKinds`（`:109-125`）；`checkInfo=false` 时跳过后续（`:144`）；超时包装（`:174-186`）。

## 6. JS / WKWebView / Cookie

- `WebJsExecutor` 协议（`WebJsExecutor.swift:4-6`）；`WKWebViewJsExecutor` 每次新建 WKWebView、载 HTML、固定等 1.5s 后执行 JS（`:13-33`）；App 注入（`App/DI/Container.swift:423-429`），`AnalyzeUrl` 的 `webView`/`webJs` 选项使用（`AnalyzeUrl.swift:292-304`）。
- `CFChallengeDetector` 仅检测标题 “just a moment” 与 HTML 的 challenge-platform/cf-chl/attention required（`CFChallengeDetector.swift:16-19`、`:29-39`），内置浏览器据此提示（`App/Views/WebBrowserView.swift:276-295`），不绕过。
- `CookieJar` 负责序列化/解析/域过滤/合并（`CookieJar.swift:17-93`）；登录页从 `WKHTTPCookieStore` + `document.cookie` 抓取并按 `loginUrl ∪ bookSourceUrl` 过滤（`App/Views/SourceLoginView.swift:220-247`），持久化后由 `CookieProviderBox` 注入（`App/DI/CookieProviderBox.swift:5-14`；`WebBook.swift:354-373`）。`enabledCookieJar` 未被检查。
- `SourceBridgeRegistry` 以内存字典按 `sourceUrl` 复用 `DefaultJavaSourceBridge`，支持 `java.put/get` 跨请求（`SourceBridgeRegistry.swift:7-21`），测试可 reset（`:24-28`）。

## 7. 书架辅助

- `BookshelfUrlImporter.normalizeURL` 去空白/补 https/校验（`BookshelfUrlImporter.swift:32-42`）；`resolveSource` 用 `WebBook.matchSource` 的 `bookUrlPattern`（`:45-51`）；`importBook` 拉详情 + 目录并写 `totalChapterNum`（`:54-73`）。
- `BookshelfTocRefresher.canRefresh` 要求 `bookUrl` 非空且 origin 非 `loc_`（`BookshelfTocRefresher.swift:32-34`）；refresh 拉详情/目录，更新 `totalChapterNum`、`lastCheckTime`、最新章标题，返回 delta（`:37-59`）。
- `ShelfAutoRefreshPolicy` 默认 30 分钟、夹紧 5–1440；`lastCheckTime <= 0` 或超间隔即刷新（`ShelfAutoRefreshPolicy.swift:4-22`）。
- `ExploreKind` 控件 type = url/text/button/toggle/select，容错解码（`ExploreKind.swift:4-51`）；Parser 支持 JSON、换行/`&&` 的 `title::url`（`:58-80`）；Resolver 先求值 `@js:`/`<js>`（`infoMap` 空对象）再解析（`ExploreKindResolver.swift:8-39`）；Builder 替换 `{{title}}` 后清空剩余占位（`ExploreUrlBuilder.swift:6-13`）。App 侧 `ExploreView` 串起三者（`App/Views/ExploreView.swift:122`、`:216`、`:254`）。

## 8. 与 Engine / Http / Data 依赖

- 规则执行：`AnalyzeRule.setContent/getString/getStringList/getElements`（`Sources/LegadoCore/Engine/AnalyzeRule.swift:82`、`:105`、`:175`、`:246`、`:278`）。
- JS：`LegadoScriptEngine`（每引擎独立 VM、默认 5s 超时）（`Sources/LegadoCore/Engine/LegadoScriptEngine.swift:2`、`:14-37`）；`DefaultJavaSourceBridge` 提供 put/get/ajax/connect/log（`DefaultJavaSourceBridge.swift:8-56`）。
- HTTP：`HttpClient.request/rawData`（`HttpClient.swift:100`、`:150`）；`StrResponse` 带 url/body/code/headers（`HttpClient.swift:4-20`），`url` 是**最终响应 URL**（重定向后取 `response.url`，`:143-146`），相对链接的 `baseUrl` 因此落在正确站点；默认信任任意证书（`:19-35`）。
- 数据：GRDB 的 `BookSource`/`SearchBook`/`Book`/`Chapter` 与仓库 upsert。

## 9. 当前状态与限制

- `retry`、`type` 解析后未使用，`webViewDelayTime` 未使用（`AnalyzeUrl.swift:37`、`:40`、`:45`、`:177-178`）；文档提及的 `dnsIp`/`serverID` 未实现（`:8`）。
- WKWebView 用固定 1.5s 等待而非 `didFinish`（`WebJsExecutor.swift:28-29`）。
- `loginCheckJs` 仅在 JS 返回 `StrResponse` 时替换响应（`WebBook.swift:430-442`），且只用于搜索/发现/详情。
- 目录达到上限时返回 `truncated` 供 UI 提示（`WebBook.swift:145-208`）；跨页索引已连续、URL 去重、next 成环停止。
- `getBookInfoAwait` 以 `book.bookUrl` 作规则 base（`:136`），与搜索/目录使用响应 URL 不一致。
- `CheckSource` 注释称“前 2 章”，实际只取首章（`CheckSource.swift:139`、`:157-165`）。
- `bookSourceType` 映射：Android 为离散 0–4，default 位标志回退使 5/6/7 判成视频→3（`Rules.swift:216-235`；`MediaTypeAndContentRuleTests.swift:71-83`）；导出保留原值，属读取侧映射。
- `checkKeyWord`、`updateTime`、`downloadUrls` 及 `ContentRule` 多个字段仅建模未消费；书源 `header` 已应用于 AnalyzeUrl 与 java 桥（`WebBook.swift:328-426`），`jsLib` 支持内联脚本与 http(s) 远程脚本（异步预取 + 缓存，`:338-346`、`:375-391`），`enabledCookieJar/concurrentRate` 仍未消费；规则级 `@webjs:` 不支持但会写诊断日志（`AnalyzeRule.swift:326`/`:344`），见 `17-book-source-compatibility.md`。
- `ImportService` 吞掉保存错误（`ImportService.swift:27-52`）；同批重复 URL 因 existing 快照不更新会重复计 new（`BookSourceImporter.swift:234-253`）。
- `SearchBook.toBook` 的 `tocUrl` 为空时回落 `bookUrl`（`CheckSource.swift:204`），测试已注明（`CheckSourceTests.swift:63-64`）。

## 10. 测试覆盖

- `AnalyzeUrlTests`（baseUrl 绑定）、`WebBookTests`（分页/内嵌 JS/POST、搜索/详情/目录/正文端到端：`:91`、`:107`、`:120`、`:178`、`:205`、`:220`、`:243`）、`WebBookFixTests`（loginCheckJs、bridge 持久化、init、formatJs、webJs：`:40`、`:58`、`:83`、`:102`、`:122`）、`WebBookTocPaginationTests`（跨页索引/去重/成环/截断）、`BookSourceCompatibilityTests`（列表模板、source.header、内联/远程 jsLib、java.ajax header）、`DefaultBookSourceRegressionTests`（内置真实书源搜索/目录）。
- `WebBookSearchTests`（混合成败/去重/全失败/空源/流式/取消：`:56`、`:82`、`:101`、`:114`、`:124`、`:152`、`:178`）、`WebBookMatchSourceTests`（`:16-37`）、`SearchResultAggregatorTests`（`:27-129`）。
- `BookSourceImportTests`（网络/更新/GBK/状态码/扫描/coverRule：`:48-200`）、`ImportServiceTests`（`:22-96`）、`DefaultDataImportTests`（`:15-57`）。
- `CheckSourceTests`（全链路/空搜索/无 URL/网络失败/发现/开关/cookie：`:65-134`）、`BookshelfUrlImporterTests`（`:16-59`）、`BookshelfTocRefresherTests`（`:8-29`）、`ShelfAutoRefreshPolicyTests`（`:9-29`）。
- `CFChallengeDetectorTests`（`:11-41`）、`CookieJarTests`（`:10-138`）、`ExploreKindsTests`（`:8-73`）；`MediaTypeAndContentRuleTests`（`:45-82`、`:129-200`）、`KuwoRuleTests`（`:65-98`）补充覆盖。

## 11. 关键锚点

- `Sources/LegadoCore/WebBook/AnalyzeUrl.swift:71` — `initUrl` 三步流水线
- `AnalyzeUrl.swift:140` — URL 选项 JSON 拆分与解析
- `AnalyzeUrl.swift:232` — `evalJS` 注入
- `AnalyzeUrl.swift:264` — `getStrResponse` 与 webView/webJs
- `Sources/LegadoCore/WebBook/WebBook.swift:69` — 搜索入口
- `WebBook.swift:109` — 搜索 / 发现共享 `loadBookList`
- `WebBook.swift:142` — `maxTocPages` 与 `ChapterListResult`
- `WebBook.swift:160` — `getChapterListResultAwait`（合并/去重/重排/截断）
- `WebBook.swift:328` — `makeEngine`（defaultHeaders + jsLib）
- `WebBook.swift:354` — `makeAnalyzeUrl`（source.header/Cookie）
- `WebBook.swift:375` — `prepareRemoteJsLib`（异步预取远程 jsLib）
- `WebBook.swift:444` — `analyzeBookList` 去重/反转/详情回退
- `WebBook.swift:504` — `getSearchItem` 字段映射
- `WebBook.swift:538` — 详情 init 规则与 coverRule
- `WebBook.swift:603` — 目录规则、formatJs、nextTocUrl
- `WebBook.swift:663` — 正文/subContent 媒体分支
- `Sources/LegadoCore/WebBook/WebBookSearch.swift:44` — 多源有界并发聚合
- `Sources/LegadoCore/WebBook/SearchResultAggregator.swift:48` — 同名同作者聚合排序
- `Sources/LegadoCore/WebBook/Rules.swift:178` — 五类规则 getter
- `Rules.swift:216` — `bookSourceType → Book.type` 映射
- `Sources/LegadoCore/WebBook/BookSourceImporter.swift:7` — 书源 JSON 解析入口
- `BookSourceImporter.swift:228` — 导入去重与 upsert 统计
- `Sources/LegadoCore/WebBook/ImportRecognizer.swift:31` — 导入类型识别
- `Sources/LegadoCore/WebBook/ImportService.swift:21` — 分派导入
- `Sources/LegadoCore/WebBook/CheckSource.swift:72` — 书源检测主流程
- `Sources/LegadoCore/WebBook/CookieJar.swift:52` — 多域 Cookie 过滤序列化
- `Sources/LegadoCore/WebBook/WebJsExecutor.swift:13` — WKWebView 执行器
- `Sources/LegadoCore/WebBook/SourceBridgeRegistry.swift:11` — 会话级 bridge 复用
- `Sources/LegadoCore/WebBook/BookshelfTocRefresher.swift:37` — 书架目录刷新
- `Sources/LegadoCore/WebBook/ShelfAutoRefreshPolicy.swift:15` — 到期判定
- `Sources/LegadoCore/WebBook/ExploreKindResolver.swift:8` — exploreUrl JS/JSON 解析
- `Sources/LegadoCore/WebBook/ExploreUrlBuilder.swift:6` — 分类模板占位替换
- `Sources/LegadoCore/WebBook/BookshelfUrlImporter.swift:54` — URL 导入详情+目录
- `App/DI/Container.swift:423` — `webBookContext` 注入 WebView/Cookie
