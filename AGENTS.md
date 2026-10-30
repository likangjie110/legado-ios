# AGENTS.md — legado-ios

> 本文件是项目级代理行为入口，优先级高于全局 AGENTS.md 中较远的规则。项目定位：把 legado-E（Android 阅读 App，Kotlin）重写为 iOS 原生阅读 App（SwiftUI + 纯 Swift Core）。

## 1. 项目速览

- 仓库根：`legado-ios`
- 两个构建面：
  - `LegadoCore`（SwiftPM，`Sources/LegadoCore/`）：数据层、规则引擎、WebBook、解析器、阅读引擎、TTS/媒体、备份、WebServer。纯 Swift 业务逻辑、不依赖 SwiftUI，可在 macOS 上 `swift build` / `swift test`；阅读分页的字体测量在平台条件下使用 CoreText/UIKit(NSFont/UIFont)。
  - App 层（`App/`、`Widget/`、`Share/`）：SwiftUI 壳 + WidgetKit/Share 扩展，需 Xcode + XcodeGen（`project.yml`）。
- 依赖：GRDB 7、SwiftSoup、Fuzi、ZIPFoundation；快照测试用 swift-snapshot-testing。
- 数据库对齐 Android Room schema v89（`schema-v1.sql`），GRDB 迁移链到 v4（新增 Share 导入收据表）。
- 语言模式：工具链 Swift 6，源码 Swift 5 语言模式（`Package.swift` 显式 `.swiftLanguageMode(.v5)`）。

## 2. 构建与验证

```bash
swift build
swift test
```

```bash
brew install xcodegen
xcodegen generate
xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```

- 日常以 `swift test` 为主要验证手段（Core 层，无需 Xcode 工程）。
- App 层改动至少跑一次 `xcodebuild` 或在模拟器验证；
- iOS UI/快照测试使用模拟器默认签名，不要附加 `CODE_SIGNING_ALLOWED=NO`（App Group entitlement 失效会破坏共享数据库与 Share 导入验证）。
- iOS 的 `LegadoCoreTests` bundle 目前存在 GRDB/ZIPFoundation 链接问题、未进 scheme（`project.yml:193`），不要把它当作可用测试入口。

## 3. 模块 → 文档映射（改代码前先读）

| 模块 | 源码位置 | 文档 |
|---|---|---|
| 项目总览 | 全仓 | `docs/client_doc/00-overview.md` |
| 数据层 | `Sources/LegadoCore/Data/`、`Resources/schema-v1.sql` | `docs/client_doc/01-data-layer.md` |
| 规则引擎 | `Sources/LegadoCore/Engine/` | `docs/client_doc/02-rule-engine.md` |
| 书源调度 | `Sources/LegadoCore/WebBook/` | `docs/client_doc/03-webbook.md` |
| 网络与基础服务 | `Sources/LegadoCore/Http/`、`Image/`、`Theme/`、`Dict/`、`Update/` | `docs/client_doc/04-http-foundation.md` |
| 本地解析器 | `Sources/LegadoCore/Parsers/` | `docs/client_doc/05-parsers.md` |
| 阅读引擎 | `Sources/LegadoCore/Reader/` | `docs/client_doc/06-reader-engine.md` |
| 朗读与媒体核心 | `Sources/LegadoCore/Tts/`、`Media/` | `docs/client_doc/07-tts-media-core.md` |
| RSS | `Sources/LegadoCore/Rss/` | `docs/client_doc/08-rss.md` |
| 备份与同步 | `Sources/LegadoCore/Backup/` | `docs/client_doc/09-backup-sync.md` |
| 局域网 Web 服务 | `Sources/LegadoCore/WebServer/`、`Resources/web/` | `docs/client_doc/10-webserver.md` |
| App 壳层 | `App/*.swift`、`App/DI/`、`App/Services/`、`App/Theme/` | `docs/client_doc/11-app-shell.md` |
| App 主界面 | `App/Views/*.swift`（不含 Reader/Media） | `docs/client_doc/12-app-ui-core.md` |
| 阅读器 UI | `App/Views/Reader/` | `docs/client_doc/13-reader-ui.md` |
| 媒体 UI | `App/Views/Media/` | `docs/client_doc/14-media-ui.md` |
| Widget / Share | `Widget/`、`Share/` | `docs/client_doc/15-widget-share.md` |
| 测试体系 | `Tests/` | `docs/client_doc/16-testing.md` |
| 书源兼容性 | `Sources/LegadoCore/Engine/`、`Sources/LegadoCore/WebBook/` | `docs/client_doc/17-book-source-compatibility.md` |

## 4. 文档维护规则

1. 编号只增不改；新模块新增 `NN-topic.md` 并更新 `docs/client_doc/INDEX.md` 与本表。
2. 模块文档只保留**当前态口径**：直接写“现在是什么”，不写变更过程；过程记录留在 `docs/roadmap.md`、`docs/gap-analysis.md`、`docs/aegis/` 原处。
3. 每个要点带 `file:line` 锚点；行号必须真实，不确定就写 `TODO(待核实)`，未补全的 `TODO(待核实)` 不得当作结论引用。
4. 修改任一模块后同批更新对应文档；口径冲突显式标注两个口径。
5. `docs/` 下现有规划类文档（roadmap/gap-analysis/migration-map/aegis/testing/release/ux-optimization）保留原名与原口径，不被模块文档替代。

## 5. 关键约束（写代码前必读）

- 分层：Core 层不得引入 UIKit/SwiftUI；App 层只做接线，不复制业务逻辑。
- 数据库：单个 `DatabaseQueue`，读写串行；schema 变更需新增迁移，不要改 `schema-v1.sql` 已发布语义。
- 规则引擎/JS：外部输入不得触发崩溃——`RuleAnalyzer` 对不平衡规则记录 `parseError` 并容错返回，`AnalyzeRule.setContent(nil)` 按空内容处理；书源输入仍须在边界校验。
- 网络：默认会话信任任意证书（书源场景取舍）；更新检查与 WebDAV 备份/同步使用标准 TLS，WebDAV 默认拒绝 `http://`（需显式开启 `allowInsecureHTTP`）。
- Share 导入：扩展写 App Group `ShareInbox/` 独立任务文件，主 App 导入成功后才删除，失败保留重试；旧固定文件仅读兼容。
- 书源类型：`BookSource.getBookType` 做读取侧映射（3→0、4→3），导出保留原值。
- 平台：iOS 16+，Swift 5 语言模式；App Group `group.io.legado.app` 真机需签名。
- 不提交生成物：`Legado.xcodeproj` 由 `xcodegen generate` 生成。

## 6. 常用入口

- 启动/DI/深链：`App/LegadoApp.swift`、`App/DI/Container.swift`、`App/AppRouter.swift`
- 规则解析：`Sources/LegadoCore/Engine/AnalyzeRule.swift`
- 书源调度：`Sources/LegadoCore/WebBook/WebBook.swift`
- 分页：`Sources/LegadoCore/Reader/PageLayoutEngine.swift`
- 阅读器装配：`App/Views/Reader/ReaderContainerView.swift`
