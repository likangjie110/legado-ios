import SwiftUI
import LegadoCore

// MARK: - RSS 源编辑（等价 Android RssSourceEditActivity）

/// RSS 源编辑器：关键规则字段
struct RssSourceEditView: View {
    let source: RssSource?
    let onSave: (RssSource) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var url = ""
    @State private var group = ""
    @State private var enabled = true
    @State private var ruleArticles = ""
    @State private var ruleTitle = ""
    @State private var ruleLink = ""
    @State private var ruleContent = ""
    @State private var ruleNextPage = ""
    @State private var searchUrl = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("源名称", text: $name)
                    TextField("源地址", text: $url)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("分组（可选）", text: $group)
                    Toggle("启用", isOn: $enabled)
                }
                Section("规则") {
                    ruleEditor(String(localized: "文章列表规则"), $ruleArticles)
                    ruleEditor(String(localized: "标题规则"), $ruleTitle)
                    ruleEditor(String(localized: "链接规则"), $ruleLink)
                    ruleEditor(String(localized: "正文规则"), $ruleContent)
                    ruleEditor(String(localized: "下一页规则"), $ruleNextPage)
                }
                Section {
                    TextField("搜索 URL（可选）", text: $searchUrl)
                        .textInputAutocapitalization(.never)
                }
            }
            .navigationTitle(source == nil ? String(localized: "添加 RSS 源") : String(localized: "编辑 RSS 源"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.large])
        .onAppear {
            guard let source else { return }
            name = source.sourceName
            url = source.sourceUrl
            group = source.sourceGroup ?? ""
            enabled = source.enabled
            ruleArticles = source.ruleArticles ?? ""
            ruleTitle = source.ruleTitle ?? ""
            ruleLink = source.ruleLink ?? ""
            ruleContent = source.ruleContent ?? ""
            ruleNextPage = source.ruleNextPage ?? ""
            searchUrl = source.searchUrl ?? ""
        }
    }

    private func ruleEditor(_ title: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextEditor(text: text)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 48)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
        }
    }

    private func save() {
        var s = source ?? RssSource()
        s.sourceName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        s.sourceUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
        s.sourceGroup = group.isEmpty ? nil : group
        s.enabled = enabled
        s.ruleArticles = emptyToNil(ruleArticles)
        s.ruleTitle = emptyToNil(ruleTitle)
        s.ruleLink = emptyToNil(ruleLink)
        s.ruleContent = emptyToNil(ruleContent)
        s.ruleNextPage = emptyToNil(ruleNextPage)
        s.searchUrl = emptyToNil(searchUrl)
        onSave(s)
        dismiss()
    }

    private func emptyToNil(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

// MARK: - RSS 源调试（等价 Android RssSourceDebugActivity）

/// RSS 规则调试：内容 + 规则 → 结果
struct RssSourceDebugView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var sources: [RssSource] = []
    @State private var selectedURL: String?
    @State private var content = ""
    @State private var rule = ""
    @State private var result = ""
    @State private var running = false

    var body: some View {
        Form {
            Section("RSS 源") {
                Picker("选择源", selection: $selectedURL) {
                    ForEach(sources, id: \.sourceUrl) { source in
                        Text(source.sourceName.isEmpty ? source.sourceUrl : source.sourceName)
                            .tag(Optional(source.sourceUrl))
                    }
                }
            }
            Section("输入") {
                TextEditor(text: $content)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 100)
                TextField("规则（如 $.title 或正则）", text: $rule)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section {
                Button {
                    run()
                } label: {
                    HStack {
                        Text("执行规则")
                        if running { Spacer(); ProgressView() }
                    }
                }
                .disabled(running || rule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Section("结果") {
                Text(result.isEmpty ? String(localized: "（空）") : result)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
            }
        }
        .navigationTitle("RSS 源调试")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            sources = (try? container.rss.allRssSources()) ?? []
            selectedURL = sources.first?.sourceUrl
        }
    }

    private func run() {
        guard let url = selectedURL, let source = sources.first(where: { $0.sourceUrl == url }) else { return }
        running = true
        result = ""
        Task {
            let bridge = DefaultJavaSourceBridge(key: source.sourceUrl, client: container.httpClient)
            let engine = LegadoScriptEngine(bridge: bridge)
            let analyzeRule = AnalyzeRule(variables: [:], source: bridge, engine: engine)
            analyzeRule.setContent(content.isEmpty ? "<html><body>\(String(localized: "测试"))</body></html>" : content,
                                   baseUrl: source.sourceUrl)
            let value = analyzeRule.getString(rule)
            await MainActor.run {
                result = value
                running = false
            }
        }
    }
}
