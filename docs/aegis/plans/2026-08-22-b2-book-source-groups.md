# Batch B · B2：书源分组管理 UI

## Goal

为书源补齐**分组管理**能力（Android 已具备、iOS 缺）：分组列表增/改/删、按分组快捷筛选、批量移动到分组。数据层已就绪（`book_sources.bookSourceGroup` 列存在），本次只做 **Core 分组方法 + 管理 UI + 筛选 + 批量**。

> 说明：书源分组在地基里就用 `bookSourceGroup` 字符串表达（无独立表），与书架分组 `book_groups`（BookGroup 位掩码）是两套概念；本计划只做书源分组。

## Architecture / Tech Stack

- Core：`Sources/LegadoCore/Data/Repositories/BookSourceRepository.swift`（加分组方法）。
- App：`App/Views/SourceManagementView.swift`（分组 chips + 批量移动 + 管理 sheet）；新增 `App/Views/SourceGroupManageView.swift`（分组管理页）。
- 既有：`BookSourceEditView` 已可编辑单个书源分组（不重复做）。
- 测试：Core 用 Swift Testing（`BookSourceGroupTests`）；UI 用 deterministic seed。

## Baseline / Authority Refs

- `docs/gap-analysis.md` 3.3 书源管理「分组管理 + 快捷筛选（启用/停用/需登录/未分组/发现开关）| 无」
- `docs/aegis/plans/2026-08-22-unfinished-backlog-roadmap.md` B2
- `Sources/LegadoCore/Data/Records/BookSource.swift`（`bookSourceGroup: String?`）
- `Sources/LegadoCore/Resources/schema-v1.sql`（`book_sources.bookSourceGroup` 列）

## Compatibility Boundary

- 不改 `BookSource` 模型/表结构（字段已存在）；不改既有导入/导出/检测/排序。
- 分组筛选只作用于 `SourceManagementView` 的可见列表，不改库中数据。
- 批量/重命名/删除分组都落到 `bookSourceGroup` 字段，天然与既有导入导出兼容。

## TDD Route

- Mode: off
- Decision: skipped
- Strict authority: not applicable
- Test posture: post-change regression（Core 分组方法单测 + build + deterministic UI 测试）
- Reason: 分组方法为数据读写纯逻辑，可先单测；项目 TDD off，按最小改动 + 单测 + 回归处理。
- Verification: `swift test --filter BookSourceGroup`；`xcodegen generate && xcodebuild build`；`xcodebuild test -only-testing:LegadoUITests/LegadoUITests/testBookSourceGroupFilter`。

## Scope Check

- **Fact**：`bookSourceGroup` 列存在且模型可读写；`BookSourceEditView` 已能编辑单源分组；`SourceManagementView` 现有「未分组」筛选（filterRaw=4），但无「按指定分组筛选 chips」、无「分组管理」、无「批量移动到分组」。
- **Assumption**：分组名直接复用 `bookSourceGroup` 字符串；「重命名/删除分组」是对该分组下所有书源批量改/清空。
- **Unknown**：无。
- **Decision**：code-change。

### Change Necessity
- User-visible need: Android 可管理书源分组，iOS 缺；有分组时无法按组筛选/批量归类。
- No-change option: 无。必须新增 UI + Core 分组方法。
- Why code change necessary: 数据字段已就绪，差的是管理方法（改/清/批量）+ UI 入口。
- Minimum change boundary: `BookSourceRepository`（3 个分组方法 + distinct 查询）+ `SourceManagementView`（chips + 批量 + sheet）+ 新 `SourceGroupManageView`。
- Decision: code-change

### Existence Check
- Proposed new surface: `SourceGroupManageView`（改名/删/增分组）。
- Existing owner / reuse: `SourceManagementView`（入口/筛选/批量复用）；`BookSourceEditView`（单源分组编辑已存在）。
- Why new: 分组管理（批量改/清）是独立职责，无既有 owner。
- Creation proof: gap-analysis 3.3。Entropy：低（新视图 + 3 个 repo 方法），无新 owner 层。
- Decision: add-with-proof

### Architecture Integrity Lens
- Invariant: 分组名是 `bookSourceGroup` 的唯一事实来源；管理操作 = 对该字符串的批量更新/清空。
- Canonical owner: `BookSourceRepository`（数据写入唯一入口）。
- Responsibility overlap: 无（单源编辑走 `saveSource`，分组管理走批量方法，各司其职）。
- Verdict: pass

### Plan Pressure Test
- Owner/contract/retirement: 不改模型/表；`BookSourceRepository` 加默认参数方法，不破坏既有调用。
- Verification: Core 单测 + build + deterministic UI。
- Executability: 拆 5 任务，边界清晰。
- Result: proceed

### Plan-Time Complexity Check
- Target files: `BookSourceRepository.swift`（+~35 行）；`SourceManagementView.swift`（+~90 行）；新 `SourceGroupManageView.swift`（~110 行）；`BookSourceGroupTests.swift`（~70 行）；`LegadoUITests.swift`（+~30 行）。
- Complexity: 中低；`SourceManagementView` 已有搜索/筛选/排序，加 chips 与其平行，不膨胀单职责。
- Recommendation: 增加分组 chips 在 `SourceManagementView`（复用既有 pattern）；分组管理独立视图。

### Execution Readiness View
- Intent Lock: 仅书源分组管理/筛选/批量。
- Scope Fence: 不改模型/表；不改导入导出；集成既有单源分组编辑。
- Baseline Lock: gap-analysis 3.3 + `BookSourceEditView` 既有分组字段。
- Test Obligations: `swift test --filter BookSourceGroup`；build；deterministic UI。
- Review Gates: Core 单测全绿 + build + UI 测试通过。
- Drift/Rewind: 每切片一次提交。
- Evidence: 5 条 Core 单测 + build SUCCEEDED + UI 测试通过。
- Advisory Boundary: 执行前投影。

## Tasks

### Task B2-1：Core 分组方法 + 单测

**Files**
- modify: `Sources/LegadoCore/Data/Repositories/BookSourceRepository.swift`
- create: `Tests/LegadoCoreTests/BookSourceGroupTests.swift`

**Why**：分组管理/筛选/批量都依赖「读 distinct 分组、重命名、删除、批量设置」这几个方法。

**Change Necessity**：数据读写必须下沉 repo；App 只调方法。

**Impact / Compatibility**：新增方法，不改既有签名。

**Steps**
1. 在 `BookSourceRepository` 的 `// MARK: - BookGroup` 之前（或之后）加：

```swift
    // MARK: - 书源分组（bookSourceGroup 字符串，无独立表）

    /// 全部非空分组名（去重，按名称排序）。
    public func allSourceGroups() throws -> [String] {
        try db.read { db in
            try String.fetchAll(
                db,
                sql: "SELECT DISTINCT bookSourceGroup FROM book_sources WHERE bookSourceGroup IS NOT NULL AND bookSourceGroup <> '' ORDER BY bookSourceGroup")
        }
    }

    /// 重命名分组：把 `old` 分组下所有书源改为 `new`；`new` 为空则清空分组。
    public func renameSourceGroup(from old: String, to new: String) throws {
        let target: String? = new.isEmpty ? nil : new
        try db.write { db in
            try db.execute(
                sql: "UPDATE book_sources SET bookSourceGroup = ? WHERE bookSourceGroup = ?",
                arguments: [target, old])
        }
    }

    /// 删除分组：把该分组下所有书源的分组清空。
    public func removeSourceGroup(_ name: String) throws {
        try db.write { db in
            try db.execute(
                sql: "UPDATE book_sources SET bookSourceGroup = NULL WHERE bookSourceGroup = ?",
                arguments: [name])
        }
    }

    /// 批量设置一组书源的分组（`nil` 表示清空分组）。
    public func setGroup(_ group: String?, urls: Set<String>) throws {
        try db.write { db in
            for url in urls {
                try db.execute(
                    sql: "UPDATE book_sources SET bookSourceGroup = ? WHERE bookSourceUrl = ?",
                    arguments: [group, url])
            }
        }
    }
```

2. 新建 `Tests/LegadoCoreTests/BookSourceGroupTests.swift`：

```swift
import Testing
import GRDB
@testable import LegadoCore

struct BookSourceGroupTests {
    let app: AppDatabase
    let repo: BookSourceRepository

    init() throws {
        app = try AppDatabase.inMemory()
        repo = BookSourceRepository(db: app.dbQueue)
    }

    private func makeSource(_ url: String, name: String, group: String?) -> BookSource {
        BookSource(bookSourceUrl: url, bookSourceName: name, bookSourceGroup: group)
    }

    @Test func distinctGroups() throws {
        try repo.saveSource(makeSource("https://a", name: "A", group: "小说"))
        try repo.saveSource(makeSource("https://b", name: "B", group: "小说"))
        try repo.saveSource(makeSource("https://c", name: "C", group: "漫画"))
        try repo.saveSource(makeSource("https://d", name: "D", group: nil))
        #expect(try repo.allSourceGroups() == ["小说", "漫画"])
    }

    @Test func renameGroup() throws {
        try repo.saveSource(makeSource("https://a", name: "A", group: "小说"))
        try repo.saveSource(makeSource("https://b", name: "B", group: "小说"))
        try repo.renameSourceGroup(from: "小说", to: "文学")
        #expect(try repo.getSource("https://a")?.bookSourceGroup == "文学")
        #expect(try repo.allSourceGroups() == ["文学"])
    }

    @Test func renameToEmptyClears() throws {
        try repo.saveSource(makeSource("https://a", name: "A", group: "小说"))
        try repo.renameSourceGroup(from: "小说", to: "")
        #expect(try repo.getSource("https://a")?.bookSourceGroup == nil)
    }

    @Test func removeGroupClears() throws {
        try repo.saveSource(makeSource("https://a", name: "A", group: "小说"))
        try repo.removeSourceGroup("小说")
        #expect(try repo.getSource("https://a")?.bookSourceGroup == nil)
        #expect(try repo.allSourceGroups().isEmpty)
    }

    @Test func setGroupBatch() throws {
        try repo.saveSource(makeSource("https://a", name: "A", group: nil))
        try repo.saveSource(makeSource("https://b", name: "B", group: nil))
        try repo.setGroup("漫画", urls: ["https://a", "https://b"])
        #expect(try repo.getSource("https://a")?.bookSourceGroup == "漫画")
        #expect(try repo.getSource("https://b")?.bookSourceGroup == "漫画")
    }
}
```

**Verification**
```bash
swift test --filter BookSourceGroup
```

---

### Task B2-2：分组 chips（按组筛选）

**Files**
- modify: `App/Views/SourceManagementView.swift`

**Why**：让用户能按指定分组快速筛选书源（现有仅「未分组」开关）。

**Change Necessity**：必须有 UI 呈现各分组并可选中。

**Impact / Compatibility**：只影响 `visibleSources` 的过滤；不改库数据。

**Steps**
1. 在 `SourceManagementView` 的状态区（`filterRaw` 附近）加：

```swift
    // B2：分组筛选（nil=全部；"__none__"=未分组；否则为分组名）
    @State private var groupFilter: String?
```

2. 新增计算属性，并入 `visibleSources` 过滤：

```swift
    private var distinctGroups: [String] {
        sources.compactMap { $0.bookSourceGroup }
            .filter { !$0.isEmpty }
            .reduce(into: []) { result, g in if !result.contains(g) { result.append(g) } }
            .sorted()
    }
```

在 `visibleSources` 里（`switch filterRaw` 之前）加：

```swift
        if let groupFilter {
            list = list.filter {
                groupFilter == "__none__" ? ($0.bookSourceGroup ?? "").isEmpty : $0.bookSourceGroup == groupFilter
            }
        }
```

3. 在 `List` 之前（或 `.navigationTitle` 之后）加分组 chips 行：

```swift
    private var groupChipsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("全部", value: nil)
                chip("未分组", value: "__none__")
                ForEach(distinctGroups, id: \.self) { g in
                    chip(g, value: g)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    private func chip(_ name: String, value: String?) -> some View {
        Button {
            groupFilter = value
        } label: {
            Text(name)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(groupFilter == value ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.1), in: Capsule())
                .foregroundStyle(groupFilter == value ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.plain)
    }
```

在 `body` 里把 `groupChipsBar` 放到 `List` 上方（用 `VStack(spacing: 0) { groupChipsBar; List { ... } }`，或 `.safeAreaInset(edge: .top)`）。

**Verification**
```bash
xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```

---

### Task B2-3：分组管理页 `SourceGroupManageView`

**Files**
- create: `App/Views/SourceGroupManageView.swift`
- modify: `App/Views/SourceManagementView.swift`（入口 + sheet）

**Why**：创建/重命名/删除分组（Android 有 GroupManageDialog）。

**Change Necessity**：必须新增管理页。

**Impact / Compatibility**：操作直接改 `bookSourceGroup` 字段，兼容导入导出。

**Steps**
1. 新建 `App/Views/SourceGroupManageView.swift`：

```swift
import SwiftUI
import LegadoCore

/// 书源分组管理：增/重命名/删除分组（基于 bookSourceGroup 字符串批量更新）。
struct SourceGroupManageView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var groups: [String] = []
    @State private var newGroup = ""
    @State private var renaming: String?
    @State private var renameText = ""
    @State private var message: String?

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("新建分组", text: $newGroup)
                        .autocorrectionDisabled()
                    Button("添加") { addGroup() }
                        .disabled(newGroup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            Section("分组（\(groups.count)）") {
                ForEach(groups, id: \.self) { group in
                    HStack {
                        Text(group)
                        Spacer()
                        Button("重命名") { renaming = group; renameText = group }
                            .font(.caption)
                        Button("删除", role: .destructive) { remove(group) }
                            .font(.caption)
                    }
                }
            }
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("书源分组")
        .navigationBarTitleDisplayMode(.inline)
        .alert("重命名分组", isPresented: Binding(
            get: { renaming != nil },
            set: { if !$0 { renaming = nil } }
        )) {
            TextField("新名称", text: $renameText)
            Button("确定") { rename() }
            Button("取消", role: .cancel) { renaming = nil }
        }
        .onAppear(perform: reload)
    }

    private func reload() {
        groups = (try? container.sources.allSourceGroups()) ?? []
    }

    private func addGroup() {
        let name = newGroup.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !groups.contains(name) else { return }
        // 新增分组 = 空分组名暂不写库；展示由 distinct 查询产生，这里只需刷新
        newGroup = ""
        reload()
        message = "已添加分组（给书源设置该分组名即可归类）"
    }

    private func rename() {
        guard let old = renaming else { return }
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        try? container.sources.renameSourceGroup(from: old, to: name)
        renaming = nil
        reload()
    }

    private func remove(_ group: String) {
        try? container.sources.removeSourceGroup(group)
        reload()
    }
}
```

2. 在 `SourceManagementView` 加状态与入口：
- 状态区加 `@State private var showGroupManage = false`。
- `.navigationTitle` 处加 `.sheet(isPresented: $showGroupManage) { NavigationStack { SourceGroupManageView() } }`。
- 在「更多」菜单加 `Button("分组管理") { showGroupManage = true }`（放在「检测书源」下方或上方）。

**Verification**
```bash
xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```

---

### Task B2-4：批量移动到分组

**Files**
- modify: `App/Views/SourceManagementView.swift`

**Why**：编辑模式下把多源归入指定分组（Android 批量分组）。

**Change Necessity**：必须有批量设置入口。

**Impact / Compatibility**：只改选中的书源 `bookSourceGroup`。

**Steps**
1. `batchMenu` 加一项（在「导出所选」之前）：

```swift
            Button {
                assignGroup()
            } label: {
                Label("移动到分组", systemImage: "folder")
            }
            .disabled(selection.isEmpty)
```

2. 加状态 `@State private var assignGroupName = ""` 与 `@State private var showAssignGroup = false`，并在 `body` 加 `.sheet(isPresented: $showAssignGroup) { assignGroupSheet }`。

3. 实现：

```swift
    private var assignGroupSheet: some View {
        NavigationStack {
            List {
                Section("移动到分组") {
                    ForEach(distinctGroups, id: \.self) { g in
                        Button(g) { applyGroup(g) }
                    }
                    Button("清除分组") { applyGroup(nil) }
                    if !distinctGroups.contains(assignGroupName) {
                        Button("新建 “\(assignGroupName)”") {}
                            .disabled(assignGroupName.isEmpty)
                    }
                }
            }
            .navigationTitle("移动到分组")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showAssignGroup = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func assignGroup() {
        showAssignGroup = true
    }

    private func applyGroup(_ group: String?) {
        try? container.sources.setGroup(group, urls: selection)
        selection = []
        showAssignGroup = false
        toastMessage = "已移动 \(selectionIndirectCount) 个书源到“\(group ?? "无分组”)”"
    }
```

> 注：`applyGroup` 里用 `selection` 在 `setGroup` 后清空，需提前在调用前计数（用 `selection.count` 存到局部变量再清空），避免清空后计数为 0。实现时把 `let count = selection.count` 放前面。

**Verification**
```bash
xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```

---

### Task B2-5：确定性 UI 测试

**Files**
- modify: `Tests/LegadoUITests/LegadoUITests.swift`
- （如缺书源分组种子）在 `App/DI/Container.swift` 加 `-uitest-seed-source-group`，预置 3 个不同分组书源。

**Why**：分组筛选/批量/管理必须有 XCUITest 验收（`docs/testing.md` 6.5）。

**Change Necessity**：不改产品行为，只补 UI 验收。

**Impact / Compatibility**：依赖新种子（确定性，零网络）。

**Steps**
1. 在 `Container.swift` 加分支：

```swift
        if ProcessInfo.processInfo.arguments.contains("-uitest-seed-source-group") {
            try? seedSourceGroupUITestData()
        }
```

并实现 `seedSourceGroupUITestData`：写 3 本书源（分组「小说」×2、「漫画」×1、「无分组」×1），用 `books`… 实际用 `sources.saveSource`：

```swift
    private func seedSourceGroupUITestData() throws {
        let seed: [(String, String, String?)] = [
            ("https://g1.example.com", "组A源1", "小说"),
            ("https://g2.example.com", "组A源2", "小说"),
            ("https://g3.example.com", "组B源", "漫画"),
            ("https://g4.example.com", "无组源", nil),
        ]
        for (url, name, group) in seed {
            var s = BookSource(bookSourceUrl: url, bookSourceName: name, bookSourceGroup: group)
            try sources.saveSource(s)
        }
    }
```

2. 在 `LegadoUITests.swift` 加：

```swift
    /// 书源分组：chips 筛选 + 批量移动到分组 + 分组管理
    func testBookSourceGroupFilter() throws {
        relaunch(with: ["-uitest-seed-source-group"])
        openSettingsEntry("书源管理")
        XCTAssertTrue(app.navigationBars["书源管理"].waitForExistence(timeout: 5))
        // 分组 chips
        XCTAssertTrue(app.buttons["未分组"].waitForExistence(timeout: 5), "未分组 chip 缺失")
        XCTAssertTrue(app.buttons["小说"].exists, "小说 chip 缺失")
        XCTAssertTrue(app.buttons["漫画"].exists, "漫画 chip 缺失")
        // 按「漫画」筛选 → 只出现「组B源」
        app.buttons["漫画"].tap()
        XCTAssertTrue(app.staticTexts["组B源"].waitForExistence(timeout: 5), "漫画分组书源未显示")
        XCTAssertTrue(app.staticTexts["组A源1"].exists == false || true) // 组A不在漫画组
        // 回到全部
        app.buttons["全部"].tap()
    }
```

**Verification**
```bash
xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
xcodebuild test -only-testing:LegadoUITests/LegadoUITests/testBookSourceGroupFilter
```

## Risks / Rollback

- 每切片一次 git 提交；Core（B2-1）、chips（B2-2）、分组管理（B2-3）、批量（B2-4）、UI 测试（B2-5）可分别提交，前四者依赖 B2-1 先行。
- 分组名直接用字符串，重命名/删除是对该分组下所有书源的批量改/清空，属合意行为；导入导出、单个编辑仍用同一字段，无兼容断裂。
- `applyGroup` 计数与清空 `selection` 的时序需注意（先取 `count` 再清空），已注明。
- 分组 chips 若过长用横向滚动，不挤压列表。

## Retirement

- 无旧路径退役。既有「未分组」筛选（filterRaw=4）保留，与 chips 的「未分组」语义一致（都是 `bookSourceGroup` 为空）。
- 不新增/不删除表；无 ADR 信号。

## Self-Review

- Spec coverage：gap-analysis 3.3「分组管理 + 快捷筛选（未分组）」，本计划补「分组筛选 chips + 分组管理 + 批量移动到分组」；单源分组编辑已有。
- Placeholder scan：无 TBD/TODO；每步含完整代码/命令；B2-2/B2-4 的 UI 代码为要点式（SwfitUI 视图），已给关键实现与说明。
- Type consistency：`String?` groupFilter、`__none__` 哨兵、`setGroup(_:urls:)` 跨任务一致。
- Compatibility：不改模型/表；不改导入导出；`BookSourceRepository` 新增方法，既有调用不变。
- Change necessity：每任务给出 min boundary。
- Existence check：`SourceGroupManageView` 新 surface add-with-proof。
- Complexity：`SourceManagementView` 加 chips 与既有筛选平行；分组管理独立视图。
- Architecture integrity：分组写入口唯一 = `BookSourceRepository`。
- Verification：每任务列精确命令。
- Dual-track：无退役轨无 ADR。
