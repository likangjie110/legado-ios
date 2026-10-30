# legado-ios 剩余功能批次 2 实施计划（检测更新 / 多图标 / 替换JS / en校对 / 壁纸封面）

> **面向 AI 代理的工作者：** 必需子技能：`subagent-driven-development`（推荐，每任务一个实现 subagent + 规范/质量两段评审）或 `executing-plans` 逐任务实现。步骤使用复选框（`- [ ]`）语法跟踪进度。
> 每个任务独立可交付、独立可测试；任务间无共享编辑目标，但建议按 1→2→3→4→5 顺序执行（2 需要构建验证；5-1 全量加修饰符时注意与 4 的 UI 测试文件无冲突）。

**目标：** 完成 5 项遗留功能：检测更新（GitHub Releases + 公开仓库）、多启动图标（预置 4 套）、替换规则 JS 线程/超时修复、en 校对扩展（搜索/发现页 + 快照层）、壁纸背景透明度 + 封面规则 v2。

**架构：**
- 更新检查：`LegadoCore` 新增 `Update/UpdateChecker.swift`（纯逻辑 + HttpClient 注入，可单测），入口在 AboutView「检查更新」行，Alert 提示新版本并打开 Release 页。
- 多图标：4 张 1024×1024 PNG 预置进 bundle + Info.plist `CFBundleAlternateIcons` 预声明，设置中心（ConfigSettingsView）选择切换（`setAlternateIconName`）。
- 替换 JS：`ContentProcessor` 的全局单例串行队列改为 per-executor 队列 + 超时后弃用该 engine（Container 重建），`processed`/`processedTitle` 移出主线程。
- en 校对：扩展 `testEnglishUICoverage` 加「搜索页静态 chrome + 发现页频道列表」两屏（复用现有 seed）；快照层接入 `swift-snapshot-testing`（新 `LegadoSnapshotTests` target，仅高价值稳定视图建基线）。
- 壁纸/封面：四 Tab 及常用子页统一 `.scrollContentBackground(.hidden)`（共享修饰符）；封面规则 v2 = 书源 `coverRule` 字段解析应用 + 用户自定义封面（`customCoverUrl`）。

**技术栈：** Swift 5 / SwiftUI / GRDB / SwiftSoup / Fuzi / XcodeGen（project.yml）/ Swift Testing（LegadoCoreTests）/ XCUITest（LegadoUITests）/ swift-snapshot-testing（新增）。

**已确认决策（2026-08-25）：**
- 更新渠道：**公开仓库** `likangjie110/legado-ios-release`（App 匿名访问 releases/latest，不内置 token）。
- 多图标：**预置 4 套图标**（平台限制：`setAlternateIconName` 只能切到打包时预声明的图标，用户导入→运行时设为系统图标不可行）。

---

## 任务 1：检测更新（GitHub Releases）

**目标：** AboutView 新增「检查更新」，异步请求 `https://api.github.com/repos/likangjie110/legado-ios-release/releases/latest`，有新版弹 Alert（去更新/忽略），无新版/失败 Toast；版本号比较纯逻辑可单测。

**文件：**
- 创建：`Sources/LegadoCore/Update/UpdateChecker.swift`
- 创建：`Tests/LegadoCoreTests/UpdateCheckerTests.swift`
- 修改：`App/Views/AboutView.swift`（「关于」Section 加「检查更新」行）
- 修改：`App/Resources/{zh-Hans,en}.lproj/Localizable.strings`（新增 key：检查更新 / 发现新版本 / 已是最新版本 / 检查失败 / 去更新 / 忽略 / 更新日志等）
- 修改：`Tests/LegadoUITests/LegadoUITests.swift`（关于页断言兼容新行；新增 `testAboutCheckUpdate`）
- 运维：`gh repo create likangjie110/legado-ios-release --public --description "legado-ios release notes"`

- [ ] **步骤 0：建公开仓库**（一次性运维）
  ```bash
  gh repo create likangjie110/legado-ios-release --public --description "legado-ios 发布说明" --add-readme
  ```
  预期：创建成功（`gh auth status` 已确认账号 likangjie110，scope 含 repo）。

- [ ] **步骤 1：编写失败的版本比较测试**
  `UpdateChecker.compareVersions(_:_:) -> ComparisonResult`（纯函数：按 `.` 分段数字比较，忽略前缀 `v`，数字段数不等按 0 补齐）：
  ```swift
  @Test func compareVersions() {
    #expect(UpdateChecker.compareVersions("1.0", "v1.0.0") == .orderedSame)
    #expect(UpdateChecker.compareVersions("1.0.1", "1.0") == .orderedDescending)
    #expect(UpdateChecker.compareVersions("1.0.0", "1.0.1") == .orderedAscending)
    #expect(UpdateChecker.compareVersions("2.0", "10.0") == .orderedAscending)
    #expect(UpdateChecker.compareVersions("1.0.0-beta1", "1.0.0") == .orderedAscending) // 非数字段按 0 处理
  }
  ```
- [ ] **步骤 2：运行测试验证失败**
  `swift test --filter UpdateCheckerTests` → 预期 FAIL（CompareVersions 不存在）。

- [ ] **步骤 3：实现 UpdateChecker（纯逻辑 + 网络）**
  ```swift
  public struct UpdateInfo: Decodable {
    public let tagName: String   // JSON key tag_name
    public let htmlUrl: String   // html_url
    public let name: String?
    public let body: String?
  }
  public struct UpdateChecker {
    public let httpClient: HttpClient   // 注入复用
    public let repo = "likangjie110/legado-ios-release"
    public static func compareVersions(_ a: String, _ b: String) -> ComparisonResult { ... }
    public func latestRelease() async throws -> UpdateInfo {
      let res = try await httpClient.request(url: "https://api.github.com/repos/\(repo)/releases/latest")
      return try JSONDecoder().decode(UpdateInfo.self, from: Data(res.rawData))
    }
  }
  ```
  注意：HttpClient 返回 `StrResponse`，若没有 `rawData` 则 `Data(res.body.utf8)`；GitHub API 需 `Accept: application/vnd.github+json`（headers 参数）。限流 403 时抛错→上层 Toast（不单独实现重试）。

- [ ] **步骤 4：运行测试验证通过**
  `swift test --filter UpdateCheckerTests` → 预期 PASS。网络层用 URLProtocol mock（参考 `Tests/LegadoCoreTests/HttpClientUserAgentTests.swift` 的 `UserAgentMockProtocol` 模式）补 `latestRelease` 成功/403 两用例。

- [ ] **步骤 5：AboutView 接入**
  - AboutView 版本行下方加按钮行：`Button("检查更新") { await checkUpdate() }`，`@State var updateInfo/alertMessage`。
  - `checkUpdate()`：`UpdateChecker(httpClient: AppContainer.shared.httpClient)`；`compareVersions(latest.tagName, currentVersion)` `.orderedDescending` → `.alert("发现新版本 x.y.z", ...)` 两个按钮「去更新」`UIApplication.shared.open(URL(string: latest.htmlUrl)!)` /「忽略」；否则 `.toast("已是最新版本")`；失败 `.toast("检查更新失败")`。
  - 版本号继续用 `Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")`（现 AboutView.swift:6）。

- [ ] **步骤 6：补充文案 key（zh + en 各 4-6 条）**
  按现有惯例（key=中文原文、value=英文译文）加到两个 Localizable.strings；en 例如 "Check for updates" / "A new version %@ is available" / "You're up to date" / "Update check failed" / "Update" / "Later"。

- [ ] **步骤 7：UI 测试更新**
  - 现有关于页断言（LegadoUITests.swift:1029-1031、1157、1196-1197）若含整页 label 集合需补充「Check for updates」兼容；新增 `testAboutCheckUpdate`：进关于页 → 点「检查更新」→ 断言出现 toast（accessibilityIdentifier `toastMessage`）且不崩溃（网络在 CI 无网→走失败 toast 分支，也是合法通过）。

- [ ] **步骤 8：验证 + Commit**
  ```bash
  swift test && xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' test -only-testing:LegadoUITests/LegadoUITests/testAboutCheckUpdate
  git add -A && git commit -m "feat: 检测更新（GitHub Releases + 公开仓库）"
  ```

---

## 任务 2：多启动图标（预置 4 套）

**目标：** 内置 4 套备选图标（基于现 AppIcon 生成色调/背景变体），Info.plist 预声明 `CFBundleAlternateIcons`，设置中心「App 图标」Section 选择并 `setAlternateIconName` 切换。

**文件：**
- 创建：`App/Resources/icon1.png` ~ `icon4.png`（1024×1024，生成脚本一次性产物，脚本可留 `agent/` 或直接删除）
- 修改：`project.yml`（`info.properties` 加 `CFBundleIcons > CFBundleAlternateIcons`）
- 修改：`App/Views/Phase3Views.swift`（ConfigSettingsView 壁纸 Section 附近加「App 图标」Section）
- 修改：`App/Resources/{zh-Hans,en}.lproj/Localizable.strings`（App 图标 / 图标名称等）
- 测试：`Tests/LegadoUITests/LegadoUITests.swift` 新增 `testAlternateIconSection`（仅断言 UI 存在与点击不崩溃；模拟器不支持真换图标，`setAlternateIconName` 需 try? 容错）

- [ ] **步骤 1：生成 4 张变体图标**
  用 macOS Python + Pillow（或 ImageMagick，环境无则先 `pip3 install pillow`）基于 `App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png` 生成：红色/绿色/橙色/深色 背景变体（原图为蓝底翻书，可 hue 旋转或替换背景色，保持主体辨识度）：
  ```python
  from PIL import Image, ImageEnhance, ImageOps
  for name, hue in [("icon1", 0), ("icon2", 120), ("icon3", 30), ("icon4", 0)]:
      img = Image.open("App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png").convert("RGBA")
      # 变体1: 红底; 变体2: 绿底; 变体3: 橙底; 变体4: 深灰底
      ...
      img.save(f"App/Resources/{name}.png")
  ```
  需求:生成脚本允许一次跑,产物 commit;若 Pillow 不可用,可用 Swift 一次性脚本或 ImageMagick `convert -modulate`。

- [ ] **步骤 2：project.yml 预声明 alternate icons**
  在 `info.properties` 增加：
  ```yaml
  CFBundleIcons:
    CFBundlePrimaryIcon:
      CFBundleIconName: AppIcon
    CFBundleAlternateIcons:
      icon1: { CFBundleIconFiles: [icon1] }
      icon2: { CFBundleIconFiles: [icon2] }
      icon3: { CFBundleIconFiles: [icon3] }
      icon4: { CFBundleIconFiles: [icon4] }
  ```
  同时确认 `App/Resources` 下 png 会进 Copy Bundle Resources 且落在 bundle 根（XcodeGen sources 已含 App/Resources；若被编进子目录，则把 4 个 png 直接放 `App/` 下模拟 flatten 或改用 asset catalog `.appiconset` + `ASSETCATALOG_COMPILER_APPICON_NAME` 方案——**以构建后检查 `App.app/` 根目录含 icon1.png 为准**）。
- [ ] **步骤 3：构建验证资源位置**
  ```bash
  xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
  # 检查 Products 里 App.app 根目录含 icon1..4.png
  ```

- [ ] **步骤 4：设置中心 UI**
  ConfigSettingsView（Phase3Views.swift:946 附近）加「App 图标」Section：`@AppStorage("app_icon") var appIcon = "default"`，4 个选项预览（图标缩略图 + 名称：默认/红色/绿色/橙色/深色），`onChange` 调：
  ```swift
  try? UIApplication.shared.setAlternateIconName(name == "default" ? nil : name)
  ```
  失败（系统限制/超时）→ `.toast("图标切换失败")`。同步加 zh/en key。

- [ ] **步骤 5：UI 测试**
  `testAlternateIconSection`：进配置中心 → 断言「App 图标」Section 存在（en 模式「App Icon」）→ 点击某个预置图标项 → 不崩溃（`setAlternateIconName` 在模拟器/CI 可能抛错，已 try? 容错）。

- [ ] **步骤 6：验证 + Commit**
  ```bash
  xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' test -only-testing:LegadoUITests/LegadoUITests/testAlternateIconSection
  git add -A && git commit -m "feat: 多启动图标（预置4套 + 设置切换）"
  ```

---

## 任务 3：替换规则 JS 线程与超时修复

**目标：** ① 全局单例 `jsEvalQueue` 改为 per-executor 队列（一个书源卡死不影响其他书源）；② `processed`/`processedTitle` 移出主线程；③ 超时后丢弃该 executor（Container 重建 engine），孤儿线程作为已知代价（`ponytail:` 注释）。

**文件：**
- 修改：`Sources/LegadoCore/Parsers/ContentProcessor.swift`（`:132` 全局队列 → per-executor map；`:133-148` evaluateJS：超时记录标记）
- 修改：`App/DI/Container.swift`（`replaceRuleJsExecutor`/`_replaceRuleJsExecutors` 增加引擎废弃标记：ContentProcessor 超时回调 → 移除缓存，下次重建）
- 修改：`App/Views/Reader/ReaderContainerView.swift`（`:413-427` processed/processedTitle 渲染调用点改后台）
- 修改：`Tests/LegadoCoreTests/ContentProcessorTests.swift`（新增：per-executor 隔离用例 + 死循环真实复现（可选，若慢则用 sleep 长时模拟））

改变量小而关键的接口决策（实现时确认）：
- ContentProcessor.apply 现签名带 `jsExecutor`；新增可选参数 `executorIdentifier: String?`（nil 时用全局兜底队列）或直接以 `ObjectIdentifier` 作 key——由实现 subagent 选择更小 diff 的方案。
- 超时通知：`evaluateJS` 超时后回调 `onExecutorTimeout`（closure，默认 nil），Container 注入 → 从 `_replaceRuleJsExecutors` 移除并 `ponytail:` 注释孤儿线程上限（每个书源最多泄漏 1 个线程，可通过废弃 engine 的 JSContext 不再复用限制）。

- [ ] **步骤 1：编写失败的 per-executor 隔离测试**
  在 ContentProcessorTests 用现有 `ConcurrencyProbeExecutor` 变体：两个不同 executor 标识，executor A 卡死（sleep 2s），executor B 应仍能求得值（当前全局队列会阻塞 B 直到 A 完成，测试失败→证明问题）。
- [ ] **步骤 2：运行测试验证失败** → 预期 FAIL。
- [ ] **步骤 3：实现 per-executor 队列 + 超时标记**
  `private static var queues: [ObjectIdentifier: DispatchQueue]`（注意 static 并发访问加锁/OSAllocatedUnfairLock）；超时分支记录该 executor 超时次数或直接回调。
- [ ] **步骤 4：运行测试验证通过** → 预期 PASS；原并发探针用例（peakConcurrency==1）保持绿色（同 executor 内仍串行）。
- [ ] **步骤 5：Container 桥接废弃重建**
  ContentProcessor 超时回调 → `container` 移出 `_replaceRuleJsExecutors[sourceKey]`（下次 `replaceJSExecutor` 惰性重建新 `LegadoScriptEngine`）。
- [ ] **步骤 6：processed/processedTitle 移出主线程**
  `processed`（正文处理）与 `processedTitle` 改为：正文/标题变化时 `Task.detached { ContentProcessor.apply(...) }`，结果回主线程写 `@State`（`processedText`/`processedTitle` 缓存，body 直接渲染缓存值；渲染期间不再同步求值）。注意保持原有「无 jsExecutor 时字面替换」路径行为不变（可继续同步，成本低）。
- [ ] **步骤 7：验证**
  - `swift test`（ContentProcessorTests 全绿，含既有 491 基线不掉）
  - 手动/UI 冒烟：打开含替换 JS 规则的书源章节，确认正文/标题正常且 UI 不冻结（在 XCUITest 或模拟器观察）。
- [ ] **步骤 8：Commit**
  ```bash
  git add -A && git commit -m "fix: 替换规则JS per-executor队列+超时弃用+移出主线程"
  ```

---

## 任务 4：en 校对扩展（搜索/发现页）+ 快照层

**目标：** ① `testEnglishUICoverage` 新增「搜索页静态 chrome」「发现页频道列表」两屏断言（复用 `-uitest-seed-sources`/`-uitest-seed-misc`，不触发联网）；② 接入 `swift-snapshot-testing` 建快照基线（设置中心/搜索页静态区等高价值稳定视图，固定 trait）。

**文件：**
- 修改：`Tests/LegadoUITests/LegadoUITests.swift`（`:1133` testEnglishUICoverage 扩展两屏）
- 修改：`Package.swift`（加 `swift-snapshot-testing` 依赖）
- 修改：`project.yml`（加 `LegadoSnapshotTests` target：`bundle.unit-test`，`TEST_HOST`/`BUNDLE_LOADER` 指向 Legado.app，sources 仅 `Tests/LegadoSnapshotTests/`，加入 Legado scheme test targets）
- 创建：`Tests/LegadoSnapshotTests/LegadoSnapshotTests.swift`（首批 2-3 个视图基线）

- [ ] **步骤 1：扩展 testEnglishUICoverage（搜索页）**
  复用 `relaunchEnglish` + 已有 seeds；tap 搜索 Tab 后断言：
  - 搜索框 placeholder「Enter title/author」（`assertEnglishPhrases`）
  - 搜索历史「完美世界」（seed 预置）CJK 允许（种子数据在 allowlist 例外，或按中文原文 key 断言）
  - 打开范围/选项菜单断言「Search Scope」「Precise Search」「Full-text Search」
  - `assertNoCJKResidual` 扫描（白名单复用 `englishCJKAllowlist`）
  **不触发真实搜索**（不输入提交，避免联网流）。
- [ ] **步骤 2：扩展（发现页）**
  tap 发现 Tab 断言：发现频道列表显示「UI源A」「UI源B」（seed 源，CJK 白名单），`assertNoCJKResidual`；不 tap 进入具体源（避免请求远程 exploreUrl）。

- [ ] **步骤 3：跑 UI 测试验证**
  ```bash
  xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' test -only-testing:LegadoUITests/LegadoUITests/testEnglishUICoverage
  ```
  预期：全绿；若发现新 CJK 残留（两页动态格式串插值未命中 catalog 的 key）→ 修复文案（补 key 或加白名单，优先补 key）。

- [ ] **步骤 4：接入 swift-snapshot-testing**
  Package.swift：
  ```swift
  .package(url: "https://github.com/pointfreeco/swift-snapshot-testing", from: "1.17.0"),
  // 产品 .product(name: "SnapshotTesting", package: "swift-snapshot-testing") 仅给测试 target 用
  ```
- [ ] **步骤 5：project.yml 新增 LegadoSnapshotTests target**
  ```yaml
  LegadoSnapshotTests:
    type: bundle.unit-test
    platform: iOS
    sources: [Tests/LegadoSnapshotTests]
    dependencies:
      - target: Legado
      - package: SnapshotTesting
    settings:
      TEST_HOST: $(BUILT_PRODUCTS_DIR)/Legado.app/Legado
      BUNDLE_LOADER: $(TEST_HOST)
  ```
  scheme Legado 的 test targets 加入 LegadoSnapshotTests。（若链接问题复现——参考 LegadoCoreTests 曾因符号被弃用的历史——回退方案：不用新建 bundle，改用 XCUITest 侧 `XCUIScreen.main.screenshot()` 存 PNG 基线比对（参考现有 `contentTextPixelRatio` 模式），计划内实现 subagent 二选一，报告选型。）

- [ ] **步骤 6：首批快照（固定 trait）**
  用 `UIHostingController` 包视图 + `assertSnapshot(of:as:.image)`；固定：渲染尺寸 393×852@3x、`colorScheme` light/dark 两态、locale en/zh、关动画、用 seed 静态数据。首批目标：配置中心（ConfigSettingsView）与搜索页空态——最稳定、覆盖 4.2/4.3 视觉回归。
- [ ] **步骤 7：生成基线 + 验证**
  ```bash
  xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' test -only-testing:LegadoSnapshotTests
  ```
  首次跑生成基线（`--record` 或删除既有 baseline 后自动记录），二次跑全绿。
- [ ] **步骤 8：Commit**
  ```bash
  git add -A && git commit -m "test: en校对扩展搜索/发现页 + 快照层接入"
  ```

---

## 任务 5：壁纸背景透明度 + 封面规则 v2

**目标：** ① 四 Tab 主页面（书架/搜索/发现/我的）及常用子页 List/Form 加 `.scrollContentBackground(.hidden)`（共享修饰符），透出 RootTabView 底层的 WallpaperBackground；② 封面规则 v2：书源 `coverRule` 字段解析应用 + 用户自定义封面（`customCoverUrl`，相册导入存本地）。

**文件：**
- 修改：`App/Views/SharedViews.swift`（新增共享修饰符 `func listTransparentBackground()` = `.scrollContentBackground(.hidden)`）
- 修改：`App/Views/BookshelfView.swift:152`、`SearchView.swift:35`、`ExploreView.swift:12`、`SettingsView.swift:15`（四 Tab 主 List 应用修饰符；如页面需要材质背景则叠加 `.background(.regularMaterial)` 先例）
- 修改：常用子页（`Phase3Views.swift:34,556,642,977`、`MyDataViews.swift:14` 等，实施时按「设置中心/服务/数据/规则/管理」主要列表页批量加，四 Tab 为必改、其余尽量覆盖）
- 封面 v2：
  - 修改：`Sources/LegadoCore/Data/Records/BookSource.swift`（模型加 `coverRule: String?`；import/export JSON 兼容）
  - 修改：`Sources/LegadoCore/WebBook/WebBook.swift`（搜索/详情解析 `coverRule` 字段存到 Book）
  - 修改：`Sources/LegadoCore/Data/Records/Book.swift`（确认 `customCoverUrl` 字段与读写——已有字段，App 层未用）
  - 修改：`App/Views/SharedViews.swift`（`BookCoverView` 决策：`customCoverUrl` 优先 → `coverRule` 提取（AnalyzeRule.getString）→ 原 coverUrl 流程）
  - 修改：`App/Views/BookDetailViews.swift` 或详情页（「自定义封面」：相册导入 → 存 Documents → 写 Book.customCoverUrl 本地路径）
  - 测试：`Tests/LegadoCoreTests/CoverDisplayPolicyTests.swift` 扩展（coverRule 优先序）/ 新增 BookSource coverRule 解析单测

- [ ] **步骤 1：共享修饰符 + 四 Tab 应用**
  ```swift
  extension View {
    func listTransparentBackground() -> some View { self.scrollContentBackground(.hidden) }
  }
  ```
  四 Tab 主 List/Form 应用；确认书架/搜索/发现/我的在壁纸存在时背景透出（运行验证）。
- [ ] **步骤 2：常用子页批量应用**
  以「ConfigSettingsView、MyData、ToolViews、RuleViews、BookManage、RssViews」等列表页为主（若页面自身有 `.background` 材质则保留）；关键检查：**设置中心页**（Phase3Views.swift:977 Form）必须改——这是壁纸观感主入口。
- [ ] **步骤 3：运行验证**
  `xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build`；模拟器手动/截图确认壁纸透出（无壁纸时行为不变——`WallpaperBackground` 无图为 `Color.clear`）。
- [ ] **步骤 4：coverRule 字段（BookSource + Book + 解析）**
  模型加 `coverRule`（默认 nil，Codable roundtrip 兼容旧数据）；AI 书源导入时 `bookSource.coverRule` 落到 Book（与 coverUrl 同源提取）；导出 JSON 包含该字段。
- [ ] **步骤 5：BookCoverView 决策链 + 单测**
  优先级：`customCoverUrl`（本地文件存在）→ `coverRule` 非空则 `analyzeRule.getString` 提取 URL 成功 → 原 coverUrl/wifiOnly 逻辑 → 默认封面/首字回退。
  `CoverDisplayPolicyTests` 补：coverRule 提取成功/失败/空的纯逻辑用例。
- [ ] **步骤 6：详情页自定义封面**
  书详情页「自定义封面」入口：PhotosPicker（复用壁纸模式）→ 压缩存 `Documents/covers/<bookId>.jpg` → 写 `Book.customCoverUrl` → BookCoverView 立即生效；「恢复默认」清除。
- [ ] **步骤 7：验证 + Commit**
  ```bash
  swift test && xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
  git add -A && git commit -m "feat: 壁纸列表背景透明 + 封面规则v2(customCoverUrl/coverRule)"
  ```

---

## 自检记录（writing-plans 自检）

- **规格覆盖度：** 5 项全部映射任务（更新渠道=公开仓库、多图标=预置4套 已按用户决策落稿）；任务 4 快照层给出主方案+回退方案；任务 5 封面 v2 明确三种优先级。
- **占位符扫描：** 无「待定/TODO/后续」；每个任务含具体文件、测试代码骨架、验证命令。
- **类型一致性：** `UpdateChecker.compareVersions`、`listTransparentBackground()`、`coverRule`/`customCoverUrl` 在全文一致。
- **风险登记（执行时注意）：**
  - 任务 1：GitHub API 匿名限流 60/h（单次检查可接受）；AboutView 触碰 XCUITest 断言需同步更新；私有仓库不可能（已确认公开）。
  - 任务 2：alternate icon png 必须落 bundle 根（步骤 3 验证）；模拟器不支持换图标（try? 容错）。
  - 任务 3：静态共享队列并发访问需加锁；孤儿线程为已知代价（ponytail 注释）。
  - 任务 4：LegadoSnapshotTests 链接问题为最高风险（若复现走回退二选一，需在实现报告中明确选型）。
  - 任务 5：封面 v2 的 coverRule 语义以 Android BookSource 字段为准（`bookSource.coverRule`），若与现有解析结构不符，以「不破坏现有 coverUrl 提取」为底线。

## 执行交接

计划已保存到 `docs/aegis/plans/2026-08-25-unfinished-batch2.md`。执行方式：**subagent 驱动**——每个任务一个实现 subagent（fixer，pathScope 精确到该任务文件）+ 规范/质量两段评审（reviewer），逐任务 commit。
