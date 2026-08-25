import SwiftUI
import LegadoCore

// MARK: - 规则订阅（等价 Android RuleSubActivity）

/// 规则订阅：从 URL 拉取规则 JSON 应用到对应类型（书源/RSS/正文替换/TXT 目录）
struct RuleSubsView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var subs: [RuleSub] = []
    @State private var showAdd = false
    @AppStorage("rulesub_auto_update") private var autoUpdateAll = false

    var body: some View {
        List {
            Section {
                Toggle("启用自动更新", isOn: $autoUpdateAll)
            } header: {
                Text("规则订阅（\(subs.count)）")
            }
            Section {
                ForEach(subs.indices, id: \.self) { i in
                    RuleSubRow(sub: $subs[i])
                }
                .onDelete { offsets in
                    for i in offsets.sorted(by: >) {
                        if let id = subs[i].id {
                            try? container.system.deleteRuleSub(id: id)
                        }
                        subs.remove(at: i)
                    }
                }
            }
        }
        .listTransparentBackground()
        .navigationTitle("规则订阅")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("添加") { showAdd = true }
            }
        }
        .sheet(isPresented: $showAdd) {
            RuleSubAddView { sub in
                try? container.system.saveRuleSub(sub)
                subs = (try? container.system.allRuleSubs()) ?? []
            }
        }
        .task {
            subs = (try? container.system.allRuleSubs()) ?? []
        }
    }
}

/// 规则订阅添加（URL + 类型 + 拉取应用）
struct RuleSubAddView: View {
    @EnvironmentObject private var container: AppContainer
    let onSave: (RuleSub) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var url = ""
    @State private var type = 0
    @State private var fetching = false
    @State private var message: String?
    @AppStorage("rule_sub_add_auto_update") private var autoUpdate = false
    private let typeNames = [
        String(localized: "书源"),
        String(localized: "RSS 源"),
        String(localized: "正文替换"),
        String(localized: "TXT 目录规则"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("订阅") {
                    TextField("订阅名称", text: $name)
                    TextField("规则地址（https://…）", text: $url)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("规则类型", selection: $type) {
                        ForEach(Array(typeNames.enumerated()), id: \.offset) { i, t in
                            Text(t).tag(i)
                        }
                    }
                    Toggle("自动更新", isOn: $autoUpdate)
                }
                Section {
                    Button {
                        fetchAndApply()
                    } label: {
                        HStack {
                            Text("拉取并应用")
                            if fetching { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(fetching || !BookSourceImporter.isImportURL(url))
                }
                if let message {
                    Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("添加订阅")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func fetchAndApply() {
        let urlText = url.trimmingCharacters(in: .whitespacesAndNewlines)
        fetching = true
        message = nil
        Task {
            let result = await container.applyRuleSub(url: urlText, type: Int64(type))
            if let error = result.error {
                message = String(format: NSLocalizedString("拉取失败: %@", comment: ""), error)
            } else {
                // 保存订阅记录（视图层构造；自动更新不写订阅记录，只改内容）
                var sub = RuleSub()
                sub.name = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? urlText : name
                sub.url = urlText
                sub.type = Int64(type)
                sub.customOrder = Int64(Date().timeIntervalSince1970)
                sub.autoUpdate = autoUpdate
                onSave(sub)
                message = String(format: NSLocalizedString("已应用 %lld 条规则", comment: ""), result.applied)
            }
            fetching = false
        }
    }
}

/// 规则订阅单行：名称/地址 + 「自动更新」开关 + 更新间隔（小时）。
/// 开关/间隔变更即写回 `ruleSubs`（saveRuleSub）。
struct RuleSubRow: View {
    @EnvironmentObject private var container: AppContainer
    @Binding var sub: RuleSub

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(sub.name.isEmpty ? sub.url : sub.name).font(.body).lineLimit(1)
            Text(sub.url).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Toggle("自动更新", isOn: $sub.autoUpdate)
                .onChange(of: sub.autoUpdate) { _ in persist() }
            Stepper(value: $sub.updateInterval, in: 0...720) {
                Text(sub.updateInterval > 0 ? String(format: NSLocalizedString("更新间隔：%lld 小时", comment: ""), sub.updateInterval) : String(format: NSLocalizedString("更新间隔：默认（24 小时）", comment: "")))
            }
            .onChange(of: sub.updateInterval) { _ in persist() }
        }
        .padding(.vertical, 2)
    }

    private func persist() {
        try? container.system.saveRuleSub(sub)
    }
}

// MARK: - 代码编辑（等价 Android CodeEditActivity）

/// 书源 JS 代码编辑：选定书源后编辑 jsLib/规则 JSON
struct CodeEditView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var sources: [BookSource] = []
    @State private var selectedURL: String?
    @State private var jsLib = ""
    @State private var ruleContent = ""
    @State private var message: String?

    var body: some View {
        Form {
            Section("书源") {
                Picker("选择书源", selection: $selectedURL) {
                    ForEach(sources, id: \.bookSourceUrl) { source in
                        Text(source.bookSourceName).tag(Optional(source.bookSourceUrl))
                    }
                }
            }
            Section("JS 库（jsLib）") {
                TextEditor(text: $jsLib)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 120)
            }
            Section("正文规则 JSON") {
                TextEditor(text: $ruleContent)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 120)
            }
            Section {
                Button("保存") { save() }
                    .disabled(selectedSource == nil)
            }
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("代码编辑")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            sources = (try? container.sources.allSources()) ?? []
            selectedURL = sources.first?.bookSourceUrl
            load()
        }
        .onChange(of: selectedURL) { _ in load() }
    }

    private var selectedSource: BookSource? {
        sources.first { $0.bookSourceUrl == selectedURL }
    }

    private func load() {
        jsLib = selectedSource?.jsLib ?? ""
        ruleContent = selectedSource?.ruleContent ?? ""
    }

    private func save() {
        guard var source = selectedSource else { return }
        source.jsLib = jsLib.isEmpty ? nil : jsLib
        source.ruleContent = ruleContent.isEmpty ? nil : ruleContent
        try? container.sources.saveSource(source)
        message = String(format: NSLocalizedString("已保存 %@ 的代码", comment: ""), source.bookSourceName)
    }
}
