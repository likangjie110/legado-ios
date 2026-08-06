import SwiftUI
import UniformTypeIdentifiers
import LegadoCore

/// 书源管理：列表 + 启停 + 导入（JSON 文件/粘贴）/导出
struct SourceManagementView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var sources: [BookSource] = []
    @State private var showImporter = false
    @State private var showPasteSheet = false
    @State private var pasteText = ""
    @State private var toastMessage: String?

    var body: some View {
        List {
            Section("书源（\(sources.count)）") {
                ForEach(sources, id: \.bookSourceUrl) { source in
                    SourceRow(source: source) { enabled in
                        toggle(source, enabled: enabled)
                    }
                }
                .onDelete { offsets in
                    delete(at: offsets)
                }
            }
        }
        .navigationTitle("书源管理")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("粘贴导入") { showPasteSheet = true }
                Button {
                    showImporter = true
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .accessibilityLabel("导入书源文件")
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json, .plainText, .text],
            allowsMultipleSelection: true
        ) { result in
            importFiles(result)
        }
        .sheet(isPresented: $showPasteSheet) {
            pasteSheet
        }
        .alert("提示", isPresented: Binding(
            get: { toastMessage != nil },
            set: { if !$0 { toastMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(toastMessage ?? "")
        }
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
        let parsed = BookSourceImporter.parse(json)
        guard !parsed.isEmpty else {
            toastMessage = "无法解析书源 JSON"
            return
        }
        for source in parsed {
            try? container.sources.saveSource(source)
        }
        toastMessage = "已导入 \(parsed.count) 个书源"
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

/// 书源行：启停 + 状态
private struct SourceRow: View {
    let source: BookSource
    let onToggle: (Bool) -> Void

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
            Spacer()
            Toggle("", isOn: Binding(
                get: { source.enabled },
                set: { onToggle($0) }
            ))
            .labelsHidden()
        }
        .padding(.vertical, 2)
    }
}
