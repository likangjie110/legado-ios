# 构建与测试

本文记录可复现命令和环境约束。当前测试规模与最近一次结果见 [`client_doc/16-testing.md`](client_doc/16-testing.md)；阶段验收不得以旧记录替代本轮输出。

## Core

`LegadoCore` 与 Core 测试通过 SwiftPM 构建。工具链要求见 `Package.swift`；源码使用 Swift 5 语言模式。Core 目前包含 Apple 系统框架依赖，需在受支持的 macOS 环境验证。

```bash
swift build
swift test --scratch-path .build-xcode
swift test --scratch-path .build-xcode --filter LegadoCoreTests.PageLayoutEngineUnifiedTests
swift test --scratch-path .build-xcode list
```

测试默认串行执行。共享 mock 状态的 suite 标记为 serialized；新增共享状态时沿用该隔离方式。保留命令真实退出码，例如不要用 `swift test | tail` 作为成功判据。

覆盖率门禁由完整本地流程执行：`swift test --enable-code-coverage --scratch-path .build-harness` 生成 SwiftPM LLVM 覆盖率报告，随后 `python3 -B scripts/check_coverage.py` 检查 `scripts/coverage-thresholds.json` 中的整体和关键域下限。报告缺失时先运行覆盖率测试；覆盖率低于门限时补充行为测试，只有新鲜报告证明基线变化后才调整阈值。

## App、Widget、Share 与 UI

`project.yml` 是 XcodeGen 工程事实来源。修改后先生成被忽略的工程，再构建 App 与扩展：

```bash
brew install xcodegen
xcodegen generate
xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' \
  -disableAutomaticPackageResolution -onlyUsePackageVersionsFromResolvedFile build
```

`project.yml` 的 `postGenCommand` 会把提交的 `XcodePackages/Package.resolved` 复制到生成工程的 `project.xcworkspace/xcshareddata/swiftpm/Package.resolved`，使 Xcode 的包解析与根目录 SwiftPM 锁文件隔离，避免改写 `Package.resolved`。

可用模拟器以 `xcrun simctl list devices available` 为准。使用具体设备运行 UI 测试：

```bash
xcodebuild test -scheme Legado \
  -destination 'platform=iOS Simulator,id=<SIMULATOR-UDID>' \
  -only-testing:LegadoUITests/LegadoUITests/<testMethod>
```

UI 与快照测试保留模拟器默认签名和 `group.io.legado.app` entitlement；不要设置 `CODE_SIGNING_ALLOWED=NO`。iOS `LegadoCoreTests` bundle 因 GRDB / ZIPFoundation 链接问题未加入 scheme，Core 测试入口为 SwiftPM。

UI 用例以 `-uitest-reset` 启动清理测试状态；本地阅读器用例使用 `-uitest-seed-reader` 预置书籍以避免网络依赖。优先用 accessibility 标识断言；懒加载列表复用 `scrollUntilFound` / `tapWhenHittable`。纯视觉回归需要像素或截图断言，不能只检查无障碍树中是否存在文字。界面、布局、路由或渲染数据改动需运行相关 XCUITest；没有相关用例时补充用例。

## 网络与设备边界

- Core HTTP 测试通过注入的 `URLSession` / `URLProtocol` 隔离网络；普通 Core 门禁不依赖公共书源镜像。
- `scripts/ci.sh` 默认运行 76 个确定性 UI 测试并跳过 6 个快照，保留模拟器签名与 App Group entitlement；快照需在固定渲染 Xcode/iOS 环境用 `scripts/ci.sh --snapshots` 单独运行（托管 runner 的字体渲染与本地基线不一致）。以下六个用例因依赖公共书源镜像或网络可用性而跳过：`testBookDetailEnhancements`、`testBookDetailPage`、`testNetworkBookFirstPageShowsText`、`testNetworkImportEndToEnd`、`testSearchResultsEndToEnd`、`testSearchShelfToggleAndDetailState`。
- 阶段 5 的实现 mutation 审计使用 `scripts/mutation_smoke.sh`；它在临时副本中运行三处故意破坏，要求对应测试失败，不修改当前工作树。
- AVSpeech / AVFoundation 播放、后台任务实际唤醒、系统 Share 面板及权限路径需设备或系统环境验证。
- UI / 快照通过不能替代 Core 测试；App build 不能证明界面行为。

## 文档检查

```bash
python3 scripts/check_docs.py
python3 -m unittest discover -s scripts/tests
```

检查器校验 Markdown 链接、索引可达性、必需章节、源码行号和模块文档复核日期。结构性错误阻塞提交 / CI；复核日期过期仅输出 `WARNING`，由每周 `docs-gardening` 写入漂移报告。完整门禁由 `scripts/ci.sh` 串联；逐项触发时机与修复方法见 [`quality-gates.md`](quality-gates.md)。

## 环境诊断与自动化状态

若 Xcode 命令因 `xcode-select` 指向 CommandLineTools 而失败，应为该命令指定已安装的 Xcode Developer Directory。保持设置在命令或当前 shell 内，不修改用户启动文件。`Legado.xcodeproj` 是生成物；工程配置只改 `project.yml`。

模拟器 UI 套件偶发 runner 崩溃时，xcodebuild 可能在所有用例通过后仍以 `TEST FAILED` 退出（exit 65）：崩溃后的诊断收集子进程经 `xcode-select` 解析 simctl，指向 CommandLineTools 时找不到该工具（2026-12-22 实测，均为 0 failures 后退出 65）。临时处置：`xcrun simctl shutdown all` 后重新 boot 目标模拟器并复跑套件（同日复跑 76/76 通过）。根治方法：`sudo xcode-select -s /Applications/Xcode.app`，使 xcode-select 永久指向已安装的 Xcode。

pre-commit / pre-push hooks 由 `scripts/install-hooks.sh` 安装到当前仓库的本地 Git 配置。GitHub Actions 配置已版本化，GitHub remote 与托管运行证据已在 2026-11-01 建立；仅文档变更的后续托管运行受账户计费限制未启动；默认分支已于 2026-12-23 切换为 `harnessing`，`docs-gardening` 于 2026-12-24 手动触发 run 51614382384（开启仓库 Actions PR 权限后）：报告生成、`docs/drift-report` 推送与创建 draft PR #1 均成功，因 `16-testing.md` 复核日期过期漂移未清，workflow 按设计失败。框架判定、发布现状与门禁进度见 [`CI.md`](CI.md)。
