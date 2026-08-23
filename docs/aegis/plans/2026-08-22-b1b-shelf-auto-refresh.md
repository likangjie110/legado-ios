# B1 设置中心其他项 · 子计划 S2：自动刷新书架

## Goal

按可配置间隔，后台自动刷新书架中网络书的目录（复用既有 `BookshelfTocRefresher`）。B1 拆分后的第二个可执行切片。

- **本切片**：设置项 `auto_refresh_shelf`（开关）+ `auto_refresh_interval`（分钟）；把书架刷新逻辑抽成共用 `BookshelfRefresh`（手动下拉与自动定时都不重复）；新增 `ShelfAutoRefresher` 执行器（默认关闭，启动后每分钟检查到期网络书）；Core 「是否到期」策略纯逻辑可单测；`ConfigSettingsView` 加开关与间隔 Stepper。

## Architecture / Tech Stack

- Core：`Sources/LegadoCore/WebBook/ShelfAutoRefreshPolicy.swift`（新增，纯逻辑）+ `Sources/LegadoCore/WebBook/BookshelfTocRefresher.swift`（既有，复用）。
- App：`App/Services/BookshelfRefresh.swift`（新增，抽公共刷新）；`App/ShelfAutoRefresher.swift`（新增，执行器，仿 `WebDavAutoBackup`）；`App/Views/BookshelfView.swift`（改用共用刷新）；`App/DI/Container.swift`（启动执行器）；`App/Views/Phase3Views.swift`（配置 UI）。
- 测试：Core 用 Swift Testing（`ShelfAutoRefreshPolicyTests`）；UI 用 `testConfigSettings`。

## Baseline / Authority Refs

- `docs/gap-analysis.md` 3.2 书架（Android「自动刷新书架」）
- `docs/aegis/plans/2026-08-22-unfinished-backlog-roadmap.md` B1 / S2
- `App/WebDavAutoBackup.swift`（执行器先例）
- `App/Views/BookshelfView.swift` `refreshAllNetworkBooks` / `refreshOne`（既有刷新逻辑）
- `Sources/LegadoCore/WebBook/BookshelfTocRefresher.swift`（刷新核心）

## Compatibility Boundary

- 不改 `BookshelfTocRefresher`（已有公开契约）与 `BookRepository` API。
- 手动下拉刷新行为不变（仅抽成共用函数，结果一致）。
- 自动刷新默认关闭（`auto_refresh_shelf = false`），不改变现有启动行为。
- `ShelfAutoRefreshPolicy` 新增纯逻辑，默认参数，不影响既有调用。

## TDD Route

- Mode: off
- Decision: skipped
- Strict authority: not applicable
- Test posture: post-change regression（Core 纯策略单测 + build + 配置 UI 回归）
- Reason: 「是否到期 + 间隔夹紧」是纯逻辑可先行单测；项目 TDD off，按最小改动 + 单测 + 回归处理。
- Verification: `swift test --filter ShelfAutoRefreshPolicy`；`xcodegen generate && xcodebuild build`；`xcodebuild test -only-testing:LegadoUITests/LegadoUITests/testConfigSettings`。


## Scope Check

- **Fact**：`BookshelfTocRefresher.refresh` 已写回 `lastCheckTime`；`BookRepository.allBooks()` 可取全量；`AppContainer` 有 `books/sources/webBookContext()`；有 `WebDavAutoBackup` 执行器先例。
- **Assumption**：自动刷新只需更新**目录**（与手动一致），不打开阅读器、不改阅读进度；后台刷新结果静默，失败下周期重试。
- **Unknown**：无。（自动刷新循环用 60s 检查，只对「到期（超过 intervalMinutes）」的书真正刷新，开销低。）
- **Decision**：code-change。

### Change Necessity
- User-visible need: Android 支持自动刷新书架，iOS 缺。
- No-change option: 无。必须在后台定时触发刷新。
- Why code change necessary: 需定时器 + 到期判定 + 刷新复用，三者都是代码。
- Minimum change boundary: Core 策略 + App 共用刷新 + 执行器 + 配置 UI。
- Decision: code-change

### Existence Check
- Proposed new surface: `ShelfAutoRefreshPolicy`（Core 纯逻辑）、`BookshelfRefresh`（App 共用刷新）、`ShelfAutoRefresher`（App 执行器）。
- Existing owner / reuse candidate: `BookshelfTocRefresher`（刷新核心，复用）；`WebDavAutoBackup`（执行器模式，复用其结构）；`BookRepository.allBooks()`（取书，复用）。
- Why new: 到期判定（`ShelfAutoRefreshPolicy`）与「刷新共用函数」（`BookshelfRefresh`）无既有 owner；`ShelfAutoRefresher` 是独立执行器（仿 WebDAV）。
- Creation proof: 规格）要求「按间隔自动刷新」，需新增这三块。
- Entropy / retirement impact: `BookshelfRefresh` 抽取后去掉 `BookshelfView.refreshOne` 的私有重复，净降熵；无新 owner / fallback 层。
- Decision: add-with-proof

### Architecture Integrity Lens
- Invariant: 刷新归一点 = 抽取后的 `BookshelfRefresh.refreshOne/refreshAll`；手动与自动共用，不复制逻辑。
- Canonical owner / contract: `BookshelfTocRefresher.refresh` 仍是刷新的最终落地；`BookshelfRefresh` 只是 App 层复用包装。
- Responsibility overlap: 手动（View）与自动（执行器）都调 `BookshelfRefresh.refreshAll`，无重复。
- Higher-level simplification: 无更高层契约需简化；此抽取符合 anti-entropy（消除重复私有函数）。
- Verdict: pass

### Plan Pressure Test
- Owner / contract / retirement: `BookshelfTocRefresher` 不动；`BookshelfView.refreshOne` 移除（移动而非删除逻辑）。
- Verification: Core 单测（到期/间隔）+ build + 配置 UI。
- Executability: 拆 4 任务，边界清晰。
- Result: proceed

### Plan-Time Complexity Check
- Target files: Core 新增 `ShelfAutoRefreshPolicy.swift`（~30 行）；App 新增 `BookshelfRefresh.swift`（~40 行）、`ShelfAutoRefresher.swift`（~50 行）；`BookshelfView.swift`（减 ~30 行）、`Container.swift`（+4 行）、`Phase3Views.swift`（+~25 行）；`ShelfAutoRefreshPolicyTests.swift`（~50 行）。
- Complexity: 中低；抽取把 View 内职责挪到独立 Service，降低 `BookshelfView` 压力。
- Recommendation: 抽出 `BookshelfRefresh` 承载刷新职责（而非原地扩展 `BookshelfView`）。

### Execution Readiness View
- Intent Lock: 仅自动刷新书架目录。
- Scope Fence: 不改刷新核心/仓库契约；默认关闭；不动阅读器；结果静默。
- Baseline Lock: gap-analysis 3.2 + `BookshelfView` 既有刷新 + `WebDavAutoBackup` 先例。
- Test Obligations: `swift test --filter ShelfAutoRefreshPolicy`；build；`testConfigSettings`。
- Review Gates: Core 单测全绿 + build + 配置 UI 通过 + 手动下拉刷新仍正常（手动验证）。
- Drift / Rewind: 每切片一次提交；`BookshelfView` 重构与执行器新增可分两次提交。
- Evidence: 策略单测跑通 + build SUCCEEDED + 配置 UI 通过。
- Advisory Boundary: 执行前投影，非完成权威。


## Tasks

### Task B1-S2-1：Core 到期策略 `ShelfAutoRefreshPolicy`

**Files**
- create: `Sources/LegadoCore/WebBook/ShelfAutoRefreshPolicy.swift`
- create: `Tests/LegadoCoreTests/ShelfAutoRefreshPolicyTests.swift`

**Why**：决定某本书是否「到点该刷新」，纯逻辑可测，App 执行器复用。

**Change Necessity**：必须有一个可单测的到期判定，避免把时间判断散落在 App 执行器里。

**Impact / Compatibility**：纯新增，无既有调用者。

**Steps**
1. 新建 `Sources/LegadoCore/WebBook/ShelfAutoRefreshPolicy.swift`：

```swift
import Foundation

/// 书架自动刷新到期策略（纯逻辑）。
public enum ShelfAutoRefreshPolicy {
    public static let defaultIntervalMinutes = 30
    public static let minIntervalMinutes = 5
    public static let maxIntervalMinutes = 24 * 60

    /// 夹紧会话间隔（分钟），< min 用 min，> max 用 max。
    public static func clampInterval(_ minutes: Int) -> Int {
        min(max(minutes, minIntervalMinutes), maxIntervalMinutes)
    }

    /// 是否到点刷新：从未检查（lastCheckTime <= 0）或距 now 超过 intervalMinutes。
    public static func shouldRefresh(
        bookLastCheckTime: Int64, now: Date, intervalMinutes: Int
    ) -> Bool {
        let interval = clampInterval(intervalMinutes)
        if bookLastCheckTime <= 0 { return true }
        let sinceMs = now.timeIntervalSince1970 * 1000 - Double(bookLastCheckTime)
        return sinceMs >= Double(interval) * 60_000
    }
}
```

2. 新建 `Tests/LegadoCoreTests/ShelfAutoRefreshPolicyTests.swift`：

```swift
import Foundation
import Testing
@testable import LegadoCore

@Suite("ShelfAutoRefreshPolicy")
struct ShelfAutoRefreshPolicyTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    @Test("从不检查则到期")
    func neverCheckedDue() {
        #expect(ShelfAutoRefreshPolicy.shouldRefresh(
            bookLastCheckTime: 0, now: now, intervalMinutes: 30))
    }

    @Test("未到间隔不刷新")
    func notDue() {
        let last = Int64(now.timeIntervalSince1970 * 1000) - (10 * 60_000)
        #expect(!ShelfAutoRefreshPolicy.shouldRefresh(
            bookLastCheckTime: last, now: now, intervalMinutes: 30))
    }

    @Test("超过间隔触发")
    func due() {
        let last = Int64(now.timeIntervalSince1970 * 1000) - (31 * 60_000)
        #expect(ShelfAutoRefreshPolicy.shouldRefresh(
            bookLastCheckTime: last, now: now, intervalMinutes: 30))
    }

    @Test("间隔夹紧到最小值")
    func clampMin() {
        #expect(ShelfAutoRefreshPolicy.clampInterval(1) == ShelfAutoRefreshPolicy.minIntervalMinutes)
    }
}
```

**Verification**
```bash
swift test --filter ShelfAutoRefreshPolicy
```

---

### Task B1-S2-2：App 共用刷新 `BookshelfRefresh`

**Files**
- create: `App/Services/BookshelfRefresh.swift`
- modify: `App/Views/BookshelfView.swift`（删除本地 `refreshOne`，`refreshAllNetworkBooks` 改用共用函数）

**Why**：手动下拉与自动定时都要「批量刷新网络书目录」，抽成共用函数避免复制逻辑（anti-entropy）。

**Change Necessity**：`BookshelfView.refreshOne` 是私有重复；抽到共用后两边复用。

**Impact / Compatibility**：`BookshelfView.refreshAllNetworkBooks` 行为不变（结果与提示一致）；`refreshOne` 从 View 移动到 `BookshelfRefresh`（非删除逻辑）。

**Steps**
1. 新建 `App/Services/BookshelfRefresh.swift`：

```swift
import Foundation
import LegadoCore

/// 书架网络书目录刷新（手动下拉与自动定时共用，避免重复逻辑）。
enum BookshelfRefresh {
    /// 刷新单本网络书目录并持久化（success, chapterDelta）。
    static func refreshOne(book: Book, container: AppContainer) async -> (Bool, Int) {
        guard let source = try? container.sources.getSource(book.origin) else { return (false, 0) }
        let prev = (try? container.books.chapters(bookUrl: book.bookUrl).count) ?? Int(book.totalChapterNum)
        do {
            let result = try await BookshelfTocRefresher.refresh(
                book: book,
                source: source,
                previousChapterCount: prev,
                context: container.webBookContext()
            )
            try container.books.saveBook(result.book)
            try container.books.deleteChapters(bookUrl: book.bookUrl)
            try container.books.saveChapters(result.chapters)
            return (true, max(result.chapterDelta, 0))
        } catch {
            return (false, 0)
        }
    }

    /// 并行刷新一组网络书目录，返回 (成功数, 失败数, 新增章数)。
    static func refreshAll(books: [Book], container: AppContainer) async -> (ok: Int, fail: Int, newChapters: Int) {
        let targets = books.filter { BookshelfTocRefresher.canRefresh($0) }
        var ok = 0, fail = 0, newChapters = 0
        await withTaskGroup(of: (Bool, Int).self) { group in
            for book in targets {
                group.addTask { [container] in
                    await refreshOne(book: book, container: container)
                }
            }
            for await (success, delta) in group {
                if success {
                    ok += 1
                    if delta > 0 { newChapters += delta }
                } else {
                    fail += 1
                }
            }
        }
        return (ok, fail, newChapters)
    }
}
```

2. 修改 `BookshelfView.swift`：删除 `private static func refreshOne`（约 258–273 行），把 `refreshAllNetworkBooks`（约 220–251 行）的主体改为调用共用函数：

```swift
    /// 下拉刷新：并行更新当前可见网络书目录（跳过本地书）
    private func refreshAllNetworkBooks() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        guard visibleBooks.contains(where: { BookshelfTocRefresher.canRefresh($0) }) else {
            noticeMessage = "当前没有可更新的网络书"
            return
        }
        let result = await BookshelfRefresh.refreshAll(books: visibleBooks, container: container)
        if result.fail == 0 {
            noticeMessage = result.newChapters > 0
                ? "已更新 \(result.ok) 本，新增 \(result.newChapters) 章"
                : "已更新 \(result.ok) 本目录"
        } else {
            noticeMessage = "更新完成：成功 \(result.ok)，失败 \(result.fail)"
        }
    }
```

**Verification**
```bash
xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```
> 手动：书架下拉刷新行为应与改动前一致（提示文案相同）。

---

### Task B1-S2-3：App 执行器 `ShelfAutoRefresher` + 启动接线

**Files**
- create: `App/ShelfAutoRefresher.swift`
- modify: `App/DI/Container.swift`

**Why**：在后台按间隔检查并刷新到期网络书目录。

**Change Necessity**：必须有定时执行器；`AppContainer` 是 DB/仓库 owner，执行器放这里最合适。

**Impact / Compatibility**：默认关闭（`auto_refresh_shelf=false`），启动不改变行为；仿 `WebDavAutoBackup` 生命周期。

**Steps**
1. 新建 `App/ShelfAutoRefresher.swift`：

```swift
import Foundation
import LegadoCore

/// 书架自动刷新执行器：每 `checkIntervalSeconds` 检查一次，到点刷新到期的网络书目录。
/// 默认关闭（`auto_refresh_shelf`）；失败静默，下周期重试。
@MainActor
final class ShelfAutoRefresher {
    private let container: AppContainer
    private let checkIntervalSeconds: UInt64
    private var task: Task<Void, Never>?

    init(container: AppContainer, checkIntervalSeconds: UInt64 = 60) {
        self.container = container
        self.checkIntervalSeconds = checkIntervalSeconds
    }

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: checkIntervalSeconds * 1_000_000_000)
                await self?.runIfNeeded()
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private func runIfNeeded() async {
        guard UserDefaults.standard.bool(forKey: "auto_refresh_shelf") else { return }
        let stored = UserDefaults.standard.integer(forKey: "auto_refresh_interval")
        let interval = stored > 0 ? stored : ShelfAutoRefreshPolicy.defaultIntervalMinutes
        let books = (try? container.books.allBooks()) ?? []
        let due = books.filter {
            ShelfAutoRefreshPolicy.shouldRefresh(
                bookLastCheckTime: $0.lastCheckTime, now: Date(), intervalMinutes: interval)
        }
        guard !due.isEmpty else { return }
        // 后台静默刷新：结果不打断用户
        _ = await BookshelfRefresh.refreshAll(books: due, container: container)
    }
}
```

2. 在 `Container.swift` 的 `private var autoBackup: WebDavAutoBackup?`（第 34 行）附近加：

```swift
    /// 书架自动刷新执行器（默认关闭）
    private var shelfAutoRefresh: ShelfAutoRefresher?
```

并在 init 末尾（`autoBackup` 接线之后，约第 106 行）加：

```swift
        // 书架自动刷新（配置默认关闭；启动后每分钟检查到期网络书）
        let shelfRefresh = ShelfAutoRefresher(container: self)
        shelfRefresh.start()
        shelfAutoRefresh = shelfRefresh
```

**Verification**
```bash
xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```

---

### Task B1-S2-4：配置中心开关 + 间隔 + UI 测试

**Files**
- modify: `App/Views/Phase3Views.swift`（`ConfigSettingsView`）
- modify: `Tests/LegadoUITests/LegadoUITests.swift`（`testConfigSettings` 补断言）

**Why**：用户可开关自动刷新并配置间隔。

**Change Necessity**：必须有 UI 读写 `auto_refresh_shelf` / `auto_refresh_interval`。

**Impact / Compatibility**：只新增 Section；不动既有 Section。

**Steps**
1. 在 `ConfigSettingsView` 的 `@AppStorage` 区（`userAgent` 附近）加：

```swift
@AppStorage("auto_refresh_shelf") private var autoRefreshShelf = false
@AppStorage("auto_refresh_interval") private var autoRefreshInterval = 30
```

2. 在「网络」Section 之前（或之后）新增「书架」Section：

```swift
            Section {
                Toggle("自动刷新书架目录", isOn: $autoRefreshShelf)
                Stepper(value: $autoRefreshInterval, in: 5...1440, step: 5) {
                    HStack {
                        Text("刷新间隔（分钟）")
                        Spacer()
                        Text("\(autoRefreshInterval)").foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("书架")
            } footer: {
                Text("开启后按间隔后台更新网络书目录；低于 5 分钟按 5 分钟算。")
            }
```

3. 在 `LegadoUITests.swift` 的 `testConfigSettings` 末尾（UA 断言后）补：

```swift
        // 自动刷新书架开关（滚动查找）
        let shelfSwitch = app.switches["自动刷新书架目录"]
        XCTAssertTrue(scrollUntilFound(shelfSwitch), "自动刷新书架开关缺失")
```

**Verification**
```bash
xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
xcodebuild test -only-testing:LegadoUITests/LegadoUITests/testConfigSettings
```


## Risks / Rollback

- 每切片一次 git 提交为回滚单位；`BookshelfView` 重构（S2-2）与执行器新增（S2-3）可拆两次提交。
- S2-3 执行器默认关闭，开启后每 60s 检查一次；仅对「到期」书真正刷新，对到期书多时会有一次并发刷新峰值（与手动下拉一致），可接受。
- 若 `ShelfAutoRefresher` 造成读写竞争（书在刷新时被用户删除/编辑），`saveBook/saveChapters` 是仓库层 upsert，无崩溃风险；失败被 `catch` 静默。
- 隔离性：`BookshelfRefresh` 沿用 `BookshelfView.refreshOne` 既有访问模式（`container` 为 @MainActor），若编译报隔离错误，把 `BookshelfRefresh` 的静态方法标 `@MainActor` 即可。

## Retirement

- 无旧路径退役。`BookshelfView.refreshOne` 是**移动**到 `BookshelfRefresh`（非删除逻辑）；如后续不需要 `refreshOne` 单本入口，保留亦可。
- `ShelfAutoRefresher` 为新增 owner，无旧实现。

## Self-Review

- Spec coverage：B1「自动刷新书架」项对应 S2-1..4。
- Placeholder scan：无 TBD/TODO；每步含完整代码/命令。
- Type consistency：`ShelfAutoRefreshPolicy.defaultIntervalMinutes` 等符号跨任务一致；`BookshelfRefresh.refreshAll` 返回元组与 `ShelfAutoRefresher` 使用一致。
- Compatibility：默认关闭；`BookshelfTocRefresher`/`BookRepository` 未改；手动刷新结果一致。
- Change necessity：每任务给出 min boundary。
- Existence check：3 个新 surface 均 add-with-proof，无新 owner 层。
- Complexity：抽取 `BookshelfRefresh` 后 `BookshelfView` 降熵。
- Architecture integrity：刷新归一点 = `BookshelfRefresh`；最终落地仍是 `BookshelfTocRefresher`。
- Verification：每任务列精确命令。
- Dual-track：无退役轨无 ADR 信号（`BookshelfView.refreshOne` 移动非删除，已注明）。
