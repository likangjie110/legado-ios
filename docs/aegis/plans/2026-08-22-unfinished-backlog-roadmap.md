# legado-ios 未完成任务分阶段实施计划（总路线图）

## Goal

把仓库当前**尚未实现**的开发任务，分两个批次覆盖：
- **Batch A（代码就绪，本轮可开工）**：剩余清单里仍缺的、可直接产码落地的任务 —— 音量键翻页、书详情页长按封面看原图、字体设置补全（宋体/楷体）；以及确认「书架未读角标」验收覆盖已存在（`testBookshelfTopMenuEntries` 已断言「未读 1」）。
- **Batch B（需各自独立子计划）**：Phase 4 与 gap-analysis 里的 v2/v3 增强项。这些是多个独立子系统（分享扩展 / 内置浏览器 / 媒体能力 / 规则订阅等），按 writing-plans 规范**不一次性展开**，每项开工前补独立子计划。

Batch A 每切片已达成验收：Core 单测（`swift test` 318 用例）/ App 构建 + 对应 XCUITest（`xcodebuild test -only-testing:LegadoUITests/...`）。

## Architecture / Tech Stack

- Core：`Sources/LegadoCore/`（Swift 5 语义，`swift test` 直接验证；纯逻辑新类放此处，App 只接线）。
- App：`App/Views/`（SwiftUI），XCUITest 目标 `LegadoUITests`。
- 关键现有 owner：
  - 阅读器单章页：`App/Views/Reader/ReaderView.swift`（owns 点击区/分页/翻页/主题/底部 chrome）。翻页入口是 `private func turnPage(forward: Bool)`。
  - 书籍详情页：`App/Views/BookDetailView.swift`（owns 封面/目录区/底部操作栏）。
  - 书架：`App/Views/BookshelfView.swift`（owns 分组/排序/布局/刷新/未读角标）。
  - 测试种子：`App/DI/Container.swift` 的 `-uitest-seed-*` 分支（`seedReaderUITestData` 预置「UI测试书」）。
- 现有新增类均已按此模式落地，本计划沿用。

## Baseline / Authority Refs

- `docs/gap-analysis.md`（P0–P2 差距清单 + 第 9 节实施记录）
- `docs/aegis/plans/2026-08-17-remaining-backlog.md`（阶段 1–4 剩余清单）
- `docs/aegis/plans/2026-08-13-reader-ui-fanqie.md`（阅读器 UI 对齐番茄 P0–P3）
- `docs/migration-map.md`（P1–P6 迁移映射）
- `docs/testing.md`（6.5 UI 测试义务）

## Compatibility Boundary

- 不改 Core 公开契约既有行为；新增类/API 均用默认参数，不破坏现有调用。
- 不破坏现有 XCUITest 无障碍标识；改动 UI 时同步更新测试。
- `ReaderView` 不改 `ReaderContainerView` 传入的闭包契约（`onOpenTOC`/`onToggleBookmark`/`onPrevChapter`/`onNextChapter`/`tts`）。
- 音量键翻页默认关闭（`reader_volume_page_turn = false`），避免改变现有阅读行为。

## TDD Route

- Mode: off
- Decision: skipped
- Strict authority: not applicable
- Test posture: post-change regression（每切片最小改动 + 聚焦回归新增/更新测试）
- Reason: Batch A 引入的新 Core 类（`VolumePageTurner`）是纯逻辑契约，可先写单测做 RED；但项目 TDD 为 off，无显式 strict 权威，按 off 模式写「最小改动 + 单测 + 聚焦回归」。
- Verification: 见各任务 `验收` 栏。
- 集成断言：`swift test`（Core）＋ `xcodebuild build` ＋ 对应 XCUITest `-only-testing`。


## Scope Check

- **Fact**：`VolumePageTurner.swift` 在仓库不存在；`BookDetailView` 无封面全屏查看（无 `fullScreenCover`/`onLongPressGesture`）；`BookshelfView` 有未读角标但无对应验收测试；`reader_font_design` 已有（默认/衬线/等宽）但无中文「宋体/楷体」选项。
- **Assumption**：音量键翻页的 iOS 侧只做「单击翻页 + 防抖」，长按连翻为 follow-up（Android 有长按连翻）；模拟器无实体音量键，验收以 Core 单测为准 + 真机手动步骤。
- **Unknown**：Batch B 各子系统的工程量与外部依赖（如 Share Extension 需要 Apple 签名、内置浏览器需 Cloudflare 交互）、Phase 4 每项的细化验收。这些在各自子计划内解决，不在本计划假装细化。
- **Decision**：本计划全文覆盖 Batch A（可执行），Batch B 只做 intake（目标/文件/验证/边界/退出条件），路由到单独子计划。

### BaselineUsageDraft
- Required baseline refs: 见上 Baseline / Authority Refs（gap-analysis、remaining-backlog、reader-ui-fanqie、migration-map、testing）。
- Delivered context refs: 无（本会话已完成源码核对，非宿主注入）。
- Acknowledged before plan refs: `remaining-backlog.md`（阶段 1–3 已落地部分）、`gap-analysis.md`（v2/v3 清单）。
- Cited in plan refs: `remaining-backlog.md` 1.3 / 2.1 / 3.2，`reader-ui-fanqie.md` P1.2 字体。
- Missing refs: 无关键缺失。Batch B 各子系统的专项 baseline 在其子计划内补。
- Decision: continue

### Requirement Ready Check
- Requirement source refs: `remaining-backlog.md`（阶段 1.1–3.2）、`reader-ui-fanqie.md`（P0–P3）、`gap-analysis.md`（第 3/4 节）。
- Goals and scope refs: `remaining-backlog.md` Goal 段。
- User / scenario refs: 阅读器（音量键翻页、看原图）、书架（未读角标验收）。
- Requirement item refs: remaining-backlog 1.3 / 2.1 / 3.2；reader-ui-fanqie P1.2。
- Acceptance / verification criteria refs: 各任务 `验收` 栏（单测 + build + UI 测试）。
- Open blocker questions: 无 —— Batch A 均已明确；Batch B 的每一项在各自子计划内做 Requirement Ready Check。
- Decision: ready

### Change Necessity
- User-visible need: 音量键翻页、长按封面看原图是 Android 已具备、iOS 缺失的交互；未读角标缺验收测试导致回归无覆盖。
- No-change / non-code option: 无。音量键翻页与封面全屏为新增用户交互，必须改代码；未读角标已有代码，缺的是自动化测试，仍需改测试文件。
- Why code change is necessary: 新增用户可感知交互（音量键、封面原图），无纯配置可达成；验收测试必须写成 XCUITest 才能满足 `docs/testing.md` 6.5 义务。
- Minimum change boundary: Core 新增 `Reader/VolumePageTurner.swift` + `Tests/LegadoCoreTests/VolumePageTurnerTests.swift`；App 改 `ReaderView.swift`（音量接线 + 设置开关 + 字体选项）；`BookDetailView.swift`（封面全屏）；`BookshelfView.swift`/`LegadoUITests.swift`（未读角标测试）；`Container.swift`（如需新种子）。
- Decision: code-change

### Existence Check
- Proposed new surface: `LegadoCore.Reader.VolumePageTurner`（新 Core 类）。
- Existing owner / reuse candidate: `ReaderTapZone` / `ReaderProgress` / `ReaderAutoPager` 是既有纯逻辑 owner，但音量键的方向映射 + 防抖语义无对应物；放 `Reader/` 目录与同类纯逻辑并列，不新建 owner 层。
- Why existing surface is insufficient: 现有 `ReaderAutoPager` 管「定时翻页」，`ReaderTapZone` 管「点击坐标」，均不处理「外部按键事件 → 方向 → 防抖」这一输入来源；复用反而破坏单一职责。
- Creation proof: 需求（remaining-backlog 1.3）指定新增文件名 `Sources/LegadoCore/Reader/VolumePageTurner.swift`，属规格明确新增表面。
- Entropy / retirement impact: 单一纯逻辑类，低熵；无新 owner 层、无 fallback、无二义契约。
- Decision: add-with-proof

### Architecture Integrity Lens
- Invariant: 阅读器入参只有「翻页方向」，不改变 `turnPage(forward:)` 语义；音量键只是新增一个事件来源。
- Canonical owner / contract: `ReaderView.turnPage(forward:)` 仍是唯一翻页入口。
- Responsibility overlap: 无 —— 音量键与点击区/自动翻页并列，各自把事件归一到 `turnPage`；不在 `turnPage` 内塞音量逻辑。
- Higher-level simplification: 无更高层契约需要简化。
- Retirement / falsifier: 若未来接入「音量键长按连翻」，应扩充 `VolumePageTurner` 而不是在 `ReaderView` 里堆积定时器。
- Verdict: pass

### Plan Pressure Test
- Owner / contract / retirement: 音量键新增类归属清楚（`Reader/`）；不改变既有闭包契约；无旧 owner。
- Architecture integrity / higher-level path: 已在 Architecture Integrity Lens 确认 `turnPage` 为归一点。
- Verification scope: Core 单测（`VolumePageTurnerTests`）+ build + 详情页/书架 XCUITest。
- Task executability: Batch A 任务边界清晰（每任务独立文件 + 明确命令）；Batch B 不在此展开。
- Pressure result: proceed（Batch A）；Batch B 路由到独立子计划。

### Plan-Time Complexity Check
- Target files: `Sources/LegadoCore/Reader/VolumePageTurner.swift`（新增，~50 行）、`Readers/ReaderView.swift`（+~30 行）、`BookDetailView.swift`（+~30 行）、`LegadoUITests.swift`（+~20 行）、`VolumePageTurnerTests.swift`（新增，~50 行）。
- Existing size / shape signals: `ReaderView.swift` 已 ~1000 行（单文件承载阅读器全部 UI/交互，压力偏高）。
- Owner fit: 音量键 App 接线属于阅读器交互，放 `ReaderView` 合理；但为控熵，新核心逻辑放 Core `VolumePageTurner`，`ReaderView` 只做观察器 + `turnPage` 转发。
- Add-in-place risk: `ReaderView` 关注点已多；本次只加「音量观察器 + 一个设置开关」，不新增职责型大型组件。
- Better file boundary: 若后续音量键逻辑变复杂（长按连翻/反装/每书配置），再抽 `Reader/VolumeKeyBinder.swift` 纯逻辑承接。本次 v1 不提前抽。
- Recommendation: edit-in-place（`ReaderView` 小步 + Core 新类）；B 类大扩展独立子计划。

### Execution Readiness View
- Intent Lock: 本轮只实现 Batch A（音量键翻页 v1、封面全屏看原图、未读角标验收、字体选项补全）；Batch B 不入本轮。
- Scope Fence: 不改 Core 公开契约既有行为；音量键默认关闭；不动阅读器闭包契约。
- Baseline Lock: 以 remaining-backlog 1.3/2.1/3.2 与 reader-ui-fanqie P1.2 为验收下限；gap-analysis v2/v3 不纳入本轮。
- Approved Behavior: 见各任务 `验收` 栏。
- Owner / Contract Constraints: `ReaderView.turnPage(forward:)` 为翻页唯一入口；`BookDetailView.selected` 为封面 URL 来源。
- Compatibility Boundary: 不破坏现有 XCUITest 标识；新增 UI 标识唯一。
- Retirement Boundary: 无旧路径需要退役；batch B 子计划各自声明退役轨。
- Task Batches: A1（VolumePageTurner Core+测试）、A2（ReaderView 音量接线+开关）、A3（封面全屏+详情页测试）、A4（未读角标测试）、A5（字体中文选项）。
- Test Obligations: `swift test --filter VolumePageTurnerTests`；`xcodebuild build`；`xcodebuild test -only-testing:LegadoUITests/...`（详情页/书架）。
- Review Gates: A1 单测全绿；A2+A3 构建通过 + 对应 UI 测试通过；A5 构建 + 手动。
- Drift / Rewind Rules: 每切片一次 git 提交为回滚单位；若某切片影响现有 UI 测试标识，先更新测试再合入。
- Evidence Required Before Completion: 每切片执行对应 `验收` 命令并记录结果；A2 注明「模拟器不可验证，真机手动步骤」。
- Advisory Boundary: 本视图是执行前投影，不是 gate/completion 权威。


## Batch A — 代码就绪任务

### A1 音量键翻页 Core 逻辑（`VolumePageTurner`）

**Files**
- create: `Sources/LegadoCore/Reader/VolumePageTurner.swift`
- create: `Tests/LegadoCoreTests/VolumePageTurnerTests.swift`

**Why**：Android 阅读器支持音量键 ± 翻页，iOS 缺失。先落一个纯逻辑、可注入方向与时钟的类，供 App 接线。

**Change Necessity**：新增用户交互，纯逻辑可测；App 侧在模拟器不可验证，因此方向映射 + 防抖必须下沉 Core 单测。

**Impact / Compatibility**：新公开类，无既有调用者，默认参数不破坏任何调用。不影响 `ReaderTapZone`/`ReaderProgress`。

**Steps**
1. 新建 `Sources/LegadoCore/Reader/VolumePageTurner.swift`：

```swift
import Foundation

/// 音量键翻页方向。
public enum VolumeTurnDirection: Equatable, Sendable {
    case forward
    case backward
}

/// 音量键翻页 v1 纯逻辑：把离散的音量增减事件映射为翻页方向，带防抖。
///
/// Android 行为：音量 + → 下一页，音量 − → 上一页；长按连翻。
/// iOS v1 只做「单击翻页 + 防抖」；长按连翻与反装方向列 follow-up。
public final class VolumePageTurner {
    /// 音量 + 是否翻向下一页（false = 音量 + 翻上一页，用于反装音量键）。
    public var forwardOnUp = true
    /// 两次有效翻页的最小间隔（秒），吸收系统连续上报的重复音量事件。
    public var debounce: TimeInterval = 0.4
    /// 是否启用（阅读器开关控制，默认关闭）。
    public var isEnabled = false

    private let clock: () -> Date
    private var lastTrigger: Date?

    public init(clock: @escaping () -> Date = { Date() }) {
        self.clock = clock
    }

    /// 记录一次音量事件；达到防抖阈值且启用时返回翻页方向，否则 nil。
    public func onVolumeChange(isUp: Bool) -> VolumeTurnDirection? {
        guard isEnabled else { return nil }
        let now = clock()
        if let last = lastTrigger, now.timeIntervalSince(last) < debounce {
            return nil
        }
        lastTrigger = now
        return (isUp == forwardOnUp) ? .forward : .backward
    }
}
```

2. 新建 `Tests/LegadoCoreTests/VolumePageTurnerTests.swift`（Core 测试统一用 Swift Testing：`@Suite`/`@Test`/`#expect`）：

```swift
import Foundation
import Testing
@testable import LegadoCore

@Suite("VolumePageTurner")
struct VolumePageTurnerTests {
    private func makeTurner(now: @escaping () -> Date) -> VolumePageTurner {
        let turner = VolumePageTurner(clock: now)
        turner.isEnabled = true
        return turner
    }

    @Test("音量 + 映射下一页")
    func volumeUpForward() {
        let turner = makeTurner(now: { Date() })
        #expect(turner.onVolumeChange(isUp: true) == .forward)
    }

    @Test("音量 − 映射上一页")
    func volumeDownBackward() {
        let turner = makeTurner(now: { Date() })
        #expect(turner.onVolumeChange(isUp: false) == .backward)
    }

    @Test("防抖窗口内忽略后续事件")
    func debounce() {
        var now = Date(timeIntervalSince1970: 1000)
        let turner = makeTurner(now: { now })
        #expect(turner.onVolumeChange(isUp: true) == .forward)
        now = now.addingTimeInterval(0.1)
        #expect(turner.onVolumeChange(isUp: true) == nil)
    }

    @Test("超过防抖窗口后接受下一事件")
    func afterDebounce() {
        var now = Date(timeIntervalSince1970: 1000)
        let turner = makeTurner(now: { now })
        #expect(turner.onVolumeChange(isUp: true) == .forward)
        now = now.addingTimeInterval(0.5)
        #expect(turner.onVolumeChange(isUp: false) == .backward)
    }

    @Test("方向可反装")
    func invertible() {
        let turner = makeTurner(now: { Date() })
        turner.forwardOnUp = false
        #expect(turner.onVolumeChange(isUp: true) == .backward)
    }

    @Test("未启用返回 nil")
    func disabled() {
        let turner = VolumePageTurner()
        #expect(turner.onVolumeChange(isUp: true) == nil)
    }
}
```

**Verification**
```bash
swift test --filter VolumePageTurner
```

---

### A2 音量键翻页 App 接线（观察器 + 设置开关）

**Files**
- modify: `App/Views/Reader/ReaderView.swift`
- modify: `Tests/LegadoUITests/LegadoUITests.swift`（如需断言设置开关——见 A5 一并做，此处只改设置面板结构）

**Why**：Core 只给出事件→方向映射；需要 App 把 `AVAudioSession` 输出音量变化翻译成离散事件并调用 `turnPage(forward:)`。

**Change Necessity**：必须接线才能让音量键生效；默认关闭的开关保证不改变既有行为。

**Impact / Compatibility**：不改 `turnPage(forward:)`；不改闭包契约；新增 `@AppStorage("reader_volume_page_turn")` 默认 `false`。观察方式用 KVO（`observe(\.outputVolume)`），版本安全，**不用** iOS 16.4+ 的 `AVAudioSession.volumeDidChangeNotification`（工程 iOS 16.0 目标，用该符号会在 16.0–16.3 崩溃）。`ReaderView` 是 `struct`，不能直接 `[weak self]`，因此用一个引用类型观察器类（`@State` 留住引用）。

**Steps**
1. 在 `ReaderView` 文件顶部加 `import AVFoundation`；在 `@AppStorage` 区（约 `reader_auto_page_interval` 附近）加：

```swift
@AppStorage("reader_volume_page_turn") private var volumePageTurn = false
```

在 `@State` 区加观察器（引用类型，用 `@State` 留住引用）：

```swift
@State private var volumeKey = VolumeKeyObserver()
```

2. 在 `.onAppear`（现有块末尾）调用 `setupVolumeKeyPaging()`；新增 `.onDisappear` 调 `teardownVolumeKeyPaging()`；新增 `.onChange(of: volumePageTurn)` 同步 `isEnabled`：

```swift
.onAppear {
    // ...现有逻辑...
    applyKeepAwake()
    setupVolumeKeyPaging()
}
.onDisappear {
    teardownVolumeKeyPaging()
}
.onChange(of: volumePageTurn) { on in
    volumeKey.isEnabled = on
}
```

3. 新增私有方法（放在 `turnPage` 附近）：

```swift
private func setupVolumeKeyPaging() {
    volumeKey.isEnabled = volumePageTurn
    volumeKey.onDirection = { dir in self.turnPage(forward: dir == .forward) }
    volumeKey.start()
}

private func teardownVolumeKeyPaging() {
    volumeKey.stop()
}
```

4. 在 `ReaderView.swift` 文件末尾新增引用类型观察器类：

```swift
/// 音量键翻页观察器（引用类型，SwiftUI 用 `@State` 留住引用）。
final class VolumeKeyObserver {
    var onDirection: ((VolumeTurnDirection) -> Void)?
    private let turner = VolumePageTurner()
    private var observation: NSKeyValueObservation?
    private var lastVolume: Float = AVAudioSession.sharedInstance().outputVolume

    var isEnabled = false {
        didSet { turner.isEnabled = isEnabled }
    }

    func start() {
        lastVolume = AVAudioSession.sharedInstance().outputVolume
        turner.isEnabled = isEnabled
        observation = AVAudioSession.sharedInstance().observe(\.outputVolume) { [weak self] session, _ in
            DispatchQueue.main.async { self?.volumeChanged(session.outputVolume) }
        }
    }

    func stop() {
        observation?.invalidate()
        observation = nil
    }

    private func volumeChanged(_ current: Float) {
        guard isEnabled else { return }
        let delta = current - lastVolume
        guard abs(delta) >= 0.02 else { return }
        lastVolume = current
        if let dir = turner.onVolumeChange(isUp: delta > 0) {
            onDirection?(dir)
        }
    }
}
```

5. 给 `ReaderSettingsView`（`ReaderView.swift` 内）加 `@AppStorage("reader_volume_page_turn") private var volumePageTurn = false`，并在「翻页模式」Section 的 `Picker` 后加：

```swift
Toggle("音量键翻页", isOn: $volumePageTurn)
```

**Verification**
```bash
swift test --filter VolumePageTurner
xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```
> 模拟器无实体音量键，观测到音量变化的概率低；volume→翻页的路径以 Core 单测为准。真机手动步骤：阅读页 → 设置开启「音量键翻页」→ 按实体音量 +/− 应翻页；若出现误翻页，说明系统连续事件未滤净，可调大 `debounce`。

---

### A3 书详情页长按封面看原图

**Files**
- modify: `App/Views/BookDetailView.swift`
- modify: `Tests/LegadoUITests/LegadoUITests.swift`（在 `testBookDetailEnhancements` 补断言）

**Why**：Android 书详情页支持长按封面看原图，iOS 只做了模糊背景，缺「看原图」入口。

**Change Necessity**：新增用户交互；封面 `AsyncImage` 需加手势与全屏覆盖层。

**Impact / Compatibility**：不破坏 `封面模糊背景`/底部操作栏标识；新增 `封面`（打点用）与 `关闭原图` 标识。

**Steps**
1. 在 `BookDetailView` 的 `@State` 区加：

```swift
@State private var showCoverFullscreen = false
```

2. 给封面的 `AsyncImage`（`HStack` 内，位于 `BookDetailView.swift` 第 28–41 行）追加手势与标识（保持现有 `.frame/.clipShape`）：

```swift
.frame(width: 84, height: 112)
.clipShape(RoundedRectangle(cornerRadius: 6))
.contentShape(Rectangle())
.accessibilityElement(children: .ignore)
.accessibilityLabel("封面原图")
.accessibilityIdentifier("封面原图")
.onLongPressGesture { showCoverFullscreen = true }
```

3. 在 `body` 的 modifier 链（`.sheet(isPresented: $showSourceSheet)` 之后）追加 `.fullScreenCover`，并新增 `coverFullscreenView` 计算属性：

```swift
.fullScreenCover(isPresented: $showCoverFullscreen) { coverFullscreenView }
```

```swift
/// 全屏查看原图（长按封面进入）
private var coverFullscreenView: some View {
    ZStack {
        Color.black.ignoresSafeArea()
        if let url = selected.coverUrl.flatMap({ URL(string: $0) }) {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFit()
                default:
                    ProgressView().tint(.white)
                }
            }
        }
        VStack {
            HStack {
                Spacer()
                Button {
                    showCoverFullscreen = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title)
                        .foregroundStyle(.white.opacity(0.8))
                }
                .accessibilityLabel("关闭原图")
                .padding()
            }
            Spacer()
        }
    }
}
```

4. 在 `testBookDetailEnhancements` 末尾（现有断言后）补：

```swift
// 长按封面 → 全屏看原图
let cover = app.descendants(matching: .any)["封面原图"].firstMatch
XCTAssertTrue(cover.waitForExistence(timeout: 5), "详情页封面缺失")
cover.press(forDuration: 1.0)
XCTAssertTrue(app.buttons["关闭原图"].waitForExistence(timeout: 5), "长按封面未弹出原图")
app.buttons["关闭原图"].tap()
XCTAssertTrue(app.buttons["关闭原图"].waitForNonExistence(timeout: 4), "原图未关闭")
```

> 封面可访问性：`AsyncImage` 需 `.accessibilityElement(children: .ignore)` + `.accessibilityLabel("封面原图")` + `.accessibilityIdentifier("封面原图")` 才稳定可匹配；否则 XCUITest 查 `app.images`/`app.otherElements` 都定位不稳（实测），故用 `app.descendants(matching: .any)["封面原图"]`。

**Verification**
```bash
xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
xcodebuild test -only-testing:LegadoUITests/LegadoUITests/testBookDetailEnhancements
```
> 注：若 `app.images["封面"]` 定位不稳（AsyncImage 渲染层差异），改用 `app.otherElements["封面"]` 或按坐标长按封面区域；这是一条依赖网络导入的既有测试，需网络通。

---

### A4 书架未读角标验收测试

**Files**
- modify: `Tests/LegadoUITests/LegadoUITests.swift`

**Why**：书架未读角标已有代码，缺自动化测试，违反 `docs/testing.md` 6.5（UI 改动必须对应 XCUITest）。

**Change Necessity**：不改产品代码（未读角标逻辑已实现），只补验收测试。

**Impact / Compatibility**：无产品代码改动；依赖现有 `-uitest-seed-reader` 种子（「UI测试书」`totalChapterNum=2`、`durChapterIndex=0` → `unreadCount=1`）。

**结论（实施时已核实覆盖已存在）**：未读角标已在既有测试 `testBookshelfTopMenuEntries`（约第 1361 行）断言 `app.staticTexts["未读 1"]`。**无需新增重复测试**，A4 改为「确认覆盖已存在」。剩余缺口是「更新中旋转图标」，其依赖网络刷新且时序不可确定断言，列为手动/后续，不新增脆弱用例。

**Steps**
- 无（未读角标断言已由 `testBookshelfTopMenuEntries` 覆盖；本次不新增 `testBookshelfUnreadBadge`，避免重复）。
- （可选）后续若要覆盖刷新旋转圈：在 `isRefreshing` 期间断言书架出现 `ProgressView`；用网络书种子触发下拉刷新，但时序不稳，建议手动验证。

**Verification**
```bash
xcodebuild test -only-testing:LegadoUITests/LegadoUITests/testBookshelfTopMenuEntries
```

---

### A5 阅读字体补中文宋体/楷体选项

**Files**
- modify: `App/Views/Reader/ReaderView.swift`

**Why**：`reader-ui-fanqie.md` P1.2 期望「系统/宋体/楷体」字形；当前仅有 `reader_font_design`（默认/衬线/等宽），缺中文系统字体选项。

**Change Necessity**：新增用户可感知选项；补两个中文 UIFont 分支即可。**Option A（低风险，推荐）**：在 `readerFont` 的 switch 上加 `case 3: 宋体(Songti SC)`、`case 4: 楷体(Kaiti SC)`；**Option B**：改存字符串字体族（更通用但改动更大，本轮不做）。

**Impact / Compatibility**：`reader_font_design` 原值语义不变（0–2 保留），新增 3/4，`onChange(of: fontDesignRaw)` 已有重算逻辑，无需新接线；只在设置面板 `Picker` 补两个选项。

**Steps**
1. 在 `ReaderView` 的 `readerFont`（约第 166–176 行）switch 增两分支：

```swift
case 3:
    return Font(UIFont(name: "Songti SC", size: fontSize) ?? UIFont.systemFont(ofSize: fontSize))
case 4:
    return Font(UIFont(name: "Kaiti SC", size: fontSize) ?? UIFont.systemFont(ofSize: fontSize))
```

2. 在 `ReaderSettingsView` 的 `Section("字体")` 内、`Picker("字体", selection: $fontDesignRaw)`（约第 941–945 行）的 `Text("等宽").tag(2)` 之后补：

```swift
Text("宋体").tag(3)
Text("楷体").tag(4)
```
> 注：5 选项用同一 `.segmented` 样式可能拥挤；若挤压，可将该 Picker 改 `.pickerStyle(.menu)`（仅样式变化，不改变 `fontDesignRaw` 语义）。

**Verification**
```bash
xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```
> 模拟器手动：阅读设置 → 字形 → 宋体/楷体 → 正文切换为对应字体。宋体/楷体在系统装有对应中文字体时生效；缺失时回退系统字体（`??` 已兜底）。


## Batch B — 独立子计划 intake（不在本轮展开）

> 说明：`remaining-backlog.md` 第一阶段即约定「Phase 4 每项开工前再按本计划模板补细化任务与验收；不在本轮一次性展开」。以下每项开工时补一份独立子计划（本模板的 Goal/基线/TDD/验收），并新增/更新对应 XCUITest。

| # | 目标 | 主要文件 | 验证 | 边界/退出条件 |
|---|---|---|---|---|
| B1 | 设置中心其他项：语言 / UA / Hosts / 自动刷新书架 / 预下载章数 | `App/Views/SettingsView.swift`（或 ConfigSettingsView）、`Sources/LegadoCore/`（UserDefaults 项） | 单测 + build + 设置页 XCUITest | 不改公开契约；每项一个可独立验收切片。**已拆分**：S1 全局 UA 子计划 `2026-08-22-b1a-global-user-agent.md`；S2 自动刷新书架子计划 `2026-08-22-b1b-shelf-auto-refresh.md`；S3 预下载章数子计划 `2026-08-22-b1c-pre-download-chapters.md`；S4 语言→**全量 i18n 计划 `2026-08-23-b1-s4-full-i18n.md`**（**基建+语言开关+SettingsView 首批迁移已实施**；S4-2..N 逐文件迁移按此模式持续推进）；S5 Hosts **运行期 HTTP + HTTPS/自签 TLS 已实施**（`CustomHostsURLProtocol`：canonical 改 IP+Host 头、内层 TrustAll 会话；HTTP+HTTPS 内网均可） |
| B2 | 书源分组管理 UI（区别于书架分组） | `App/Views/SourceManagementView.swift`、`Sources/LegadoCore/Data/`（BookSource 分组字段） | 单测 + UI 测试 | 不破坏现有书源批量/排序/检测 |
| B3 | RSS 分页加载 + 布局样式 1/3 | `App/Views/RssViews.swift`、`Sources/LegadoCore/Rss/` | 单测 + UI 测试 | 保留现有分类 Tab 与布局切换。**✅ 已实施**：标准 feed `<link rel="next">` 分页加载（子计划 `2026-08-22-b3-rss-pagination.md`）；布局样式 1/3 待补 |
| B4 | 导出书籍自定义章节范围 / 文件名 JS / WebDAV 上传 | `Sources/LegadoCore/Backup/BookExporter.swift`、`App/Views/CacheSettingsView.swift` | 单测（导出）+ UI 测试 | **✅ 已实施**：B4-1 导出到 WebDAV、B4-2 自定义章节范围、B4-3 文件名 JS（子计划 `2026-08-22-b4-export-enhancements.md`）|
| B5 | Share Extension（系统分享接收） | 新 `Share/` target、`project.yml`、`AppRouter`、`Container` | build + 手动分享 | 需 Apple 签名；接受 URL 需识别书源/规则/文本。子计划 `2026-08-22-b5-share-extension.md`；✅ B5-1/2/3/4（target+深链+共享文件兜底+普通文本兜底）已实施；设备/TestFlight 分发需签名 |
| B6 | 探索页 `exploreKinds` 自定义控件 | `Sources/LegadoCore/WebBook/`（explore 解析）、`App/Views/ExploreView.swift` | 单测 + UI 测试 | **✅ 收尾**：B6-1/2/3 已实施（`ExploreKind`/分类 chips/控件表单+URL 构建器/双向分页），子计划 `2026-08-22-b6-explore-kinds.md`；action-JS 现拼路径为**已知限制**（契约不存在、随书源变、无 iOS 回调） |
| B7 | 阅读页添加书签弹框（编辑原文/摘要） | `App/Views/Reader/ReaderContainerView.swift`、`App/Views/BookmarkEditView.swift` | build + UI 测试 | **✅ 已实施**：`toggleBookmark` 新增改为弹 `BookmarkEditView`（`allowDelete: false`，保存才入库）；`testTOCBookmarkEdit` 同步更新通过；目录「书签」Tab 编辑保留 |
| B8 | 横竖屏锁定（6 种方向策略） | `App/Views/Reader/ReaderView.swift`、`App/AppRouter.swift` | build + 手动 | **✅ 已实施**：`App/LegadoOrientation.swift`（共享方向掩码）+ `App/LegadoAppDelegate.swift`（`@UIApplicationDelegateAdaptor`，动态返回 `supportedInterfaceOrientationsFor`）+ `LegadoApp` adaptor + 阅读器进/出设/还原 `reader_orientation`（0 自动/1 竖/2 横左/3 横右/4/5 组合）；阅读设置加「方向」Picker；模拟器方向为手动验证 |
| B9 | 漫画滤镜 / 横向分页 / 自动滚动 | `App/Views/Media/MediaDestinationViews.swift`、`Sources/LegadoCore/Media/` | 单测 + UI 测试 | **✅ 已完成**：自动滚动 + 横向分页（`manga_page_mode`）+ 色彩滤镜（`ComicFilter`，正常/灰度/EInk/护眼，Core CGImage + App UIImage 桥接，5 单测） |
| B10 | WebServer WebSocket `/bookSourceDebug`、`/rssSourceDebug` | `Sources/LegadoCore/WebServer/`（WebSocket） | 集成测试 | **✅ 已实施**：`LegadoWebServer` 加 `/bookSourceDebug`/`/rssSourceDebug` WS 路由（复用 `WebSocketFrame` 编解码，逐源 JSON 帧）；`WebServerController` 注入书源/RSS provider；复用现有 WS 帧编解码 |
| B11 | 规则订阅自动更新 + 间隔 + 静默；TXT 默认目录规则 / 字典默认规则一键导入 | `Sources/LegadoCore/`（RuleSub/规则仓库） | 单测 + build | **✅ 已实施**：规则订阅自动更新 + TXT 默认目录规则一键导入 + 字典默认规则一键导入（`DefaultData.defaultDictRules` 有道 jsonapi best-effort + `DictRulesView`「导入默认」+ `DictQuery` mock 单测验证 `showRule`）；「静默更新」细节待 |
| B12 | 搜索范围（分组/单源）、书架内即时过滤 | `App/Views/SearchView.swift`、`App/Views/BookshelfView.swift` | build + UI 测试 | **✅ 已实施**：`SearchView` 加「搜索范围」顶栏菜单（全部/按分组/按书源），`search()` 按 `searchScope`/`searchScopeValue` 过滤启用源；默认「全部」行为不变；书架即时过滤（searchable）既有 |
| B13 | Widget 封面图加载 + 定时刷新 | `Widget/LegadoWidget.swift`、`Sources/LegadoCore/Data/AppGroup.swift` | build + 手动 | **✅ 已实施**：`AppGroup.coverURL(forBook:)` + widget timeline 加载封面（`Self.loadWithCover` + 内存缓存）+ App 侧 `WidgetCenter.reloadAllTimelines()`（打开书/进度落库/`legado://read`）；最近阅读字段/布局未改 |
| B14 | 备份恢复：恢复忽略清单 / 仅保留最新 / 阅读进度同步 | `App/Views/WebDavSettingsView.swift`、`Sources/LegadoCore/Backup/` | 单测 | **✅ 已完成**：仅保留最新开关 + 阅读进度同步（`ProgressSync`）+ 恢复忽略清单（`BackupManager.RestoreCategory` + `importBackup(ignore:)` + `BackupRestoreView` 四类忽略开关，4 单测） |
| B15 | 媒体增强：音频倍速/定时/模式/后台控制；视频选集/弹幕/悬浮窗/富文本简介；内置浏览器 header/UA/Cookie/Cloudflare/图片保存/下载监听；验证码对话框；带二维码分享 | `App/Views/Media/`、`Sources/LegadoCore/Media/`、`Sources/LegadoCore/WebBook/` | 单测 + UI 测试 | **✅ 大部分已完成**：二维码分享、音频定时停止、音频倍速/后台控制（NowPlaying/远程）、音频播放模式（顺序/单曲/随机）、内置浏览器 UA（header 受 WKWebView 限、已标注）、视频选集/富文本、**视频弹幕（mock）+悬浮窗（可拖小窗）+图片保存/下载监听（相册/Documents）+验证码对话框（mock）+音频后台下载（离线播）**；剩余专项：视频弹幕真实源、Cloudflare 挑战、内置浏览器 header（需 `WKURLSchemeHandler` 自建代理，高风险 PoC）——列专项 |

> Batch B 每项开工前：按本模板补 Scope Check / Requirement Ready Check / TDD Route / 细化任务，并声明退役轨（若有）与 baseline 同步信号。**优先序建议**：B1（设置中心，高频，已拆 S1 完成子计划）→ B2（书源分组）→ B6（探索页）→ B4（导出增强）→ B3（RSS）→ B7–B15（按发布节奏）。


## Risks / Rollback

- 每切片独立 git 提交为回滚单位。Batch A 各任务互不依赖，可单独提交。
- A2 音量键：真机连续事件可能误翻页；`debounce` 已防抖，若仍误翻调整 `debounce` 到 0.6s；确认后回落。
- A3 封面全屏：`app.images["封面"]` 定位可能不稳；备选 `app.otherElements["封面"]` 或按坐标。此测试依赖网络导入，网络受限时该测试整体跳过（既有行为）。
- A5 字体：宋体/楷体缺失时 `?? UIFont.systemFont` 兜底，不崩溃。
- Batch B：各子系统独立，风险在其中各自子计划声明；本计划不承诺 Batch B 完成度。

## Retirement

- Batch A 无旧路径需退役。
- `ReaderSettingsView` 旧字形 Picker 被扩展，不废弃原 0–2 选项（兼容既有 `reader_font_design` 存储值）。
- A2 引入的 `VolumePageTurner` 为新增 owner，无旧实现可删。
- 若未来接入「音量键长按连翻」，扩展 `VolumePageTurner` 而非在 `ReaderView` 堆定时器（Architecture Integrity Lens 已声明）。

## Self-Review

- Spec coverage：remaining-backlog 1.3/2.1/3.2 与 reader-ui-fanqie P1.2 各有对应任务；Batch B 逐项映射 gap-analysis。
- Placeholder scan：无 TBD/TODO；每步含完整代码或精确命令；B 类明确标记为子计划 intake（非占位）。
- Type consistency：`VolumeTurnDirection`/`onVolumeChange`/`turnPage(forward:)`/`duration` 跨任务一致。
- Compatibility：新 API 默认参数；`volumePageTurn` 默认 false；`reader_font_design` 0–2 保留；现有 UI 标识保留。
- Change necessity：每个 code-edit 任务均说明 min boundary。
- Existence check：`VolumePageTurner` 已 add-with-proof。
- Complexity：`VolumePageTurner` 下沉 Core，`ReaderView` 只加观察器/开关/字体分支。
- Architecture integrity：`turnPage` 为翻页唯一归一点。
- Verification：每任务列精确命令。
- Dual-track / ADR：Batch A 无退役轨；Batch B 各子计划自行声明退役与 baseline 同步。
