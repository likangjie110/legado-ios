# 16 测试体系

> 状态：已核实（2026-10-24，Debug/Release Core、Release iOS 构建、70 个 UI 与 6 个快照）
> 来源：`Tests/`、`Package.swift`、`project.yml`、`docs/testing.md`；本机测试日志
> 维护：修改测试结构、测试数量口径或失败状态后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 两层测试

| 层 | 入口 | 框架 | 前置条件 |
|---|---|---|---|
| Core（`LegadoCore`） | `swift test` | Swift Testing（`@Test`/`@Suite`） | 无需 Xcode 工程 |
| App / UI | `LegadoUITests`（XCUITest） | XCTest | Xcode + 模拟器 |
| 视觉回归 | `LegadoSnapshotTests` | swift-snapshot-testing | Xcode + 模拟器（99% 像素精度，容忍运行时字体栅格化差异） |

- Core 层是日常主要验证手段：数据层、引擎、WebBook、解析器、Reader、TTS、备份、WebServer 均可在 macOS 直接跑。
- App 层启动参数：UI 测试默认以 `-uitest-reset -uitest-no-welcome` 保证确定性（`Tests/LegadoUITests/LegadoUITests.swift:5`、`:26-31`）。
- 测试环境与命令细节见 `docs/testing.md`。

## 2. 当前规模（2026-10-24 实测/清点）

| 指标 | 数值 | 依据 |
|---|---|---|
| Core 测试文件 | 101 | `Tests/LegadoCoreTests/*.swift` |
| Core `@Test` 声明 | 746 | `rg -c '@Test'` 汇总 |
| Core 运行时 suites | 127 | Debug/Release `swift test` 汇总行 |
| UI 测试方法 | 76 | `Tests/LegadoUITests/LegadoUITests.swift` |
| 快照测试方法 | 6 | `Tests/LegadoSnapshotTests/LegadoSnapshotTests.swift`（配置中心 4 组合 + 阅读器页 2 组合） |

## 3. 本次实测结果

- Core 命令：`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --scratch-path .build-xcode` 与同命令增加 `--configuration release`，均为 **746 tests / 127 suites 全通过**。
- Release App：`xcodebuild -project Legado.xcodeproj -scheme Legado -configuration Release -destination 'generic/platform=iOS Simulator' build` → **BUILD SUCCEEDED**，同时构建 App/Widget/Share。本机命令均设置同一 `DEVELOPER_DIR`。
- 完整 UI/快照（排除书源外网）：iPhone 18 Pro、iOS 27.0、`-parallel-testing-enabled NO -only-testing:LegadoUITests -only-testing:LegadoSnapshotTests`，排除下列 6 个用例 → **70 UI + 6 快照全通过**。保留模拟器默认签名与 App Group entitlement。
- 最后变更后定向复验数据库失败重试、Share 消费、滚动往返、TTS 控件、整书页和深链确认：**6 UI + 6 快照全通过**，覆盖最新 AppGroup 迁移及安全 XML 入口接线（`Tests/LegadoUITests/LegadoUITests.swift:34`、`:483`、`:1765`；`Tests/LegadoCoreTests/AppGroupTests.swift:35`；`Sources/LegadoCore/Engine/MarkupDocumentParser.swift:7`）。
- 书源外网用例是 `testNetworkImportEndToEnd`、`testSearchResultsEndToEnd`、`testSearchShelfToggleAndDetailState`、`testBookDetailEnhancements`、`testNetworkBookFirstPageShowsText`、`testBookDetailPage`；均调用镜像导入，不能只跳过两个 EndToEnd 就宣称无网络。真实网络用例本轮未运行，Core 对相同解析/失败聚合使用 mock（`Tests/LegadoUITests/LegadoUITests.swift:99`、`:268`、`:278`、`:299`、`:338`、`:381`、`:782`）。About 检查更新仍可访问公共发布端点，其 UI 测试断言结果提示。
- 原始探针重新链接当前 Core：`GET ?` 返回 invalid，CRLF/emoji TXT 完整读回，WebDAV PROPFIND 成功，6 个 JS 超时脚本的迟到写入数为 0，详情使用最终基址，音频外部通知不再推进队列。Release 专门验证 Fuzi 缓冲生命周期（`Tests/LegadoCoreTests/MarkupParsingTests.swift:6`），避免仅 Debug 绿灯掩盖优化构建解析失败。完整本机日志由本次修复会话保留，不写入发布树。
- 环境注意：本机 `xcode-select` 指向 CommandLineTools 时，增量编译偶发 `TestingMacros ... plugin not found`（Swift Testing 宏插件）；改用 Xcode 工具链（`DEVELOPER_DIR`）可稳定运行。命令语义与 `swift test` 相同。
- 默认书源相关用例 `DefaultDataTests.installWhenEmpty()` / `skipWhenNotEmpty()` 均通过；构建产物 `.build-xcode/out/Products/Debug/LegadoCore_LegadoCore.bundle/Contents/Resources/` 中已包含 `defaultBookSources.json`（`Package.swift:33-38`）。
- 操作提示：用 `swift test | tail` 观察时管道退出码是 `tail` 的 0，可能掩盖失败；以完整日志与 `EXIT:$?` 为准。

## 4. Mock 与隔离基础设施

- 网络：`HttpClient.init(session:)` 可注入自定义 `URLSession`（`Sources/LegadoCore/Http/HttpClient.swift:47`），测试用 ephemeral config + 自定义 `URLProtocol`（如 `Tests/LegadoCoreTests/UpdateCheckerTests.swift:24-28`、`DictQueryTests.swift:33-37`）。
- 自定义 hosts：`CustomHostsURLProtocol` 自身有单测（`CustomHostsURLProtocolTests`）。
- 共享状态：使用 `@Suite(.serialized)` 隔离共享 mock；JS 引擎测试验证了每引擎 VM 隔离、超时重建与重建上限（`LegadoScriptEngineSecurityTests.swift:8-63`）。
- 数据库：`AppDatabase.inMemory()`（`Sources/LegadoCore/Data/Database.swift:27-32`）。
- WebServer：使用真实 `NWListener` 集成测试（`P5RemainderTests.swift:369`）。

## 5. 覆盖映射（按模块）

| 模块 | 主要测试 |
|---|---|
| 数据层 | `MigrationTests`（含 v1 旧库升级）、`BookRepositoryTests`、`SourceRepositoryTests`、`CacheRepositoryTests`、`AppGroupTests`、排序器与密码 |
| 引擎 | `EngineRuleTests`、`EngineJsoupAndScriptTests`、`EngineXPathTests`、`LegadoScriptEngineSecurityTests`（连续超时/重建上限）、`KuwoRuleTests` |
| WebBook | `AnalyzeUrlTests`、`WebBookTests`、`WebBookFixTests`、`WebBookSearchTests`、`SearchResultAggregatorTests`、`BookSourceImportTests`、`CheckSourceTests`、`BookshelfUrlImporterTests`、`ExploreKindsTests`、`HttpClientResponseTests`（重定向最终 URL/响应头） |
| 解析器 | `ParserTests`、`P3AndP4Tests`、`P4P5Tests`、`LocalBookBOMTests`（UTF-8/UTF-16 BOM 字节偏移）、`ContentProcessorTests`、`RemoteBookImporterTests`、`DefaultTxtTocRulesTests` |
| Reader | `ReaderTapAndProgressTests`、`PageLayoutEngineUnifiedTests`（CoreText 断行/混排/长词/emoji）、`VolumePageTurnerTests`、`ComicFilterTests`、`ReadAloudMapperTests`、`ReaderAutoPagerTests`、`PreDownloadPolicyTests`、`ChapterListFilterTests`、`ReadRecordTrackerTests`、`ChineseConverterTests` |
| TTS/媒体/RSS | `P3AndP4Tests`（TTS）、`P4P5Tests`（HttpTts）、`P5RemainderTests`（AudioPlaylist）、`DanmakuParserTests`、`Rss*Tests` |
| 备份/WebServer | `P4P5Tests`、`P5RemainderTests`、`BackupRestoreFailureTests`（损坏 JSON/缺字段不写入）、`WebDavBackupSchedulerTests`、`BookshelfJSONTests`、`AndroidBackupImportTransactionTests`、`WebDavSecurityTests`、`BookExporterTests`、`ExportFileNameTests`、`ProgressSyncTests`、`ShareImportInboxTests`、`WebServerSecurityTests`、`WebServerRouterTests`、`WebServerRequestParsingTests` |
| 缺陷回归 | `SearchSnippetTests`、`RuleAnalyzerSafetyTests`、`WebBookTocPaginationTests`、`ChapterContentRequestGateTests`、`MediaStateMachineTests`、`RssArticleReplaceTests`、`BookSourceCompatibilityTests`、`DefaultBookSourceRegressionTests`、`WebDavSecurityTests`、`AppLinkTests`（Widget 深链含 `&`） |
| App/UI | `LegadoUITests`（导入/搜索/书架/设置/阅读器/RSS/媒体/深链/英文 UI 覆盖/Share 收件箱/WebDAV 明文拒绝）、`LegadoSnapshotTests`（配置中心 4 组合 + 阅读器页 2 组合） |

## 6. 已知测试缺口

- iOS `LegadoCoreTests` bundle 存在 GRDB/ZIPFoundation 链接问题、未进 scheme（`project.yml:193`），App 侧不能以该 target 跑 Core 单测。
- `WebDavAutoBackup` 执行器、`WebServerController` 映射、损坏 zip/多版本 Android 备份无直接测试；WebDAV 真实服务器/自签证书仅由策略单测 + UI 明文拒绝覆盖。
- Share 扩展共用同一份 Foundation 入队实现，目录/容器/写入失败有 Core 自动化；系统分享面板、UIKit 错误弹窗仍需设备验证。主 App 正常消费由 UI 覆盖，数据库拒写、事务回滚、并发、删除失败/收据重试由 Core 覆盖（`Tests/LegadoCoreTests/ShareImportInboxTests.swift:72`、`Tests/LegadoCoreTests/ShareInboxConsumerTests.swift:7`）。
- AVSpeech/AVFoundation 真机音频、真实 Cloudflare、Cookie 桥接、后台 TTS 仍需真机验证。
- 六个书源外网 UI 本轮跳过，不能把其历史结果当本轮结果；搜索成功用例只断言实际结果，失败提示由 Core 多源聚合测试覆盖（`Tests/LegadoUITests/LegadoUITests.swift:278`、`Tests/LegadoCoreTests/WebBookSearchTests.swift:46`）。
- 快照覆盖配置中心 4 组合 + 阅读器页 2 组合（`precision: 0.99`，容忍运行时字体栅格化差异）；搜索页无快照基线（`.searchable` 离屏伪影）。
- BGAppRefreshTask 只能在真机/系统调度下验证；当前只有注册/排期代码路径（App 启动与回前台）经 `xcodebuild` 构建与模拟器启动验证，未做后台唤醒实测。
- 已完整运行排除书源外网后的 70 个 UI 用例，完整 76 例仍需在可访问书源环境运行；本轮 6 个快照均通过（`Tests/LegadoUITests/LegadoUITests.swift:34`、`Tests/LegadoSnapshotTests/LegadoSnapshotTests.swift:66`）。
- 资源声明类缺陷（如 bundle 文件未在 `Package.swift` 声明）只有单测能暴露，发布前应以全量 `swift test` 为门禁。

## 7. 常用命令

```bash
swift build
swift test
```

```bash
xcodegen generate
xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```

```bash
xcodebuild test -scheme Legado -destination 'platform=iOS Simulator,name=iPhone 16'
```

- UI/快照测试**不要**附加 `CODE_SIGNING_ALLOWED=NO`：模拟器默认签名带 App Group entitlement，禁用会破坏共享数据库与 Share 验证。
- 书源网络用例可单独运行；日常回归用 `-skip-testing:LegadoUITests/LegadoUITests/<方法名>` 排除第 3 节列出的全部 6 条，避免镜像波动。

## 8. 关键锚点

- `Tests/LegadoUITests/LegadoUITests.swift:5` — UI 测试启动约定
- `Tests/LegadoUITests/LegadoUITests.swift:250` — 真实网络导入端到端
- `Tests/LegadoSnapshotTests/LegadoSnapshotTests.swift:14` — 快照固定视口
- `Tests/LegadoCoreTests/P4P5Tests.swift:54` — 默认书源安装断言
- `Sources/LegadoCore/WebBook/DefaultData.swift:10` — 默认书源静默加载
- `Package.swift:33-38` — 资源声明（含 `defaultBookSources.json`）
- `Sources/LegadoCore/Http/HttpClient.swift:55` — mock session / TLS 策略入口
- `Sources/LegadoCore/Data/Database.swift:27` — `inMemory` 测试库
- `project.yml:193` — iOS Core 测试 target 未进 scheme 的说明
