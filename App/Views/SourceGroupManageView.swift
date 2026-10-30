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
                Section {
                    Text(message).font(.footnote).foregroundStyle(.secondary).textCase(nil)
                }
            }
        }
        .listTransparentBackground()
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
        guard !name.isEmpty else { return }
        if groups.contains(name) {
            message = String(format: NSLocalizedString("分组“%@”已存在", comment: ""), name)
            return
        }
        newGroup = ""
        message = String(format: NSLocalizedString("已添加分组「%@」（给书源设置该分组名即可归类）", comment: ""), name)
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
