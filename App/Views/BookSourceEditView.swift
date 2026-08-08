import SwiftUI
import LegadoCore

/// 书源编辑器（等价 Android BookSourceEditActivity，v1 覆盖关键字段）
struct BookSourceEditView: View {
    let source: BookSource?
    let onSave: (BookSource) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var url = ""
    @State private var group = ""
    @State private var enabled = true
    @State private var enabledExplore = true
    @State private var searchUrl = ""
    @State private var ruleSearch = ""
    @State private var ruleBookInfo = ""
    @State private var ruleToc = ""
    @State private var ruleContent = ""
    @State private var ruleExplore = ""
    @State private var exploreUrl = ""
    @State private var jsLib = ""
    @State private var header = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("书源名称", text: $name)
                    TextField("书源地址", text: $url)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("分组（可选）", text: $group)
                    Toggle("启用", isOn: $enabled)
                    Toggle("启用发现", isOn: $enabledExplore)
                }
                Section("搜索") {
                    TextField("搜索 URL", text: $searchUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    ruleEditor(title: "搜索规则", text: $ruleSearch)
                }
                Section("详情 / 目录 / 正文") {
                    ruleEditor(title: "详情规则", text: $ruleBookInfo)
                    ruleEditor(title: "目录规则", text: $ruleToc)
                    ruleEditor(title: "正文规则", text: $ruleContent)
                }
                Section("发现 / 高级") {
                    TextField("发现 URL", text: $exploreUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    ruleEditor(title: "发现规则", text: $ruleExplore)
                    TextField("JS 库（可选）", text: $jsLib)
                        .textInputAutocapitalization(.never)
                    TextField("请求头（可选）", text: $header)
                        .textInputAutocapitalization(.never)
                }
            }
            .navigationTitle(source == nil ? "添加书源" : "编辑书源")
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
        .onAppear(perform: load)
    }

    private func ruleEditor(title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextEditor(text: text)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 60)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
        }
    }

    private func load() {
        guard let source else { return }
        name = source.bookSourceName
        url = source.bookSourceUrl
        group = source.bookSourceGroup ?? ""
        enabled = source.enabled
        enabledExplore = source.enabledExplore
        searchUrl = source.searchUrl ?? ""
        ruleSearch = source.ruleSearch ?? ""
        ruleBookInfo = source.ruleBookInfo ?? ""
        ruleToc = source.ruleToc ?? ""
        ruleContent = source.ruleContent ?? ""
        ruleExplore = source.ruleExplore ?? ""
        exploreUrl = source.exploreUrl ?? ""
        jsLib = source.jsLib ?? ""
        header = source.header ?? ""
    }

    private func save() {
        var s = source ?? BookSource()
        s.bookSourceName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        s.bookSourceUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
        s.bookSourceGroup = group.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : group
        s.enabled = enabled
        s.enabledExplore = enabledExplore
        s.searchUrl = emptyToNil(searchUrl)
        s.ruleSearch = emptyToNil(ruleSearch)
        s.ruleBookInfo = emptyToNil(ruleBookInfo)
        s.ruleToc = emptyToNil(ruleToc)
        s.ruleContent = emptyToNil(ruleContent)
        s.ruleExplore = emptyToNil(ruleExplore)
        s.exploreUrl = emptyToNil(exploreUrl)
        s.jsLib = emptyToNil(jsLib)
        s.header = emptyToNil(header)
        onSave(s)
        dismiss()
    }

    private func emptyToNil(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
