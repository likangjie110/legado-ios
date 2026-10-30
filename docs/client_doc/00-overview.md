# 00 项目总览

> 状态：已核实（2026-10-22，基于当前工作区源码与新鲜测试证据）
> 来源：README.md、Package.swift、project.yml、docs/roadmap.md、docs/gap-analysis.md、docs/migration-map.md、全仓模块探查
> 维护：修改项目结构/构建方式/模块边界后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 项目定位

把 **legado-E**（Android 阅读 App，Kotlin）改造为 iOS 原生阅读 App 的项目。**重写为主、复用为辅**：书源 JS 规则生态与 Vue3 Web 管理界面直接复用，Android 技术栈按 iOS 生态重写。由 legado-E 派生，遵循 GPL-3.0。

当前版本：0.6.0 / build 6，iOS 16+，iPhone/iPad，Swift 5 语言模式（`App/Info.plist:75-76`、`:88-89`；`project.yml:6-7`）。

## 2. 分层架构

```
┌──────────────────────────────────────────────────────────────┐
│ App 层（SwiftUI，App/）                                        │
│ 书架 │ 搜索 │ 发现 │ 书源管理 │ 阅读器 │ 媒体 │ 设置 │ Widget │ Share │
└───────────────┬──────────────────────────────────────────────┘
                │ AppContainer / AppRouter / @EnvironmentObject
┌───────────────▼──────────────────────────────────────────────┐
│ WebBook 书源调度层（Sources/LegadoCore/WebBook/）              │
│ AnalyzeUrl（URL 规则 + 选项 JSON + HTTP）                      │
│ AnalyzeRule（XPath/Json/JSoup/Regex/JS + &&/||/%%）            │
│ 搜索 / 发现 / 详情 / 目录 / 正文 / 多源聚合 / 导入检测          │
│ 引擎：JavaScriptCore + java 桥（会话级 bridge 持久化）          │
└───────────────┬──────────────────────────────────────────────┘
                │
┌───────────────▼──────────────────────────────────────────────┐
│ Core 层（LegadoCore 纯 Swift，可 macOS 独立测试）              │
│ Parsers：TXT/EPUB/本地导入/编码探测/正文净化/章节缓存            │
│ Reader ：PageLayoutEngine 字符宽度分页 + 阅读交互纯逻辑          │
│ Tts/Media：AVSpeech/HTTP TTS 队列 · 音频播放列表 · 弹幕解析      │
│ Backup ：JSON/Android zip/WebDAV/下载/导出/进度同步             │
│ WebServer：NWListener HTTP/1.1 + JSON API + WS + Vue3 静态站    │
└───────────────┬──────────────────────────────────────────────┘
                │
┌───────────────▼──────────────────────────────────────────────┐
│ 数据层（GRDB/SQLite，对齐 Android Room schema v89）             │
│ 21 实体 + 1 视图 · 7 Repository · ValueObservation→AsyncStream  │
└──────────────────────────────────────────────────────────────┘
```

**分层原则**：Core 业务逻辑与 SwiftUI 解耦，可在 macOS 独立验证；分页测量按平台使用 CoreText 与 UIFont/NSFont（`Sources/LegadoCore/Reader/PageLayoutEngine.swift:1`）；App 负责界面接线，网络统一经可注入的 `HttpClient`（`Sources/LegadoCore/Http/HttpClient.swift:47`）。

## 3. 技术栈

| 层 | 选型 | 对应 Android |
|---|---|---|
| 语言 | Swift 5 语言模式（工具链 Swift 6） | Kotlin |
| UI | SwiftUI（iOS 16+） | XML + ViewBinding |
| 数据库 | GRDB 7（SQLite） | Room 2.7.1（schema v89） |
| JS 引擎 | JavaScriptCore | Rhino |
| HTML/XPath/XML | SwiftSoup / Fuzi(libxml2) | Jsoup / JsoupXpath |
| ZIP/加密 | ZIPFoundation / CommonCrypto | zip4j / hutool AES |
| 网络 | URLSession | OkHttp + Cronet |
| 音视频 | AVFoundation / AVKit | Media3 / GSYVideoPlayer |
| 语音 | AVSpeechSynthesizer | Android TTS |
| 前端复用 | `Sources/LegadoCore/Resources/web`（Vue3 构建产物） | modules/web |

## 4. 目录结构

```
├── Package.swift                 # SwiftPM：LegadoCore（可独立测试）
├── project.yml                   # XcodeGen 定义（生成 Legado.xcodeproj）
├── Sources/LegadoCore/
│   ├── Data/                     # GRDB：Records + 7 Repository + schema-v1.sql
│   ├── Engine/                   # AnalyzeRule + Regex/JsonPath/Jsoup/XPath + JS 引擎
│   ├── Http/                     # HttpClient + CustomHosts(URLProtocol)
│   ├── WebBook/                  # AnalyzeUrl + WebBook + Rules + 导入/检测/聚合
│   ├── Parsers/                  # TXT/EPUB/导入/净化/章节缓存
│   ├── Reader/                   # 分页与阅读交互纯逻辑
│   ├── Tts/ · Media/             # 朗读队列 · 音频播放列表 · 弹幕解析
│   ├── Rss/                      # RSS 抓取/导入/过滤/分类
│   ├── Backup/                   # 备份/Android 兼容/WebDAV/下载/导出/进度
│   ├── WebServer/                # HTTP/WS 服务器 + Router + 帧编解码
│   ├── Dict/ · Image/ · Theme/ · Update/
│   └── Resources/                # schema SQL、默认书源、词表、web dist
├── App/                          # SwiftUI 壳（入口/DI/路由/服务/视图）
├── Widget/                       # WidgetKit 扩展
├── Share/                        # Share 扩展
├── Tests/                        # LegadoCoreTests / LegadoUITests / LegadoSnapshotTests
├── docs/                         # 规划与历史文档（roadmap/gap-analysis/...）
│   └── client_doc/               # 编号式模块文档（本目录）
└── AGENTS.md / CLAUDE.md         # 项目级代理规则与文档映射
```

## 5. 构建与运行

```bash
swift build
swift test
```

```bash
brew install xcodegen
xcodegen generate
xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```

- Core 层不需要 Xcode 工程；App 层需 Xcode 16+ 与 XcodeGen。
- `Legado.xcodeproj` 为生成物，不入库。
- 测试环境与命令细节见 `docs/testing.md`；测试架构见 `16-testing.md`。

## 6. 当前状态

- README 的里程碑表（P0–P6）全部标记完成，但该表停留在较早时点；`docs/roadmap.md` 的执行跟踪表显示 P6 之后又完成了一批增强：媒体真实源接线、视频弹幕、Cloudflare 检测、日夜主题色/壁纸、封面规则 v2、替换规则增强、RSS 增强、朗读联动高亮、更新检查、多启动图标、快照测试、全量 i18n、Share 扩展、进度同步等。
- **README 中的测试数量等统计口径已过时**；本目录文档以当前源码与 `swift test` 新鲜结果为准。
- 未完成/受限项（详见各模块文档与 `docs/roadmap.md`）：
  - 真机验证项：音量键翻页、横竖屏锁定、真实 Cloudflare 挑战、Cookie 桥接、后台 TTS、音频锁屏控制。
  - 自动刷新/自动备份/规则订阅均为进程内 `Task.sleep` 循环，未接 `BGTaskScheduler`，App 挂起时不保证执行。
  - 局域网 WebServer 无 TLS；Share 仅支持文本/单 URL；`docs/release-checklist.md` 列有发布前门禁。

## 7. 质量与验证

- Core 层：2026-10-24 实测 Debug/Release **746 tests / 127 suites 全通过**，含失败路径、并发、取消和优化构建 XML 回归；命令和验证边界统一见 `16-testing.md` §3（`Tests/LegadoCoreTests/MigrationTests.swift:84`、`Tests/LegadoCoreTests/ContentProcessorTests.swift:316`、`Tests/LegadoCoreTests/MarkupParsingTests.swift:6`）。
- App 层有 76 个 XCUITest 和 6 个快照；包含数据库失败重试、滚动 A→B→A、Share、深链与中英文覆盖（`Tests/LegadoUITests/LegadoUITests.swift:34`、`:1765`；`Tests/LegadoSnapshotTests/LegadoSnapshotTests.swift:66`），实测结果见 `16-testing.md`。
- iOS `LegadoCoreTests` bundle 目前存在 GRDB/ZIPFoundation 链接问题、未进 scheme（`project.yml:193`）。
- Core 网络以 URLProtocol mock 注入；UI 有 6 个调用书源镜像/搜索的外网用例，不能把只排除两个 EndToEnd 的运行称为无网络（`Tests/LegadoUITests/LegadoUITests.swift:99`、`:268`、`:299`、`:338`、`:381`、`:782`）。

## 8. 文档体系

- `docs/client_doc/`：编号式模块文档（00–16），一篇一个模块，当前态口径，要点带 `file:line`。
- `docs/roadmap.md`：未完成功能与执行跟踪；`docs/gap-analysis.md`：Android→iOS 差距盘点；`docs/migration-map.md`：逐项映射；`docs/aegis/`：计划与结论记录；`docs/testing.md`：环境与测试运行；`docs/release*.md`：发布。
- 规划类文档保留原始口径，不迁入模块文档；模块文档不记录变更过程。
