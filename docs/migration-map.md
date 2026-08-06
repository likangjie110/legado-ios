# Android → iOS 迁移映射明细（legado-E → legado-ios）

> 配套改造计划（P0–P6）。状态：✅ 已完成 / ⏳ 规划中 / 🔲 未开始

## 1. 技术栈映射

| Android（legado-E） | iOS（legado-ios） | 状态 | 备注 |
|---|---|---|---|
| Kotlin / JVM 17 | Swift 5.9+（语言模式 v5） | ✅ | Xcode 26.6 |
| XML + ViewBinding（216 layout） | SwiftUI（iOS 16+） | ✅ 壳 / ⏳ 页面 | 47 Activity → TabView + NavigationStack |
| MVVM 轻量 + LiveData | MVVM + @Observable + AsyncStream | ⏳ | 数据层已用 AsyncStream 暴露响应式流 |
| 手写单例（App/appDb） | `AppContainer` 轻量容器 | ✅ | `App/DI/Container.swift` |
| Room 2.7.1（89 版迁移） | GRDB 7.11.1（v1 直建最新 schema） | ✅ | 不移植 89 版历史迁移；`schema-v1.sql` 由 89.json 自动生成 |
| Gson | Codable + SwiftyJSON（P1） | ⏳ | 规则 JSON 结构多变 |
| Glide | Kingfisher | 🔲 | P2 |
| OkHttp 5 + Cronet | URLSession | ⏳ | P1（JS 桥 HTTP） |
| Rhino JS 引擎 | JavaScriptCore | ⏳ | P1，最大风险点 |
| LiveEventBus | AsyncStream / NotificationCenter | ⏳ | |
| SharedPreferences | UserDefaults | ⏳ | P2 |
| externalFiles | Application Support / Documents | ⏳ | P3 |
| Media3 ExoPlayer / GSYVideoPlayer | AVPlayer + AVKit | 🔲 | P5 |
| Android TTS / 阿里云 | AVSpeechSynthesizer / 阿里云 SDK | 🔲 | P4 |
| NanoHTTPD + WebSocket | GCDWebServer + Starscream | 🔲 | P5（托管 Vue3 前端） |
| modules/book（EPUB/UMD） | Swift 重写（ZipFoundation） | 🔲 | P3 |
| modules/web（Vue3） | 直接复用编译产物 | 🔲 | P5 |
| zxing-lite | CoreImage / Vision | 🔲 | P5 |

## 2. 数据层映射（本次完成 ✅）

### 2.1 表映射（21 实体 + 1 视图，对齐 Room schema v89）

| Android 表 | iOS Record | 主键 | 备注 |
|---|---|---|---|
| books | `Book` | bookUrl | group 位掩码；readConfig/variable 存 JSON 字符串 |
| chapters | `Chapter` | url+bookUrl（复合） | FK→books ON DELETE CASCADE；start/end 字节偏移 |
| book_sources | `BookSource` | bookSourceUrl | 5 类规则 JSON 内嵌 |
| book_sources_part（视图） | `BookSourcePart` | — | 投影视图，hasLoginUrl/hasExploreUrl 计算列 |
| book_groups | `BookGroup` | groupId | Long 位标志 |
| replace_rules | `ReplaceRule` | id（AUTOINCREMENT） | |
| searchBooks | `SearchBook` | bookUrl | FK→book_sources CASCADE |
| search_keywords | `SearchKeyword` | word | |
| cookies | `Cookie` | url | |
| rssSources | `RssSource` | sourceUrl | 44 列 |
| bookmarks | `Bookmark` | time | |
| rssArticles | `RssArticle` | origin+link+sort（复合） | |
| rssReadRecords | `RssReadRecord` | record | |
| rssStars | `RssStar` | origin+link（复合） | |
| txtTocRules | `TxtTocRule` | id | |
| readRecord | `ReadRecord` | deviceId+bookName（复合） | |
| httpTTS | `HttpTTS` | id | |
| caches | `Cache` | key | KV + deadline 过期 |
| ruleSubs | `RuleSub` | id（AUTOINCREMENT） | |
| dictRules | `DictRule` | name | |
| keyboardAssists | `KeyboardAssist` | type+key（复合） | |
| servers | `Server` | id | |

### 2.2 数据访问映射（21 DAO → 7 Repository）

| Android DAO | iOS Repository | 响应式 |
|---|---|---|
| BookDao / BookChapterDao | `BookRepository` | flowBooks / flowBooks(inGroup:) / flowChapters |
| BookSourceDao / BookGroupDao | `BookSourceRepository` | flowAll / flowEnabled / flowParts / flowGroups |
| SearchBookDao / SearchKeywordDao / ReplaceRuleDao | `SearchRepository` | flowKeywords / flowReplaceRules |
| BookmarkDao | `BookmarkRepository` | flowBookmarks |
| RssSourceDao / RssArticleDao / RssReadRecordDao / RssStarDao | `RssRepository` | flowSources / flowArticles / flowStars |
| CacheDao / CookieDao | `CacheRepository` | — |
| HttpTTSDao / TxtTocRuleDao / ReadRecordDao / RuleSubDao / DictRuleDao / KeyboardAssistsDao / ServerDao | `SystemRepository` | — |

- Room `Flow<List<T>>` → GRDB `ValueObservation` → `AsyncStream<T>`（`DatabaseQueue.stream` 包装）
- 写入语义对齐：主键冲突 `upsert`（INSERT … ON CONFLICT DO UPDATE，避免 REPLACE 触发级联）；子表批量 `INSERT OR REPLACE`

## 3. P1 引擎进展（规则引擎 + JS 引擎 ✅ 核心）

| Android | iOS（legado-ios） | 状态 |
|---|---|---|
| `RuleAnalyzer.kt`（规则切分状态机） | `Engine/RuleAnalyzer.swift`（忠实移植：&&/||/%%/@、平衡嵌套、innerRule） | ✅ |
| `AnalyzeByRegex.kt` | `Engine/RegexAnalyzer.swift`（NSRegularExpression 串行多段正则） | ✅ |
| Jayway JsonPath | `Engine/JsonPath.swift`（自研子集）+ `JsonPathAnalyzer.swift`（&&/||/%% 组合） | ✅ |
| `AnalyzeByJSoup.kt`（ElementsSingle 索引语法） | `Engine/JsoupAnalyzer.swift`（SwiftSoup） | ✅ |
| `AnalyzeByXPath.kt`（JsoupXpath） | `Engine/XPathAnalyzer.swift`（Fuzi/libxml2，尾部 `@attr` 语法翻译、td/tr 片段包裹） | ✅ |
| `AnalyzeRule.kt` 核心 | `Engine/AnalyzeRule.swift`（SourceRule 模式分发/## 替换/@put/@get/{{}}） | ✅ |
| RhinoScriptEngine | `Engine/LegadoScriptEngine.swift`（JavaScriptCore） | ✅ |
| BaseSource `java` 桥 | `Engine/DefaultJavaSourceBridge.swift` + 协议（put/get/ajax/connect/importScript/base64/md5/登录信息） | ✅ 核心 |
| webJs（WKWebView） | 🔲 未移植（依赖 WebView，App 内后续接入） | ⏳ |

## 4. P2 进展（书源搜索/发现/详情 ✅ 核心）

| Android | iOS（legado-ios） | 状态 |
|---|---|---|
| `StrResponse`/OkHttp | `Http/HttpClient.swift`（URLSession，可注入 mock session、charset 解码、非 ASCII URL 容错） | ✅ |
| `AnalyzeUrl.kt`（URL 规则 + 选项 JSON） | `WebBook/AnalyzeUrl.swift`（@js:/{{js}}/<page>/method/headers/body/charset/bodyJs/retry） | ✅ |
| 规则实体（SearchRule/BookInfoRule/TocRule/ContentRule） | `WebBook/Rules.swift` + `BookSource` JSON 解析扩展 | ✅ |
| `WebBook.kt` + `BookList`/`BookInfo`/`BookChapterList`/`BookContent` | `WebBook/WebBook.swift`（search/getBookInfo/getChapterList/getContent，含 nextTocUrl 翻页循环） | ✅ 核心 |

验证：**66 个单测全绿**（数据层 17 + 引擎 41 + WebBook 8）。端到端用真实书源规则结构（「消消乐听书」ruleSearch/ruleToc/ruleContent）+ mock URLSession 验证完整链路：
搜索 POST（{{key}}/{{page}} 替换）→ JSONPath 列表 → `@js:` 链式求值 bookUrl/coverUrl → 详情 → 目录（isVip/isPay/isVolume）→ 正文。

## 5. 验证证据

| 验证项 | 命令 | 结果 |
|---|---|---|
| 数据层 + 引擎 + WebBook 单测（66 用例） | `swift test` | ✅ 13 suites 全绿 |
| iOS App 构建 | `xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build` | ✅ BUILD SUCCEEDED |
| 模拟器运行 | `simctl boot/install/launch`（iPhone 17 Pro, iOS 26.5） | ✅ 进程存活（未崩溃） |

## 6. 后续阶段（P2 收尾 + P3–P6）

- **P1**：analyzeRule 规则引擎（SwiftSoup/JSONPath/XPath/Regex）+ JavaScriptCore 书源 JS 引擎 + `java` 桥
- **P2**：书源搜索/发现/书籍详情/书架（Kingfisher、UserDefaults）
- **P3**：阅读器 + TXT/EPUB/UMD 解析 + 本地文件导入
- **P4**：TTS（AVSpeechSynthesizer/HTTP/阿里云）+ 后台播放
- **P5**：导入导出（含 Android 备份 zip 兼容）、WebDAV、下载、视频/音频/漫画、局域网 Web 服务器 + Vue3 前端
- **P6**：Widget、打磨、TestFlight 发布、App Store 合规评估
