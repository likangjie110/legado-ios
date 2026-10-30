import SwiftUI
import LegadoCore

// MARK: - TXT 目录规则

/// TXT 目录解析规则管理（等价 Android TxtTocRuleActivity）
struct TxtTocRulesView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var rules: [TxtTocRule] = []
    @State private var editing: TxtTocRule?
    @State private var showEditor = false

    var body: some View {
        List {
            Section("TXT 目录规则（\(rules.count)）") {
                ForEach(rules, id: \.id) { rule in
                    Button {
                        editing = rule
                        showEditor = true
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.name.isEmpty ? rule.rule : rule.name)
                                    .font(.body)
                                    .lineLimit(1)
                                Text(rule.rule)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { rule.enable },
                                set: { on in toggle(rule, enabled: on) }
                            ))
                            .labelsHidden()
                        }
                    }
                }
                .onDelete { offsets in
                    for i in offsets {
                        try? container.system.deleteTxtTocRule(id: rules[i].id)
                    }
                }
            }
        }
        .listTransparentBackground()
        .navigationTitle("TXT 目录规则")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("导入默认") {
                    importDefaults()
                }
                .accessibilityLabel("导入默认规则")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("添加") {
                    editing = nil
                    showEditor = true
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            TxtTocRuleEditorView(rule: editing) { saved in
                try? container.system.saveTxtTocRule(saved)
                rules = (try? container.system.allTxtTocRules()) ?? []
            }
        }
        .task {
            rules = (try? container.system.allTxtTocRules()) ?? []
        }
    }

    private func toggle(_ rule: TxtTocRule, enabled: Bool) {
        var r = rule
        r.enable = enabled
        try? container.system.saveTxtTocRule(r)
    }

    /// 一键导入内置默认 TXT 目录规则（按名称去重）
    private func importDefaults() {
        do {
            let added = try DefaultData.importTxtTocDefaultRules(into: container.system)
            rules = (try? container.system.allTxtTocRules()) ?? []
            Haptics.success()
            // 无 toast 机制则静默；导入结果体现在列表条数
            _ = added
        } catch {
            // 静默失败，不打断
        }
    }
}

/// TXT 目录规则编辑
struct TxtTocRuleEditorView: View {
    let rule: TxtTocRule?
    let onSave: (TxtTocRule) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var regex = ""
    @State private var replacement = ""
    @State private var example = ""
    @State private var enable = true

    var body: some View {
        NavigationStack {
            Form {
                Section("规则") {
                    TextField("规则名称", text: $name)
                    TextField("正则表达式", text: $regex)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("替换为", text: $replacement)
                        .textInputAutocapitalization(.never)
                }
                Section {
                    TextField("示例（可选）", text: $example)
                    Toggle("启用", isOn: $enable)
                }
            }
            .navigationTitle(rule == nil ? String(localized: "添加规则") : String(localized: "编辑规则"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(regex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            if let rule {
                name = rule.name
                regex = rule.rule
                replacement = rule.replacement
                example = rule.example ?? ""
                enable = rule.enable
            }
        }
    }

    private func save() {
        var r = rule ?? TxtTocRule()
        r.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        r.rule = regex
        r.replacement = replacement
        r.example = example.isEmpty ? nil : example
        r.enable = enable
        if r.id == 0 {
            r.id = Int64(Date().timeIntervalSince1970 * 1000)
        }
        onSave(r)
        dismiss()
    }
}

// MARK: - 词典规则

/// 词典规则管理（等价 Android DictRuleActivity）
struct DictRulesView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var rules: [DictRule] = []
    @State private var editing: DictRule?
    @State private var showEditor = false

    var body: some View {
        List {
            Section("词典规则（\(rules.count)）") {
                ForEach(rules, id: \.name) { rule in
                    Button {
                        editing = rule
                        showEditor = true
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.name).font(.body).lineLimit(1)
                                Text(rule.urlRule).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { rule.enabled },
                                set: { on in toggle(rule, enabled: on) }
                            ))
                            .labelsHidden()
                        }
                    }
                }
                .onDelete { offsets in
                    for i in offsets {
                        try? container.system.deleteDictRule(name: rules[i].name)
                    }
                }
            }
        }
        .listTransparentBackground()
        .navigationTitle("词典规则")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("导入默认") {
                    importDefaults()
                }
                .accessibilityLabel("导入默认词典")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("添加") {
                    editing = nil
                    showEditor = true
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            DictRuleEditorView(rule: editing) { saved in
                try? container.system.saveDictRule(saved)
                rules = (try? container.system.allDictRules()) ?? []
            }
        }
        .task {
            rules = (try? container.system.allDictRules()) ?? []
        }
    }

    private func toggle(_ rule: DictRule, enabled: Bool) {
        var r = rule
        r.enabled = enabled
        try? container.system.saveDictRule(r)
    }

    /// 一键导入内置默认词典规则（按名称去重；用户点击「导入默认」即显式接受 best-effort 默认源）
    private func importDefaults() {
        do {
            let added = try DefaultData.importDefaultDictRules(into: container.system)
            rules = (try? container.system.allDictRules()) ?? []
            Haptics.success()
            _ = added
        } catch {
            // 静默失败，不打断
        }
    }
}

/// 词典规则编辑
struct DictRuleEditorView: View {
    let rule: DictRule?
    let onSave: (DictRule) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var urlRule = ""
    @State private var showRule = ""
    @State private var enabled = true

    var body: some View {
        NavigationStack {
            Form {
                Section("规则") {
                    TextField("规则名称", text: $name)
                    TextField("查询 URL 规则", text: $urlRule)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("展示规则", text: $showRule)
                        .textInputAutocapitalization(.never)
                }
                Section {
                    Toggle("启用", isOn: $enabled)
                }
            }
            .navigationTitle(rule == nil ? String(localized: "添加规则") : String(localized: "编辑规则"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  || urlRule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            if let rule {
                name = rule.name
                urlRule = rule.urlRule
                showRule = rule.showRule
                enabled = rule.enabled
            }
        }
    }

    private func save() {
        var r = rule ?? DictRule()
        r.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        r.urlRule = urlRule
        r.showRule = showRule
        r.enabled = enabled
        onSave(r)
        dismiss()
    }
}
