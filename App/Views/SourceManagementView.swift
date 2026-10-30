import SwiftUI
import UniformTypeIdentifiers
import LegadoCore

/// 书源管理：列表 + 启停 + 增改 + 导入（文件/粘贴/网络/二维码）+ 导出 + 检测 + 批量 + 排序/筛选（P1-2）
struct SourceManagementView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var sources: [BookSource] = []
    // 导入/编辑（既有）
    @State private var showImporter = false
    @State private var showPasteSheet = false
    @State private var showNetworkImport = false
    @State private var showQRImport = false
    @State private var editingSource: BookSource?
    @State private var showEditor = false
    @State private var showDebug = false
    @State private var showLogin = false
    @State private var showCode = false
    @State private var pasteText = ""
    @State private var toastMessage: String?
    // P1-2：批量 / 排序 / 筛选 / 检测 / 导出
    @State private var selection = Set<String>()
    @State private var editing = false
    @State private var searchText = ""
    @State private var filterRaw = 0
    @State private var sortRaw = 0
    @State private var sortAscending = true
    // B2：分组筛选（nil=全部；"__none__"=未分组；否则为分组名）
    @State private var groupFilter: String?
    @State private var checking = false
    @State private var checkDone = 0
    @State private var checkTotal = 0
    @State private var exportedURL: URL?
    @State private var showShare = false
    @State private var showGroupManage = false
    // B2：批量移动到分组
    @State private var showAssignGroup = false
    // B15：二维码分享
    @State private var showQRShare = false
    @State private var qrImage: UIImage?
    @State private var qrCount = 0

    private var sort: BookSourceSort { BookSourceSort(rawValue: Int64(sortRaw)) ?? .customOrder }

    /// 去重后的非空分组名（排序）。
    private var distinctGroups: [String] {
        sources.compactMap { $0.bookSourceGroup }
            .filter { !$0.isEmpty }
            .reduce(into: []) { result, g in if !result.contains(g) { result.append(g) } }
            .sorted()
    }

    /// 按搜索词 + 筛选 + 分组 + 排序后的可见书源
    private var visibleSources: [BookSource] {
        var list = sources
        if !searchText.isEmpty {
            list = list.filter {
                $0.bookSourceName.localizedCaseInsensitiveContains(searchText)
                    || $0.bookSourceUrl.localizedCaseInsensitiveContains(searchText)
                    || ($0.bookSourceGroup ?? "").localizedCaseInsensitiveContains(searchText)
            }
        }
        if let groupFilter {
            list = list.filter {
                groupFilter == "__none__" ? ($0.bookSourceGroup ?? "").isEmpty : $0.bookSourceGroup == groupFilter
            }
        }
        switch filterRaw {
        case 1: list = list.filter { $0.enabled }
        case 2: list = list.filter { !$0.enabled }
        case 3: list = list.filter { !($0.loginUrl ?? "").isEmpty }
        case 4: list = list.filter { ($0.bookSourceGroup ?? "").isEmpty }
        case 5: list = list.filter { $0.enabledExplore }
        case 6: list = list.filter { !$0.enabledExplore }
        default: break
        }
        return sort.apply(list, ascending: sortAscending)
    }

    var body: some View {
        VStack(spacing: 0) {
            groupChipsBar
            List(selection: $selection) {
            Section("书源（\(visibleSources.count)）") {
                ForEach(visibleSources, id: \.bookSourceUrl) { source in
                    HStack(spacing: 0) {
                        NavigationLink {
                            // 点击行打开编辑器（等价 Android BookSourceActivity 点源进入编辑）
                            BookSourceEditView(source: source) { saved in
                                try? container.sources.saveSource(saved)
                                toastMessage = String(localized: "已保存书源")
                            }
                        } label: {
                            SourceInfoView(source: source)
                        }
                        Toggle("", isOn: Binding(
                            get: { source.enabled },
                            set: { on in toggle(source, enabled: on) }
                        ))
                        .labelsHidden()
                        .accessibilityLabel("启用 \(source.bookSourceName)")
                        .padding(.horizontal, 8)
                    }
                    .swipeActions(edge: .trailing) {
                        Button("删除", role: .destructive) {
                            try? container.sources.deleteSource(source.bookSourceUrl)
                        }
                    }
                }
                .onDelete { offsets in
                    delete(at: offsets)
                }
            }
            if checking {
                Section {
                    VStack(spacing: 8) {
                        ProgressView(value: Double(checkDone), total: Double(max(checkTotal, 1)))
                        Text("检测中 \(checkDone)/\(checkTotal)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
            }
        }
        .listTransparentBackground()
        }
        .searchable(text: $searchText, prompt: "搜索名称/URL/分组")
        .navigationTitle("书源管理")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(editing ? String(localized: "完成") : String(localized: "选择")) {
                    editing.toggle()
                    selection = []
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if editing {
                    batchMenu
                }
                filterMenu
                sortMenu
                moreMenu
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json, .plainText, .text],
            allowsMultipleSelection: true
        ) { result in
            importFiles(result)
        }
        .sheet(isPresented: $showDebug) {
            NavigationStack { BookSourceDebugView() }
        }
        .sheet(isPresented: $showLogin) {
            NavigationStack { SourceLoginView() }
        }
        .sheet(isPresented: $showCode) {
            NavigationStack { CodeEditView() }
        }
        .sheet(isPresented: $showPasteSheet) {
            pasteSheet
        }
        .sheet(isPresented: $showNetworkImport) {
            NetworkImportView { result in
                toastMessage = String(localized: "网络导入成功：新增 \(result.newCount) · 更新 \(result.updatedCount)")
            }
        }
        .sheet(isPresented: $showQRImport) {
            QRCodeImportView { result in
                toastMessage = String(localized: "二维码导入成功：新增 \(result.newCount) · 更新 \(result.updatedCount)")
            }
        }
        .sheet(isPresented: $showEditor) {
            BookSourceEditView(source: editingSource) { saved in
                try? container.sources.saveSource(saved)
                toastMessage = String(localized: "已保存书源")
            }
        }
        .sheet(isPresented: $showShare) {
            shareSheet
        }
        .sheet(isPresented: $showQRShare) {
            qrShareSheet
        }
        .sheet(isPresented: $showGroupManage) {
            NavigationStack { SourceGroupManageView() }
        }
        .sheet(isPresented: $showAssignGroup) {
            assignGroupSheet
        }
        .environment(\.editMode, editing ? .constant(.active) : .constant(.inactive))
        .toast(toastMessage)
        .task {
            for await list in container.sources.flowAll() {
                sources = list
            }
        }
    }

    // MARK: - 分组 chips

    /// 横向分组筛选 chips（全部/未分组/各分组）
    private var groupChipsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(String(localized: "全部"), value: nil)
                chip(String(localized: "未分组"), value: "__none__")
                ForEach(distinctGroups, id: \.self) { g in
                    chip(g, value: g)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial)
        .accessibilityLabel("分组筛选")
    }

    private func chip(_ name: String, value: String?) -> some View {
        Button {
            groupFilter = value
        } label: {
            Text(name)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    groupFilter == value ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.1),
                    in: Capsule())
                .foregroundStyle(groupFilter == value ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 工具栏

    /// 批量操作（编辑模式）
    private var batchMenu: some View {
        Menu {
            Button {
                batchToggle(true)
            } label: {
                Label("批量启用", systemImage: "checkmark.circle")
            }
            .disabled(selection.isEmpty)
            Button {
                batchToggle(false)
            } label: {
                Label("批量停用", systemImage: "xmark.circle")
            }
            .disabled(selection.isEmpty)
            Button {
                assignGroup()
            } label: {
                Label("移动到分组", systemImage: "folder")
            }
            .disabled(selection.isEmpty)
            Button {
                export(selected: true)
            } label: {
                Label("导出所选", systemImage: "square.and.arrow.up")
            }
            .disabled(selection.isEmpty)
            Button("删除所选", role: .destructive) {
                batchDelete()
            }
            .disabled(selection.isEmpty)
        } label: {
            Image(systemName: "checkmark.circle")
        }
        .accessibilityLabel("批量操作")
    }

    /// 筛选菜单（Android 快捷筛选：启用/停用/需登录/未分组/发现开关）
    private var filterMenu: some View {
        Menu {
            filterItem(0, String(localized: "全部"), image: "list.bullet")
            filterItem(1, String(localized: "已启用"), image: "checkmark.circle")
            filterItem(2, String(localized: "已停用"), image: "xmark.circle")
            filterItem(3, String(localized: "需登录"), image: "person.crop.circle")
            filterItem(4, String(localized: "未分组"), image: "folder")
            filterItem(5, String(localized: "启用发现"), image: "safari")
            filterItem(6, String(localized: "停用发现"), image: "safari.fill")
        } label: {
            Image(systemName: "line.3.horizontal.decrease.circle")
        }
        .accessibilityLabel("筛选")
    }

    private func filterItem(_ raw: Int, _ name: String, image: String) -> some View {
        Button {
            filterRaw = raw
        } label: {
            Label(name, systemImage: filterRaw == raw ? "checkmark" : image)
        }
    }

    /// 排序菜单（7 种 + 升降序）
    private var sortMenu: some View {
        Menu {
            ForEach(BookSourceSort.allCases, id: \.rawValue) { s in
                Button {
                    sortRaw = Int(s.rawValue)
                } label: {
                    Label(sortName(s), systemImage: sort == s ? "checkmark" : "")
                }
            }
            Divider()
            Button {
                sortAscending.toggle()
            } label: {
                Label(sortAscending ? String(localized: "升序") : String(localized: "降序"), systemImage: sortAscending ? "arrow.up" : "arrow.down")
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .accessibilityLabel("排序")
    }

    private func sortName(_ s: BookSourceSort) -> String {
        switch s {
        case .customOrder: return String(localized: "默认")
        case .name: return String(localized: "名称")
        case .url: return String(localized: "URL")
        case .weight: return String(localized: "权重")
        case .update: return String(localized: "更新时间")
        case .enabled: return String(localized: "是否启用")
        case .respond: return String(localized: "响应时间")
        }
    }

    /// 更多菜单（保留既有项 + 检测/导出）
    private var moreMenu: some View {
        Menu {
            Button("添加书源") {
                editingSource = nil
                showEditor = true
            }
            Button("粘贴导入") { showPasteSheet = true }
            Button("文件导入") { showImporter = true }
            Button("网络导入") { showNetworkImport = true }
            Button("二维码导入") { showQRImport = true }
            Button("二维码分享") { shareQR() }
            Divider()
            Button("检测书源") { checkAll() }
            Button("分组管理") { showGroupManage = true }
            Button("导出全部") { export(selected: false) }
            Divider()
            Button("书源调试") { showDebug = true }
            Button("书源登录") { showLogin = true }
            Button("代码编辑") { showCode = true }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("更多导入方式")
    }

    /// 导出分享面板（文件已写入 Documents，经系统分享）
    private var shareSheet: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let exportedURL {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.green)
                    Text("已导出 \(exportedURL.lastPathComponent)")
                        .font(.headline)
                    ShareLink(item: exportedURL) {
                        Label("分享文件", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .navigationTitle("导出书源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showShare = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    /// 二维码分享面板（B15）：展示生成的二维码 + 系统分享按钮
    private var qrShareSheet: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let qrImage {
                    Image(uiImage: qrImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 260, maxHeight: 260)
                        .accessibilityLabel("二维码")
                    Text("共 \(qrCount) 个书源")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    ShareLink(
                        item: Image(uiImage: qrImage),
                        preview: SharePreview("书源二维码", image: Image(uiImage: qrImage))
                    ) {
                        Label("分享", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Text("二维码生成失败")
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .navigationTitle("二维码分享")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showQRShare = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - 操作

    private func toggle(_ source: BookSource, enabled: Bool) {
        var s = source
        s.enabled = enabled
        try? container.sources.saveSource(s)
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            let source = visibleSources[index]
            try? container.sources.deleteSource(source.bookSourceUrl)
        }
    }

    private func batchToggle(_ enabled: Bool) {
        for url in selection {
            if var s = try? container.sources.getSource(url) {
                s.enabled = enabled
                try? container.sources.saveSource(s)
            }
        }
        selection = []
    }

    private func batchDelete() {
        for url in selection {
            try? container.sources.deleteSource(url)
        }
        selection = []
    }

    /// 批量移动到分组弹出层
    private var assignGroupSheet: some View {
        NavigationStack {
            List {
                Section("移动到分组") {
                    ForEach(distinctGroups, id: \.self) { g in
                        Button(g) { applyGroup(g) }
                    }
                    Button("清除分组") { applyGroup(nil) }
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
        let count = selection.count
        try? container.sources.setGroup(group, urls: selection)
        selection = []
        showAssignGroup = false
        toastMessage = group?.isEmpty == false
            ? String(localized: "已移动 \(count) 个书源到“\(group!)”")
            : String(localized: "已清除 \(count) 个书源的分组")
    }

    /// 导出（全部或所选）到 Documents 并弹分享面板
    private func export(selected: Bool) {
        let list = selected ? sources.filter { selection.contains($0.bookSourceUrl) } : visibleSources
        guard !list.isEmpty else {
            toastMessage = String(localized: "没有可导出的书源")
            return
        }
        do {
            let data = try JSONEncoder().encode(list)
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
                .appendingPathComponent("bookSource_\(Int(Date().timeIntervalSince1970)).json")
            try data.write(to: url)
            exportedURL = url
            if selected { selection = [] }
            showShare = true
        } catch {
            toastMessage = String(localized: "导出失败: \(error.localizedDescription)")
        }
    }

    /// 生成二维码分享（B15）：对当前可见书源生成二维码并弹分享面板
    private func shareQR() {
        let list = visibleSources
        guard !list.isEmpty else {
            toastMessage = String(localized: "没有可分享的书源")
            return
        }
        buildQR(from: list)
    }

    /// 把书源列表编码为 JSON（单个对象/数组）并生成二维码图片
    private func buildQR(from list: [BookSource]) {
        do {
            let data: Data
            if list.count == 1 {
                data = try JSONEncoder().encode(list[0])
            } else {
                data = try JSONEncoder().encode(list)
            }
            guard let text = String(data: data, encoding: .utf8),
                  let image = QRCode.image(from: text, scale: 8) else {
                toastMessage = String(localized: "二维码生成失败")
                return
            }
            qrImage = image
            qrCount = list.count
            showQRShare = true
        } catch {
            toastMessage = String(localized: "二维码生成失败: \(error.localizedDescription)")
        }
    }

    /// 检测当前可见书源（并发，写回 respondTime，toast 汇总）
    private func checkAll() {
        let targets = visibleSources
        guard !checking, !targets.isEmpty else { return }
        checking = true
        checkDone = 0
        checkTotal = targets.count
        let context = container.webBookContext()
        Task {
            var results: [CheckSourceResult] = []
            await withTaskGroup(of: CheckSourceResult?.self) { group in
                for source in targets {
                    group.addTask {
                        await CheckSource.check(source: source, context: context)
                    }
                }
                for await r in group {
                    if let r { results.append(r) }
                    checkDone += 1
                }
            }
            var failed = 0
            for r in results {
                if !r.success { failed += 1 }
                if r.respondTime > 0, var s = try? container.sources.getSource(r.sourceUrl) {
                    s.respondTime = r.respondTime
                    try? container.sources.saveSource(s)
                }
            }
            checking = false
            checkTotal = 0
            toastMessage = failed == 0
                ? String(localized: "检测完成：全部 \(results.count) 个书源可用")
                : String(localized: "检测完成：\(results.count - failed)/\(results.count) 可用，\(failed) 个失效")
        }
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else { continue }
                importJSON(String(data: data, encoding: .utf8) ?? "")
            }
        case .failure:
            break
        }
    }

    private func importJSON(_ json: String) {
        do {
            let result = try BookSourceImporter.importFromJSON(json, repo: container.sources)
            toastMessage = String(localized: "已导入 \(result.totalCount) 个书源（新增 \(result.newCount) · 更新 \(result.updatedCount)）")
        } catch {
            toastMessage = error.localizedDescription
        }
    }

    private var pasteSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("粘贴书源 JSON（单个对象或数组）")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextEditor(text: $pasteText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxHeight: .infinity)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.3)))
            }
            .padding()
            .navigationTitle("导入书源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showPasteSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") {
                        importJSON(pasteText)
                        pasteText = ""
                        showPasteSheet = false
                    }
                    .disabled(pasteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// 书源行信息（名称/分组/状态标签；开关独立置于 NavigationLink 外）
private struct SourceInfoView: View {
    let source: BookSource

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(source.bookSourceName)
                    .font(.body)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let group = source.bookSourceGroup, !group.isEmpty {
                        Text(group)
                            .font(.caption2)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.15), in: Capsule())
                    }
                    if source.enabledExplore {
                        Label("发现", systemImage: "safari")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if !(source.exploreUrl ?? "").isEmpty {
                        Label("探索", systemImage: "sparkles")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if source.respondTime > 0 {
                        Text("\(source.respondTime)ms")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.vertical, 2)
    }
}
