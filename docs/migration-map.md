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
| `AnalyzeUrl.kt`（URL 规则 + 选项 JSON） | `WebBook/AnalyzeUrl.swift`（@js:/{{js}}/<page>/method/headers/body/charset/bodyJs/retry/webJs） | ✅ |
| 规则实体（SearchRule/BookInfoRule/TocRule/ContentRule） | `WebBook/Rules.swift` + `BookSource` JSON 解析扩展 | ✅ |
| `WebBook.kt` + `BookList`/`BookInfo`/`BookChapterList`/`BookContent` | `WebBook/WebBook.swift`（search/getBookInfo/getChapterList/getContent） | ✅ |

**遗留项修复（✅ 本次）**
- **java 桥跨请求持久化**：`SourceBridgeRegistry` 按书源 URL 复用 bridge（搜索 put 的 bookId 取目录可 get）
- **loginCheckJs**：请求后求值检测登录态
- **ruleBookInfo.init**：内容重定位（getElement(init) 后 setContent）
- **formatJs**：逐章节 JS 格式化标题（绑定 index/title）
- **canReName**：有 canReName 规则才允许覆盖已有书名
- **webJs**：`WebJsExecutor` 协议 + `WKWebViewJsExecutor`（App 内使用），AnalyzeUrl 已接线

## 5. P3 进展（阅读器 + 文本解析 ✅ 核心）

| Android | iOS（legado-ios） | 状态 |
|---|---|---|
| EncodingDetect/Utf8BomUtils | `Parsers/TextDecoder.swift`（BOM/严格 UTF-8/GBK/GB18030/UTF-16 探测） | ✅ |
| TextFile.kt（getTocRule + analyze） | `Parsers/TxtParser.swift`（规则评分选优、>1000 字启发式、replacement JS 标题格式化；v1 用字符偏移替代字节偏移） | ✅ |
| modules/book（epublib） | `Parsers/EpubParser.swift`（ZIPFoundation + Fuzi：container→OPF→nav/NCX 目录→spine 章节；命名空间扁平化处理 Fuzi XPath 限制） | ✅ |
| 阅读排版 | `Reader/PageLayoutEngine.swift`（字符宽度贪心换行 + 行打包分页，跨平台可测） | ✅ |
| 阅读页 UI | `App/Views/Reader/`（ReaderView 横向翻页 + 字号/行距/主题设置面板；「我的」Tab 有演示入口） | ✅ UI 壳 |

验证：**84 个单测全绿**（数据层 17 + 引擎 41 + WebBook 13 + 解析器 13）。模拟器启动正常。

## 6. P3 收尾（App 数据流接线 ✅）

| 模块 | 说明 |
|---|---|
| `Parsers/ChapterContentStore.swift` | 章节正文存储（目录化，等价 book_cache） |
| `Parsers/LocalBookImporter.swift` | 本地 TXT/EPUB 导入 → Book + Chapters + 正文（EPUB XHTML 转纯文本） |
| 搜索页 | `SearchView`：书源搜索 → 结果列表 → 加入书架/进入阅读器 |
| 书架 | `BookshelfView`：flowBooks 响应式列表 + fileImporter 导入本地书 |
| 阅读器容器 | `ReaderContainerView`：章节加载（本地库/网络拉取）、正文获取+缓存、目录弹层、进度保存（durChapterIndex/Title） |
| 阅读器升级 | ReaderView：边缘滑动切章、目录按钮、TTS 按钮、设置面板 |

## 7. P4 进展（TTS ✅ 核心）

| Android | iOS（legado-ios） | 状态 |
|---|---|---|
| Android TTS / ReadAloudService | `Tts/TtsController.swift`：`TtsEngine` 协议 + `AVSpeechTtsEngine`（AVSpeechSynthesizer）+ 队列控制器（逐段朗读/暂停/恢复/停止，纯逻辑可测） | ✅ |
| 后台播放 | `App/AudioSessionManager.swift`（AVAudioSession playback + spokenAudio，App 启动配置） | ✅ iOS |
| HTTP TTS（HttpTTS 规则） | 🔲 未移植（P4 后续） | ⏳ |

验证：**93 个单测全绿**（21 suites；新增 ChapterContentStore 2 + LocalBookImporter 3 + TtsController 4）。
TXT 章节模型对齐 Android 原文（每章内容=标题后→下一标题前，前言章节覆盖标题前内容）。
iOS App 构建 + 模拟器启动正常（书架/搜索/阅读器全链路）。

## 8. P4 收尾 + P5 核心（✅）

**P4 收尾**
| Android | iOS（legado-ios） | 状态 |
|---|---|---|
| HttpReadAloudService（HttpTTS 规则） | `Tts/HttpTtsEngine.swift`（`{{speakText}}` 替换 + 音频拉取 + AVAudioPlayer 播放） | ✅ |
| TTS 进度与阅读联动 | TtsViewModel.onFinished → 阅读器自动切章继续朗读 | ✅ |
| 书源管理 | `SourceManagementView`（列表/启停/删除/文件导入/粘贴导入/导出）+ 捆绑默认书源（legado-E bookSources.json）首启安装 → **搜索开箱可用** | ✅ |
| 发现页 | `WebBook.exploreBookAwait` + `ExploreView`（书源 → 探索列表 → 加入书架） | ✅ |

**P5 核心（数据层可测部分）**
| Android | iOS（legado-ios） | 状态 |
|---|---|---|
| Backup/Restore | `Backup/BackupManager.swift`（JSON 全量导出核心表 → 可恢复；AES zip 兼容待续） | ✅ |
| lib/webdav | `Backup/WebDavClient.swift`（MKCOL/PUT/GET/PROPFIND/DELETE + Basic Auth，命名空间扁平化解析 multistatus） | ✅ |
| DownloadService | `Backup/ChapterDownloader.swift`（逐章拉正文入缓存，跳过已有） | ✅ |
| 大文件 TXT 分段读取 | `Parsers/TextFileReader.swift`（字节偏移 + FileHandle 分段读取）+ importTxt 字节前缀和 | ✅ |

验证：**108 个单测全绿**（28 suites；新增 15：书源导入 4 + 默认数据 2 + HttpTTS 2 + 字节读取 2 + 备份 1 + WebDAV 3 + 下载 1）。
iOS App 构建 + 模拟器启动正常。

## 9. P5 剩余 + P6（✅）

**P5 剩余**
| Android | iOS（legado-ios） | 状态 |
|---|---|---|
| 备份恢复（AES zip 兼容） | `Backup/AndroidBackupAES.swift`（AES/ECB/PKCS7，密钥=MD5(密码)前16字符）+ `AndroidBackupImporter.swift`（zip 扫描 + 明文/AES 双解析，bookshelf/bookSource/bookGroup/txtTocRule/httpTTS/replaceRule/searchHistory）→ **Android→iOS 数据迁移通道打通** | ✅ |
| NanoHTTPD + WebSocket 服务器 | `WebServer/LegadoWebServer.swift`（NWListener HTTP/1.1）+ `WebServerRouter.swift`（静态文件 + JSON API）+ `WebSocketFrame.swift`（RFC6455 编解码 + 握手） | ✅ |
| Vue3 Web 前端 | **modules/web 编译产物直接复用**（`Resources/web/`，构建脚本已跑通） | ✅ |
| AudioPlayService | `Media/AudioPlayerController.swift`（播放列表队列，纯逻辑可测）+ `AVFoundationAudioPlayer` | ✅ |
| VideoPlayer / ReadManga | `App/Views/Media/`（VideoPlayerView AVKit / MangaReaderView webtoon） | ✅ UI |

**P6**
| 项 | 说明 |
|---|---|
| Widget | `Widget/LegadoWidget.swift`（WidgetKit app-extension，深链 `legado://` 打开 App）+ AppRouter Tab 路由 | ✅ |
| App 图标 | 生成 1024 PNG → AppIcon 集 | ✅ |
| 深链/URL scheme | `legado://bookshelf|search|explore|settings`（Info.plist CFBundleURLTypes） | ✅ |
| TestFlight | `docs/release.md`（归档/导出/上传步骤 + 检查清单；需开发者账号与签名） | 📋 文档 |

验证：**122 个单测全绿**（34 suites；新增：AES 3 + 备份导入 2 + WS 帧 3 + 路由 3 + 服务器集成 1 + 音频队列 2）。
Web 服务器经**真实 NWListener + URLSession 集成测试**（HTTP API + 静态 index.html 实网回包）。

## 10. 验证证据

| 验证项 | 命令 | 结果 |
|---|---|---|
| 全部单测（122 用例） | `swift test` | ✅ 34 suites 全绿 |
| iOS App 构建（含 Widget 扩展） | `xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build` | ✅ BUILD SUCCEEDED |
| 模拟器运行 | `simctl boot/install/launch`（iPhone 17 Pro, iOS 26.5） | ✅ 进程存活（未崩溃） |
| 局域网 Web 服务器 | 集成测试：NWListener 实启 + URLSession 请求 /getBookshelf 与 / | ✅ 200 回包 |

## 11. 后续（P6 收尾）

- ✅ 已完成：App 接线缺口全部关闭——局域网 Web 服务入口（WebServerController + 开关/URL）、备份恢复 UI（JSON + Android zip 导入）、TTS 设置（语速/音调 + HTTP TTS 引擎切换）、WebDAV 配置 UI（测试连接/上传备份）、阅读页章节下载按钮。
- ⏳ 外部条件项：
  1. **TestFlight 实际发布**：需 Apple Developer 账号 + 签名证书（步骤见 docs/release.md）
  2. **Widget 显示最近阅读**：需 App Group 共享数据库（当前为入口 Widget）

- **差距基线**：完整的「功能未合并 + UI 逻辑不一致」清单见 **[docs/gap-analysis.md](gap-analysis.md)**（P0–P2 分级，2026-08-09 盘点）。实施工作包后回填状态并同步本文档。
- **P0 完成（2026-08-10）**：替换净化接入阅读正文、阅读记录写入、长按选词/查词/朗读选中、书签/全文搜索/阅读记录跳转、整本下载入口（详见 gap-analysis.md 第 9 节实施记录）。
- **P1-1 完成（2026-08-10）**：书架分组切换/分组管理、6 种排序、列表/网格布局切换（详见 gap-analysis.md 第 9 节实施记录）。
- **P1-2 完成（2026-08-10）**：书源检测（六类校验）、7 种排序、快捷筛选、批量操作、JSON 导出、编辑字段补齐、登录 Cookie 持久化（详见 gap-analysis.md 第 9 节实施记录）。
- **P1-3 + P1-4 完成（2026-08-10）**：RSS 分类 Tab/布局切换/WebView 正文；TTS 后台模式 + 定时停止（详见 gap-analysis.md 第 9 节实施记录）。
- **P2 第 1 批完成（2026-08-10）**：导出书籍 TXT、书签导出（JSON/Markdown）、Web 服务 API 补齐 15 端点（详见 gap-analysis.md 第 9 节实施记录）。
- **P2 第 2 批完成（2026-08-10）**：深链协议扩展（`legado://import` 全类型自动识别）+ 剪贴板 `#L:` 口令导入（详见 gap-analysis.md 第 9 节实施记录）。
- **P2 第 3 批完成（2026-08-10）**：WebDAV 自动备份（间隔/保留策略/设置页配置，详见 gap-analysis.md 第 9 节实施记录）。
- **P2 第 4 批完成（2026-08-10）**：本地密码锁（SHA256 + 启动锁屏）、导出 EPUB v1（详见 gap-analysis.md 第 9 节实施记录）。
- **P2 第 5 批完成（2026-08-10）**：设置中心 v1（主题强调色/封面占位/Web 端口，详见 gap-analysis.md 第 9 节实施记录）。
- **P2 第 6 批完成（2026-08-10）**：Web 服务 /cover /image 图片代理 + 深链 theme/readConfig 类型（详见 gap-analysis.md 第 9 节实施记录）。
- **P2 第 7 批完成（2026-08-10）**：Widget 增强——App Group 共享数据库（WAL 跨进程）+ 最近阅读显示 + `legado://read` 深链开书（详见 gap-analysis.md 第 9 节实施记录）。
- **P2 第 8 批完成（2026-08-10）**：隐私协议首启、About 更新日志、深链 addToBookshelf（详见 gap-analysis.md 第 9 节实施记录）。

- **P1**：analyzeRule 规则引擎（SwiftSoup/JSONPath/XPath/Regex）+ JavaScriptCore 书源 JS 引擎 + `java` 桥
- **P2**：书源搜索/发现/书籍详情/书架（Kingfisher、UserDefaults）
- **P3**：阅读器 + TXT/EPUB/UMD 解析 + 本地文件导入
- **P4**：TTS（AVSpeechSynthesizer/HTTP/阿里云）+ 后台播放
- **P5**：导入导出（含 Android 备份 zip 兼容）、WebDAV、下载、视频/音频/漫画、局域网 Web 服务器 + Vue3 前端
- **P6**：Widget、打磨、TestFlight 发布、App Store 合规评估
