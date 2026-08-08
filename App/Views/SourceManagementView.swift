import SwiftUI
import UniformTypeIdentifiers
import LegadoCore

/// 书源管理：列表 + 启停 + 增改 + 导入（文件/粘贴/网络/二维码）/导出
struct SourceManagementView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var sources: [BookSource] = []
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

    var body: some View {
        List {
            Section("书源（\(sources.count)）") {
                ForEach(sources, id: \.bookSourceUrl) { source in
                    HStack(spacing: 0) {
                        NavigationLink {
                            // 点击行打开编辑器（等价 Android BookSourceActivity 点源进入编辑）
                            BookSourceEditView(source: source) { saved in
                                try? container.sources.saveSource(saved)
                                toastMessage = "已保存书源"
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
        }
        .navigationTitle("书源管理")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("添加书源") {
                        editingSource = nil
                        showEditor = true
                    }
                    Button("粘贴导入") { showPasteSheet = true }
                    Button("文件导入") { showImporter = true }
                    Button("网络导入") { showNetworkImport = true }
                    Button("二维码导入") { showQRImport = true }
                    Button("书源调试") { showDebug = true }
                    Button("书源登录") { showLogin = true }
                    Button("代码编辑") { showCode = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("更多导入方式")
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
                toastMessage = "网络导入成功：新增 \(result.newCount) · 更新 \(result.updatedCount)"
            }
        }
        .sheet(isPresented: $showQRImport) {
            QRCodeImportView { result in
                toastMessage = "二维码导入成功：新增 \(result.newCount) · 更新 \(result.updatedCount)"
            }
        }
        .sheet(isPresented: $showEditor) {
            BookSourceEditView(source: editingSource) { saved in
                try? container.sources.saveSource(saved)
                toastMessage = "已保存书源"
            }
        }
        // 遗留3：非模态 toast（自动消失），替代原"提示"alert——成功/失败提示都不再需要点"好"
        .toast(toastMessage)
        .task {
            for await list in container.sources.flowAll() {
                sources = list
            }
        }
    }

    // MARK: - 操作

    private func toggle(_ source: BookSource, enabled: Bool) {
        var s = source
        s.enabled = enabled
        try? container.sources.saveSource(s)
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            let source = sources[index]
            try? container.sources.deleteSource(source.bookSourceUrl)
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
            toastMessage = "已导入 \(result.totalCount) 个书源（新增 \(result.newCount) · 更新 \(result.updatedCount)）"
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
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.vertical, 2)
    }
}
