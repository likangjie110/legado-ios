import LegadoCore
import SwiftUI
import UniformTypeIdentifiers

/// 排版方案管理：内置 5 套预设 + 保存当前参数 + 导入/导出 JSON。
///
/// 生效路径只有一条：应用方案时写入现有的 `reader_font_size` 等 UserDefaults 键
/// （或字号/行距/主题的 Binding），方案库本身不参与排版计算，避免双真源。
struct ReaderLayoutSettingsView: View {
    @Binding var fontSize: CGFloat
    @Binding var lineHeight: CGFloat
    @Binding var themeIndex: Int
    @AppStorage("reader_page_margin") private var pageMargin = 20.0
    @AppStorage("reader_paragraph_spacing") private var paragraphSpacing = 0.0
    @AppStorage("reader_font_design") private var fontDesignRaw = 0
    @AppStorage("reader_layouts") private var layoutsRaw = ""
    @AppStorage("reader_active_layout") private var activeLayoutID = ""

    @State private var library: [ReaderLayoutProfile] = []
    @State private var newName = ""
    @State private var message: String?
    @State private var showImporter = false
    @State private var exportURL: URL?

    var body: some View {
        Form {
            Section {
                ForEach(library) { profile in
                    Button {
                        apply(profile)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(profile.name)
                                Text(
                                    String(
                                        localized:
                                            "\(Int(profile.fontSize)) 号 · 行距 \(String(format: "%.1f", profile.lineHeight)) · 边距 \(Int(profile.pageMargin))"
                                    )
                                )
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if profile.id == activeLayoutID {
                                HStack(spacing: 4) {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.accentColor)
                                    Text("当前")
                                        .font(.caption2)
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("reader-layout-\(profile.id)")
                }
                .onDelete(perform: delete)
            } header: {
                Text("布局方案")
            } footer: {
                Text("点击方案立即应用到阅读器；左滑删除。删除当前方案不会改变已生效的排版。")
            }

            Section("保存当前排版") {
                TextField("方案名称", text: $newName)
                Button("保存为新方案") { saveCurrent() }
                    .disabled(library.count >= 20)
                if library.count >= 20 {
                    Text("最多保存 20 套方案")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Section("导入 / 导出") {
                Button("导入方案文件") { showImporter = true }
                if let exportURL {
                    ShareLink(item: exportURL) {
                        Label("导出全部方案", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Button("导出全部方案") { prepareExport() }
                }
            }

            if let message {
                Section {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("布局方案")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            handleImport(result)
        }
        .onAppear {
            library = ReaderLayoutProfile.decodeLibrary(layoutsRaw)
            layoutsRaw = ReaderLayoutProfile.encodeLibrary(library)
        }
    }

    /// 应用方案：写入生效参数（Binding + UserDefaults）。
    private func apply(_ profile: ReaderLayoutProfile) {
        let fixed = profile.clamped()
        fontSize = CGFloat(fixed.fontSize)
        lineHeight = CGFloat(fixed.lineHeight)
        pageMargin = fixed.pageMargin
        paragraphSpacing = fixed.paragraphSpacing
        fontDesignRaw = fixed.fontDesign
        themeIndex = fixed.themeIndex
        activeLayoutID = fixed.id
        message = String(localized: "已应用「\(fixed.name)」")
    }

    /// 用当前生效参数保存为新方案（名称重复时追加序号，最多 20 套）。
    private func saveCurrent() {
        guard library.count < 20 else { return }
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = ReaderLayoutProfile.current(
            name: name,
            fontSize: Double(fontSize),
            lineHeight: Double(lineHeight),
            pageMargin: pageMargin,
            paragraphSpacing: paragraphSpacing,
            fontDesign: fontDesignRaw,
            themeIndex: themeIndex
        )
        var candidate = profile
        var suffix = 2
        while library.contains(where: { $0.name == candidate.name }) {
            candidate.name = "\(profile.name) \(suffix)"
            suffix += 1
        }
        library.append(candidate)
        layoutsRaw = ReaderLayoutProfile.encodeLibrary(library)
        activeLayoutID = candidate.id
        newName = ""
        message = String(localized: "已保存「\(candidate.name)」")
    }

    private func delete(at offsets: IndexSet) {
        let removed = offsets.compactMap { library.indices.contains($0) ? library[$0] : nil }
        library.remove(atOffsets: offsets)
        if library.isEmpty {
            library = ReaderLayoutProfile.presets
            message = String(localized: "至少保留一套方案，已恢复内置预设")
        }
        if removed.contains(where: { $0.id == activeLayoutID }) {
            activeLayoutID = ""
        }
        layoutsRaw = ReaderLayoutProfile.encodeLibrary(library)
    }

    /// 导入：与现有库合并，按名称去重（同名保留现有，导入项加序号）；总量不超过 20。
    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer {
                if accessing { url.stopAccessingSecurityScopedResource() }
            }
            guard let data = try? Data(contentsOf: url),
                let imported = try? JSONDecoder().decode([ReaderLayoutProfile].self, from: data)
            else {
                message = String(localized: "文件格式无效，未导入")
                return
            }
            var merged = library
            var added = 0
            for raw in imported {
                guard merged.count < 20 else { break }
                var profile = raw.clamped()
                var suffix = 2
                while merged.contains(where: { $0.name == profile.name }) {
                    profile.name = "\(raw.clamped().name) \(suffix)"
                    suffix += 1
                }
                merged.append(profile)
                added += 1
            }
            library = merged
            layoutsRaw = ReaderLayoutProfile.encodeLibrary(library)
            message = String(localized: "已导入 \(added) 套方案")
        case .failure:
            message = String(localized: "文件读取失败")
        }
    }

    /// 导出：把当前库写到临时文件，供 ShareLink 分享。
    private func prepareExport() {
        let text = ReaderLayoutProfile.encodeLibrary(library)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("legado-reader-layouts.json")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            exportURL = url
            message = String(localized: "已生成导出文件")
        } catch {
            message = String(localized: "导出失败")
        }
    }
}
