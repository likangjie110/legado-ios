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

生成覆盖率数据可使用 `swift test --scratch-path .build-xcode --enable-code-coverage`。随后用 `xcrun llvm-cov report` 检查 SwiftPM 输出的测试二进制与 profile；产物位置会随工具链变化，可先用 `find .build-xcode -name '*.xctest' -o -name 'default.profdata'` 定位。阶段 3/5 会固定可复现报告命令与覆盖率阈值。

## App、Widget、Share 与 UI

`project.yml` 是 XcodeGen 工程事实来源。修改后先生成被忽略的工程，再构建 App 与扩展：

```bash
brew install xcodegen
xcodegen generate
xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```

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
- 六个书源 UI 场景依赖外网，和确定性 UI 子集分开运行并记录网络状态。
- AVSpeech / AVFoundation 播放、后台任务实际唤醒、系统 Share 面板及权限路径需设备或系统环境验证。
- UI / 快照通过不能替代 Core 测试；App build 不能证明界面行为。

## 文档检查

```bash
python3 scripts/check_docs.py
python3 -m unittest discover -s scripts/tests
```

检查器校验 Markdown 链接、索引可达性、必需章节、源码行号和模块文档复核日期。当前由本地手动运行，阶段 3 将其纳入统一门禁。

## 环境诊断与自动化状态

若 Xcode 命令因 `xcode-select` 指向 CommandLineTools 而失败，应为该命令指定已安装的 Xcode Developer Directory。保持设置在命令或当前 shell 内，不修改用户启动文件。`Legado.xcodeproj` 是生成物；工程配置只改 `project.yml`。

当前没有托管 CI 或 pre-commit hook。框架判定、发布现状与门禁进度见 [`CI.md`](CI.md)。
