# 测试指南

> 涵盖本地环境搭建（Core 层 SwiftPM + App 层 Xcode）与测试运行方式。以下所有命令均已在本机实际执行验证，命令前默认工作目录为项目根目录。

## 1. 概述

本项目分两层，测试方式不同：

- **Core 层**（`LegadoCore`，纯 Swift，`Sources/LegadoCore/`）：数据层、规则引擎、WebBook 调度、解析器、TTS、备份/WebDAV、局域网 Web 服务器等业务逻辑。**不依赖 UIKit/SwiftUI**，可在 macOS 上通过 SwiftPM 直接编译测试，**不需要 Xcode 项目**，是日常开发的主要验证方式。
- **App 层**（`App/`、`Widget/`）：SwiftUI 壳 + WidgetKit 扩展，需要 Xcode 构建，通过模拟器验证实际运行效果。

## 2. 快速开始

```bash
# Core 层：编译 + 跑全部测试（最常用，几秒内出结果）
swift build
swift test

# App 层：生成 Xcode 工程 + 构建
brew install xcodegen   # 若未安装
xcodegen generate
xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```

## 3. 环境要求

| 工具 | 用途 | 本机验证版本 |
|---|---|---|
| macOS | 运行环境 | 26.6 (Build 25G72) |
| Xcode | App 层构建、模拟器 | 26.6 (Build 17F113) |
| Swift 工具链 | `swift build` / `swift test`，随 Xcode 自带 | swift-driver 1.148.6 / Apple Swift 6.3.3 |
| Homebrew | 安装 xcodegen | 6.0.15 |
| XcodeGen | 由 `project.yml` 生成 `Legado.xcodeproj` | 2.46.0 |
| 网络 | 首次拉取 SwiftPM 依赖需访问 GitHub | — |

**关于 Swift 版本的一个细节**：`Package.swift` 声明 `swift-tools-version: 6.0`，这是为了让 `swift test` 能自动使用工具链自带的 **Swift Testing** 框架（裸 Command Line Tools 环境没有 XCTest）；但两个 target 都显式设置了 `.swiftLanguageMode(.v5)`，所以源码本身仍按 Swift 5 语言模式编写，没有开启 strict concurrency 严格检查。也就是说：**需要 6.0+ 的工具链，但代码是 Swift 5 语义**。

部署目标：iOS 16.0+ / macOS 13+（Core 库可独立跑在 macOS 上正是靠这个）。

## 4. 首次环境搭建

### 4.1 只验证 Core 层（推荐日常使用，不需要 Xcode）

```bash
cd legado-ios   # 项目根目录
swift build     # 首次会从 GitHub 解析并拉取依赖（GRDB.swift/SwiftSoup/Fuzi/ZIPFoundation），需要网络
swift test
```

依赖版本锁定在 `Package.resolved` 里：GRDB.swift 7.11.1、SwiftSoup 2.13.7、Fuzi 3.1.3、ZIPFoundation 0.9.20。首次解析完成后会缓存在 `.build/`（已 gitignore），之后离线也能编译。

### 4.2 完整 App 层搭建（需要看界面/跑模拟器时）

```bash
brew install xcodegen              # 若未安装；本机装在 /opt/homebrew/bin/xcodegen
xcodegen generate                  # 由 project.yml 生成 Legado.xcodeproj
```

`Legado.xcodeproj` 是生成物，已在 `.gitignore` 中排除——**改动工程配置要改 `project.yml`，然后重新 `xcodegen generate`，不要直接改 `.xcodeproj`**。

之后可以直接用 Xcode 打开 `Legado.xcodeproj` 运行，或走第 6 节的命令行方式。

## 5. Core 层测试（`swift test`）

测试框架用的是 **Swift Testing**（`@Suite`/`@Test`，不是 XCTest），输出里 `◇` 表示开始、`✔` 表示通过。

### 5.1 基本命令

```bash
swift build    # 只编译，不跑测试
swift test     # 编译并跑全部测试
```

### 5.2 只跑指定 Suite 或单个测试

`--filter` 接受正则，格式是 `<test-target>.<test-case>` 或 `<test-target>.<test-case>/<test>`：

```bash
# 跑整个 Suite
swift test --filter LegadoCoreTests.TxtParserTests

# 跑单个测试方法
swift test --filter "LegadoCoreTests.TxtParserTests/bestRuleSelected"
```

### 5.3 列出所有测试

```bash
swift test list
```

想知道某个 Suite/测试的准确名字用来配合 `--filter` 时，先跑这个最快。

### 5.4 并行执行

```bash
swift test --parallel   # 默认是 --no-parallel
```

### 5.5 代码覆盖率

```bash
swift test --enable-code-coverage

xcrun llvm-cov report \
  .build/arm64-apple-macosx/debug/LegadoCorePackageTests.xctest/Contents/MacOS/LegadoCorePackageTests \
  -instr-profile .build/arm64-apple-macosx/debug/codecov/default.profdata \
  -ignore-filename-regex='\.build|Tests/'
```

⚠️ **踩坑提醒**：`llvm-cov report` 要紧跟在 `swift test --enable-code-coverage` 之后跑，中间不要插入普通的 `swift build`/`swift test`——那样会让编译产物比 profile 数据新，`llvm-cov` 会报 "profile data may be out of date" 并拒绝读取。如果遇到这个报错，重新跑一次 `swift test --enable-code-coverage` 再生成报告即可。

`.xctest` 二进制路径可能随工具链版本略有差异，找不到时用：

```bash
find .build -iname "*.xctest" -maxdepth 4
```

### 5.6 当前测试内容速览

写作本文档时：**139 个测试，37 个 Suite，全部通过**（项目仍在快速迭代，具体数字会变化，以 `swift test` 结尾的汇总行或 `swift test list` 的实际输出为准）：

- **数据层**：MigrationTests、BookRepositoryTests、SourceRepositoryTests、CacheRepositoryTests、ChapterContentStoreTests、DefaultDataTests
- **规则引擎**：RuleAnalyzerTests、RegexAnalyzerTests、JsonPathTests、JsoupAnalyzerTests、XPathAnalyzerTests、AnalyzeRuleTests、ScriptEngineTests
- **WebBook 调度**：AnalyzeUrlTests、AnalyzeUrlBaseUrlTests、WebBookTests、WebBookFixTests、WebBookSearchTests、BookSourceImporterTests、BookSourceNetworkImportTests
- **解析器**：TxtParserTests、TextDecoderTests、TextFileReaderTests、EpubParserTests、LocalBookImporterTests、PageLayoutEngineTests
- **TTS/媒体**：TtsControllerTests、HttpTtsEngineTests、AudioPlaylistControllerTests
- **备份/网络**：BackupManagerTests、AndroidBackupAESTests、AndroidBackupImporterTests、WebDavClientTests、ChapterDownloaderTests
- **Web 服务器**：WebServerRouterTests、WebSocketFrameTests、LegadoWebServerIntegrationTests（真实 `NWListener` + `URLSession` 集成测试，不是 mock）

网络相关测试都是通过 `URLProtocol` mock 隔离的，不依赖真实外网。涉及共享 mock 状态的 Suite（`WebBookTests`、`WebBookFixTests`、`WebBookSearchTests`、`BookSourceImportTests` 等）标了 `@Suite(.serialized)`，避免并行跑测试时互相污染状态——新增测试如果也用了共享 mock，记得加这个。

## 6. App 层构建与验证（Xcode / 模拟器）

### 6.1 构建

```bash
xcodegen generate
xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```

这会连 `Legado` 主 App 和 `LegadoWidget` 扩展一起构建，验证通过（`** BUILD SUCCEEDED **`）。

### 6.2 已知问题：`xcodebuild test` 目前跑不通

在当前 `project.yml` 配置下，直接跑：

```bash
xcodebuild test -scheme Legado -destination 'platform=iOS Simulator,name=iPhone 17'
```

会在链接 `LegadoCoreTests` 测试 bundle 时失败，报一长串 GRDB / ZIPFoundation 符号 `Undefined symbols for architecture arm64`（比如 `GRDB.DatabaseQueue.read`、`ZIPFoundation.Archive.__allocating_init` 等）。原因是 `LegadoCoreTests` 通过 `TEST_HOST` 寄宿在 `Legado.app` 下，SwiftPM 包依赖没有正确链接进测试 bundle。Xcode 图形界面里 Cmd+U 跑测试会遇到同样的问题。

在这个问题解决之前：

- **逻辑/数据层测试**：用第 5 节的 `swift test`，完全不受影响，稳定通过。
- **App 实际运行验证**：用下面 6.3 节的模拟器安装/启动流程代替 `xcodebuild test`。

后续要修复的话，可以从 `project.yml` 里 `LegadoCoreTests` target 的 `dependencies`/链接配置和 `TEST_HOST` 设置排查。

### 6.3 模拟器安装启动验证（`xcodebuild test` 的替代方案）

```bash
# 查看本机可用模拟器
xcrun simctl list devices available

# 拿到刚才构建产物的实际路径（DerivedData 下带随机哈希，用 -showBuildSettings 取准确值）
APP_PATH="$(xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' -showBuildSettings 2>/dev/null | awk -F '= ' '/ BUILT_PRODUCTS_DIR/{print $2; exit}')/Legado.app"

xcrun simctl boot "iPhone 17"                 # 已经启动会报错，忽略即可
xcrun simctl install "iPhone 17" "$APP_PATH"
xcrun simctl launch "iPhone 17" io.legado.app

# 确认进程真的活着
xcrun simctl spawn "iPhone 17" launchctl list | grep legado
```

本机当前已安装的模拟器：iPhone 17 Pro / iPhone 17 Pro Max / iPhone 17e / iPhone Air / iPhone 17（均为 iOS 26.5）；实际可用设备以 `xcrun simctl list devices available` 输出为准。

上面这套流程也可以直接用 Claude Code 的 `/run` 技能自动跑一遍。

### 6.4 Xcode 图形界面

打开 `Legado.xcodeproj`，选 `Legado` scheme + 一个模拟器，Cmd+R 运行即可。Cmd+U 跑测试目前会遇到 6.2 提到的链接问题。

### 6.5 UI 测试（必须）

**项目规范：任何 UI/布局/路由/渲染数据改动，必须用 XCUITest 验证后才能算完成；只 build 不算 UI 验证。没有现成用例时要新增一个。**

UI 测试目标 `LegadoUITests` 可以单独跑（不受 6.2 的 `LegadoCoreTests` 链接问题影响）：

```bash
# 跑单个 UI 用例
xcodebuild test \
  -project Legado.xcodeproj \
  -scheme Legado \
  -destination 'platform=iOS Simulator,id=<设备UDID>' \
  -only-testing:LegadoUITests/LegadoUITests/<用例名>

# 跑多个
xcodebuild test -project Legado.xcodeproj -scheme Legado \
  -destination 'platform=iOS Simulator,id=<设备UDID>' \
  -only-testing:LegadoUITests/LegadoUITests/用例A \
  -only-testing:LegadoUITests/LegadoUITests/用例B
```

约定：

- 每个 UI 测试以 `-uitest-reset`（清库与章节缓存）启动，保证状态确定；本地阅读器用例加 `-uitest-seed-reader` 预置本地书，零网络。
- UI 断言优先走无障碍标识（`accessibilityLabel`），列表懒加载元素用 `scrollUntilFound`/`tapWhenHittable`。
- 纯视觉类回归（如首页空白、图标栏）不能只看 `staticTexts.exists`——无障碍树看不出「渲染空白」，需要加像素级断言（参考 `contentTextPixelRatio()`）或用模拟器截图 OCR 复核。

设备 UDID 用 `xcrun simctl list devices available` 查询。

## 7. 常见问题

- **`swift build`/`swift test` 首次很慢或失败**：一般是在解析依赖，需要能访问 github.com；网络恢复后重跑通常就好，解析过的会缓存在 `.build/` 里。
- **`xcodegen: command not found`**：没装或不在 PATH，`brew install xcodegen`。
- **Xcode 里项目结构和最新代码对不上**：改了 `project.yml` 后忘记重新 `xcodegen generate` 了；`.xcodeproj` 是生成物，别手动改。
- **`xcodebuild test` 报链接错误**：见 6.2，已知问题，用 `swift test` + 6.3 的模拟器验证代替。

## 8. 相关文档

- [`migration-map.md`](migration-map.md) — Android → iOS 逐项映射明细
- [`release.md`](release.md) — TestFlight 发布准备步骤

## 9. 代码规范 / CI

目前项目没有配置 SwiftLint / SwiftFormat，仓库里也没有 CI workflow（`.build/` 下第三方依赖自带的 `.github/workflows` 是它们各自仓库的，跟本项目无关）。
