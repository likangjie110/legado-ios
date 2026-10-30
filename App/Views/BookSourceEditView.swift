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
    @State private var sourceType = 0
    @State private var searchUrl = ""
    @State private var ruleSearch = ""
    @State private var ruleBookInfo = ""
    @State private var coverRule = ""
    @State private var ruleToc = ""
    @State private var ruleContent = ""
    @State private var ruleExplore = ""
    @State private var exploreUrl = ""
    @State private var jsLib = ""
    @State private var header = ""
    // P1-2：登录 / 高级字段
    @State private var loginUrl = ""
    @State private var loginCheckJs = ""
    @State private var enabledCookieJar = false
    @State private var bookUrlPattern = ""
    @State private var coverDecodeJs = ""
    @State private var eventListener = false
    @State private var customButton = false
    @State private var comment = ""
    @State private var variableComment = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("书源名称", text: $name)
                    TextField("书源地址", text: $url)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("分组（可选）", text: $group)
                    TextField("备注（可选）", text: $comment)
                    Picker("书源类型", selection: $sourceType) {
                        Text("文本").tag(0)
                        Text("音频").tag(1)
                        Text("图片").tag(2)
                        Text("文件").tag(3)
                        Text("视频").tag(4)
                    }
                    Toggle("启用", isOn: $enabled)
                    Toggle("启用发现", isOn: $enabledExplore)
                }
                Section("搜索") {
                    TextField("搜索 URL", text: $searchUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    ruleEditor(title: String(localized: "搜索规则"), text: $ruleSearch)
                }
                Section("详情 / 目录 / 正文") {
                    ruleEditor(title: String(localized: "详情规则"), text: $ruleBookInfo)
                    ruleEditor(title: String(localized: "封面规则（coverRule）"), text: $coverRule)
                    ruleEditor(title: String(localized: "目录规则"), text: $ruleToc)
                    ruleEditor(title: String(localized: "正文规则"), text: $ruleContent)
                }
                Section("发现 / 高级") {
                    TextField("发现 URL", text: $exploreUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    ruleEditor(title: String(localized: "发现规则"), text: $ruleExplore)
                    TextField("JS 库（可选）", text: $jsLib)
                        .textInputAutocapitalization(.never)
                    TextField("请求头（可选）", text: $header)
                        .textInputAutocapitalization(.never)
                }
                Section("登录") {
                    TextField("登录地址（loginUrl）", text: $loginUrl)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    ruleEditor(title: String(localized: "登录校验 JS（loginCheckJs）"), text: $loginCheckJs)
                    Toggle("Cookie Jar（登录后自动携带 Cookie）", isOn: $enabledCookieJar)
                }
                Section("高级") {
                    TextField("书源 URL 匹配（bookUrlPattern）", text: $bookUrlPattern)
                        .textInputAutocapitalization(.never)
                    TextField("封面解码 JS（coverDecodeJs）", text: $coverDecodeJs)
                        .textInputAutocapitalization(.never)
                    Toggle("事件监听（eventListener）", isOn: $eventListener)
                    Toggle("自定义按钮（customButton）", isOn: $customButton)
                    TextField("变量注释（variableComment）", text: $variableComment)
                }
            }
            .navigationTitle(source == nil ? String(localized: "添加书源") : String(localized: "编辑书源"))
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
        sourceType = Int(source.bookSourceType)
        searchUrl = source.searchUrl ?? ""
        ruleSearch = source.ruleSearch ?? ""
        ruleBookInfo = source.ruleBookInfo ?? ""
        coverRule = source.coverRule ?? ""
        ruleToc = source.ruleToc ?? ""
        ruleContent = source.ruleContent ?? ""
        ruleExplore = source.ruleExplore ?? ""
        exploreUrl = source.exploreUrl ?? ""
        jsLib = source.jsLib ?? ""
        header = source.header ?? ""
        loginUrl = source.loginUrl ?? ""
        loginCheckJs = source.loginCheckJs ?? ""
        enabledCookieJar = source.enabledCookieJar ?? false
        bookUrlPattern = source.bookUrlPattern ?? ""
        coverDecodeJs = source.coverDecodeJs ?? ""
        eventListener = source.eventListener
        customButton = source.customButton
        comment = source.bookSourceComment ?? ""
        variableComment = source.variableComment ?? ""
    }

    private func save() {
        var s = source ?? BookSource()
        s.bookSourceName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        s.bookSourceUrl = url.trimmingCharacters(in: .whitespacesAndNewlines)
        s.bookSourceGroup = group.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : group
        s.enabled = enabled
        s.enabledExplore = enabledExplore
        s.bookSourceType = Int64(sourceType)
        s.searchUrl = emptyToNil(searchUrl)
        s.ruleSearch = emptyToNil(ruleSearch)
        s.ruleBookInfo = emptyToNil(ruleBookInfo)
        s.coverRule = emptyToNil(coverRule)
        s.ruleToc = emptyToNil(ruleToc)
        s.ruleContent = emptyToNil(ruleContent)
        s.ruleExplore = emptyToNil(ruleExplore)
        s.exploreUrl = emptyToNil(exploreUrl)
        s.jsLib = emptyToNil(jsLib)
        s.header = emptyToNil(header)
        s.loginUrl = emptyToNil(loginUrl)
        s.loginCheckJs = emptyToNil(loginCheckJs)
        s.enabledCookieJar = enabledCookieJar
        s.bookUrlPattern = emptyToNil(bookUrlPattern)
        s.coverDecodeJs = emptyToNil(coverDecodeJs)
        s.eventListener = eventListener
        s.customButton = customButton
        s.bookSourceComment = emptyToNil(comment)
        s.variableComment = emptyToNil(variableComment)
        onSave(s)
        dismiss()
    }

    private func emptyToNil(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}
