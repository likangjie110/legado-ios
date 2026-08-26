import SwiftUI
import LegadoCore

/// 书架分组管理（等价 Android GroupManageDialog 的 v1：自定义分组增删改/显隐/拖拽排序）。
/// 内置分组（全部/本地/音频/视频）为查询条件，不在此管理。
struct GroupManageView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var groups: [BookGroup] = []
    @State private var showAdd = false
    @State private var newName = ""
    @State private var renameTarget: BookGroup?
    @State private var renameText = ""

    private static let maxGroups = 62 // Int64 位掩码安全上限（groupId 1–62）

    var body: some View {
        List {
            Section {
                ForEach(groups, id: \.groupId) { group in
                    HStack {
                        Button {
                            renameTarget = group
                            renameText = group.groupName
                        } label: {
                            Text(group.groupName)
                                .foregroundStyle(.primary)
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { group.show },
                            set: { on in toggleShow(group, on: on) }
                        ))
                        .labelsHidden()
                        .accessibilityLabel("显示 \(group.groupName)")
                    }
                }
                .onMove { from, to in move(from, to) }
                .onDelete { offsets in delete(at: offsets) }
            } header: {
                Text("自定义分组（\(groups.count)/\(Self.maxGroups)）")
            } footer: {
                Text("点击分组名可重命名；拖拽排序决定书架 chips 顺序；关闭显示后分组从书架隐藏。")
            }
        }
        .listTransparentBackground()
        .navigationTitle("分组管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                EditButton()
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("添加") { showAdd = true }
                    .disabled(groups.count >= Self.maxGroups)
            }
        }
        .alert("新建分组", isPresented: $showAdd) {
            TextField("分组名", text: $newName)
            Button("取消", role: .cancel) {}
            Button("添加") { add() }
        } message: {
            Text("新分组将出现在书架分组栏，可把书编辑进该分组。")
        }
        .alert("重命名分组", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("分组名", text: $renameText)
            Button("取消", role: .cancel) {}
            Button("保存") { rename() }
        }
        .task {
            for await list in container.sources.flowGroups() {
                groups = list.filter { $0.groupId > 0 }
            }
        }
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let nextId = (groups.map(\.groupId).max() ?? 0) + 1
        guard nextId <= Self.maxGroups else { return }
        var group = BookGroup()
        group.groupId = nextId
        group.groupName = name
        group.order = Int64(groups.count)
        group.show = true
        group.bookSort = -1
        try? container.sources.saveGroup(group)
        newName = ""
    }

    private func rename() {
        guard let target = renameTarget else { return }
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var g = target
        g.groupName = name
        try? container.sources.saveGroup(g)
        renameTarget = nil
    }

    private func toggleShow(_ group: BookGroup, on: Bool) {
        var g = group
        g.show = on
        try? container.sources.saveGroup(g)
    }

    private func move(_ from: IndexSet, _ to: Int) {
        var list = groups
        list.move(fromOffsets: from, toOffset: to)
        for (index, var g) in list.enumerated() {
            g.order = Int64(index)
            try? container.sources.saveGroup(g)
        }
        groups = list
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            let group = groups[index]
            try? container.sources.deleteGroup(group.groupId)
            // 顺带清掉书架书籍中该分组的位掩码（避免残留空位）
            let bit = BookshelfGroup.groupBit(group.groupId)
            if let all = try? container.books.allBooks() {
                for var book in all where (book.group & bit) != 0 {
                    book.group &= ~bit
                    try? container.books.saveBook(book)
                }
            }
        }
    }
}
