# 16 测试体系

> 状态：测试入口、门禁与 Core 结果于 2026-12-24 复核（818 tests / 141 suites，覆盖率 81.45%）；App 构建与确定性 UI / 快照结果沿用 2026-11-01～2026-11-06 实测记录；Release、外网与真机结果分别标注边界。
> 来源：`Tests/`、`Package.swift`、`project.yml`、`scripts/`、`docs/testing.md` 与当前命令输出。
> 维护：改测试结构、计数、门禁或失败状态后同批更新；文档入口见 `INDEX.md`。

## 1. 测试层级

| 层 | 入口 | 框架 | 前置条件 |
|---|---|---|---|
| Core | `swift test` | Swift Testing | SwiftPM；macOS 开发环境 |
| App / UI | `LegadoUITests` | XCUITest | Xcode 与 iOS Simulator |
| 视觉回归 | `LegadoSnapshotTests` | swift-snapshot-testing | Xcode 与 iOS Simulator |

Core 是日常主要验证入口。UI / 快照用例需保留模拟器默认签名与 App Group entitlement；关闭签名会破坏共享数据库和 Share 测试。运行方式与环境诊断见 [`../testing.md`](../testing.md)。

## 2. 当前规模

| 指标 | 数量 | 依据 |
|---|---:|---|
| Core 测试文件 | 111 | `Tests/LegadoCoreTests/` |
| Core `@Test` 声明 | 818 | Swift Testing 全量运行输出（参数化用例按 runtime test 计数） |
| Core runtime suites | 141 | Swift Testing 汇总输出 |
| UI 测试方法 | 82 | `Tests/LegadoUITests/*.swift`；按产品流拆为 13 个文件 |
| 快照测试方法 | 6 | `Tests/LegadoSnapshotTests/LegadoSnapshotTests.swift` |

## 3. 最近实测基线

- 2026-12-24：`swift test --disable-automatic-resolution --enable-code-coverage --scratch-path .build-harness`（Xcode 27.3 工具链）→ **818 tests / 141 suites 全通过**；`scripts/check_coverage.py` → Core 覆盖率 **81.45%**（9,414 / 11,558），整体 80.0% 与 Data / Engine / Http / Media / Parsers / Reader / Tts / WebBook / WebServer 域下限通过。
- 2026-11-01：`swift test --enable-code-coverage` → **818 tests / 141 suites 全通过**。
- 2026-11-01：SwiftPM Core 覆盖率 → **9,393 / 11,536 executable lines，81.42%**；`scripts/check_coverage.py` 执行 80.0% 总下限及 Data / Engine / Http / Media / Parsers / Reader / Tts / WebBook / WebServer 域下限。
- 2026-11-01：Xcode 27.1 下 `xcodegen generate` 与 `xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build` 通过，构建 App、Widget 与 Share。
- 2026-10-31：T1 拆分后重新执行 `xcodebuild build-for-testing`，默认模拟器签名下 UI 与快照 target 构建成功。
- 2026-11-01：iPhone 18 Pro（iOS 27.0）确定性 UI **76/76 通过**；快照 **6/6 在固定渲染环境单独执行**通过（默认 `scripts/ci.sh` 跳过 `LegadoSnapshotTests`；固定渲染环境用 `scripts/ci.sh --snapshots` 单独执行。托管 runner 的 Xcode/iOS 字体渲染与本地基线不一致）。运行排除六个依赖公共镜像或网络状态的书源用例。
- 2026-11-06：固定渲染环境（Xcode 27.1 / iPhone 18 Pro iOS 27.0）按同一命令复验 `LegadoSnapshotTests`，**Executed 6 tests, with 0 failures**；本次未重跑 76 个确定性 UI 用例。
- 2026-10-31：iPhone 18 Pro（iOS 27.0）全部 **6 个快照通过**；其中配置中心 4 种语言 / 外观组合，Reader 页面 2 个基线。
- 2026-12-24 复核重跑了 Core 全量测试与覆盖率；未重跑 App 构建、确定性 UI、快照、Release Core tests、六个外网书源用例或真机测试，沿用上方已注明日期的记录，不作为本轮结果。

测试管道要保留真实退出码；`swift test | tail` 的退出码可能只反映 `tail`。若 `xcode-select` 指向 CommandLineTools，应使用已安装的 Xcode Developer Directory 执行 Xcode 相关命令。

## 4. 隔离与测试替身

- HTTP 客户端接受注入的 `URLSession`；Core 测试用 ephemeral session 和 `URLProtocol` stub（`Sources/LegadoCore/Http/HttpClient.swift:60-77`）。
- 数据库测试通过 `AppDatabase.inMemory()` 创建隔离库（`Sources/LegadoCore/Data/Database.swift:27-32`）。
- 共享 mock 用例以 serialized suite 隔离；JavaScript 测试覆盖求值截止时间、超时后的重建和重建上限。
- WebServer 路由与请求解析测试覆盖真实 listener 集成和边界输入。
- Xcode iOS `LegadoCoreTests` bundle 因 GRDB / ZIPFoundation 链接配置问题没有加入 Legado scheme；Core 自动化以 SwiftPM 为准（`project.yml:140-154`、`project.yml:188-201`）。

## 5. 测试覆盖地图

| 模块 | 主要测试 |
|---|---|
| 数据层 | `MigrationTests`、Repository tests、`AppGroupTests`、排序与密码测试 |
| 引擎 | `EngineRuleTests`、XPath / Jsoup tests、`RuleAnalyzerSafetyTests`、JavaScript deadline / security tests |
| WebBook | `WebBookTests`、search / import / pagination tests、`BookSourceCompatibilityTests`、`DefaultBookSourceRegressionTests` |
| 解析器 | `ParserTests`、BOM / UTF-16 tests、`ContentProcessorTests`、EPUB / remote import tests |
| Reader | `PageLayoutEngineUnifiedTests`、`ReaderBookPaginationMapTests`、reader state / pagination / tap / progress / auto-page tests |
| TTS / Media / RSS | TTS session / state-machine tests、`DanmakuParserTests`、RSS fetch / import / pagination tests |
| Backup / WebServer | `BackupRestoreFailureTests`、WebDAV security / scheduler tests、WebServer request / router / security tests |
| App / extensions | `LegadoUITests` 覆盖导入、搜索、书架、阅读器、RSS、媒体、深链、Share 和 WebDAV；快照覆盖设置与阅读器页 |

## 6. 未覆盖或非稳定门禁项

- 六个书源外网 UI 场景依赖镜像和公共网络；`scripts/ci.sh` 排除这些用例并运行 76 个确定性 UI 测试、默认跳过快照；固定渲染环境用 `scripts/ci.sh --snapshots` 运行 6 个快照，在线样本单独报告。相关方法见 `Tests/LegadoUITests/LegadoUITestsSourceAndNetwork.swift:94-242` 与 `Tests/LegadoUITests/LegadoUITestsPhase1.swift:151-184`。
- 真机 AVSpeech / AVFoundation、后台任务实际唤醒、系统 Share 面板与权限路径仍需设备 / 系统环境验证。
- `WebDavAutoBackup` 完整执行器、`WebServerController` 映射、损坏 zip 和多版本 Android 备份仍缺直接端到端覆盖。
- 2026-11-01 本地覆盖率报告显示 Core 源码行为行覆盖率为 81.42%（9,393 / 11,536）；当前门禁阈值为总计 80.0%，关键域下限见 `scripts/coverage-thresholds.json`。
- 阶段 5 mutation 审计通过：`scripts/mutation_smoke.sh` 在临时副本中故意破坏 RuleAnalyzer 诊断、WebServer 负数 `Content-Length` 校验和 Android 备份无效成员校验，三处均由 Core 测试检测到失败；日志目录由脚本输出。
- 阶段 3 已加入 Xcode target / 产品导入结构检查、T1–T8 品味检查、Core UI 框架边界、覆盖率、文档检查、改动 Swift 格式、pre-commit / pre-push、OSV 与 GitHub Actions。门禁清单见 [`../quality-gates.md`](../quality-gates.md)。
- 2026-11-01 托管 CI run 41280797250 通过，Dependency security 托管扫描成功；后续仅文档提交的托管运行因账户计费限制未启动（2026-11-06 复核）。默认分支于 2026-12-23 切换为 `harnessing`；2026-12-24 首次手动触发 `docs-gardening` run 51606763337 验证了报告生成与 `docs/drift-report` 推送，开启仓库 Actions PR 权限后重跑 51614382384 创建 draft PR #1（当时漂移为本篇复核日期过期）；本篇于 2026-12-24 复核后已更新日期。
- Core pagination 已移除 UIKit / AppKit 字体构造；本轮重新运行 `PageLayoutEngineUnifiedTests`、Core 全量测试及 Reader UI / snapshots，分别通过。后续 Reader 重构仍需按改动范围补定向回归。

## 7. 常用命令

```bash
scripts/ci.sh
scripts/install-hooks.sh
python3 -B scripts/check_coverage.py
swift build
swift test --scratch-path .build-xcode
xcodegen generate
xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
xcodebuild test -scheme Legado -destination 'platform=iOS Simulator,name=iPhone 16'
```

UI / snapshot tests must use simulator signing and the `group.io.legado.app` entitlement. Do not add `CODE_SIGNING_ALLOWED=NO`.

## 8. 关键锚点

- `Package.swift:33-46` — SwiftPM Core / tests and resources
- `project.yml:138-152` — iOS Core test target
- `project.yml:187-200` — scheme build / test targets
- `Tests/LegadoUITests/LegadoUITestSupport.swift:27-31` — UI test launch setup
- `Tests/LegadoSnapshotTests/LegadoSnapshotTests.swift:14` — snapshot viewport setup
- `scripts/ci.sh:1`、`scripts/check_architecture.py:1`、`scripts/check_quality.py:1` — 本地构建、结构和品味门禁
- `scripts/hooks/pre-commit:1`、`scripts/hooks/pre-push:1` — 提交与推送钩子
