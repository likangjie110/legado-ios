import SwiftUI
import LegadoCore

// MARK: - 替换规则

/// 替换净化规则列表（等价 Android ReplaceRuleActivity）
struct ReplaceRulesView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var rules: [ReplaceRule] = []
    @State private var editing: ReplaceRule?
    @State private var showEditor = false

    var body: some View {
        List {
            Section("替换规则（\(rules.count)）") {
                ForEach(rules, id: \.id) { rule in
                    Button {
                        editing = rule
                        showEditor = true
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.name.isEmpty ? rule.pattern : rule.name)
                                    .font(.body)
                                    .lineLimit(1)
                                Text("\(rule.pattern) → \(rule.replacement)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { rule.isEnabled },
                                set: { on in toggle(rule, enabled: on) }
                            ))
                            .labelsHidden()
                        }
                    }
                }
                .onDelete { offsets in
                    for i in offsets {
                        if let id = rules[i].id {
                            try? container.search.deleteReplaceRule(id: id)
                        }
                    }
                }
            }
        }
        .navigationTitle("替换规则")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("添加") {
                    editing = nil
                    showEditor = true
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            ReplaceRuleEditorView(rule: editing) { saved in
                try? container.search.saveReplaceRule(saved)
            }
        }
        .task {
            for await list in container.search.flowReplaceRules() {
                rules = list
            }
        }
    }

    private func toggle(_ rule: ReplaceRule, enabled: Bool) {
        var r = rule
        r.isEnabled = enabled
        try? container.search.saveReplaceRule(r)
    }
}

/// 替换规则编辑（等价 Android ReplaceEditActivity）
struct ReplaceRuleEditorView: View {
    let rule: ReplaceRule?
    let onSave: (ReplaceRule) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var pattern = ""
    @State private var replacement = ""
    @State private var isEnabled = true
    @State private var isRegex = true
    @State private var scopeTitle = false
    @State private var scopeContent = true

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("规则名称", text: $name)
                    TextField("匹配模式", text: $pattern)
                        .textInputAutocapitalization(.never)
                    TextField("替换为", text: $replacement)
                        .textInputAutocapitalization(.never)
                }
                Section("选项") {
                    Toggle("启用", isOn: $isEnabled)
                    Toggle("正则表达式", isOn: $isRegex)
                    Toggle("作用于标题", isOn: $scopeTitle)
                    Toggle("作用于正文", isOn: $scopeContent)
                }
            }
            .navigationTitle(rule == nil ? "添加规则" : "编辑规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.large])
        .onAppear {
            if let rule {
                name = rule.name
                pattern = rule.pattern
                replacement = rule.replacement
                isEnabled = rule.isEnabled
                isRegex = rule.isRegex
                scopeTitle = rule.scopeTitle
                scopeContent = rule.scopeContent
            }
        }
    }

    private func save() {
        var r = rule ?? ReplaceRule()
        r.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        r.pattern = pattern
        r.replacement = replacement
        r.isEnabled = isEnabled
        r.isRegex = isRegex
        r.scopeTitle = scopeTitle
        r.scopeContent = scopeContent
        onSave(r)
        dismiss()
    }
}

// MARK: - 全部书签

/// 全部书签列表（等价 Android AllBookmarkActivity）
struct BookmarksView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var bookmarks: [Bookmark] = []

    var body: some View {
        List {
            Section("书签（\(bookmarks.count)）") {
                ForEach(bookmarks, id: \.time) { bookmark in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(bookmark.bookName)
                            .font(.body)
                            .lineLimit(1)
                        Text("\(bookmark.chapterName) · \(bookmark.content)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .onDelete { offsets in
                    for i in offsets {
                        try? container.bookmarks.deleteBookmark(time: bookmarks[i].time)
                    }
                }
            }
        }
        .navigationTitle("全部书签")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            for await list in container.bookmarks.flowAllBookmarks() {
                bookmarks = list
            }
        }
    }
}

// MARK: - 阅读记录

/// 最近阅读记录（等价 Android ReadRecordActivity）
struct ReadRecordView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var records: [ReadRecord] = []

    var body: some View {
        List {
            Section("阅读记录（\(records.count)）") {
                ForEach(records, id: \.bookName) { record in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(record.bookName).font(.body).lineLimit(1)
                        Text("累计 \(secondsText(record.readTime)) · 最近 \(timeText(record.lastRead))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("阅读记录")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            for await list in container.system.flowReadRecords() {
                records = list
            }
        }
    }

    private func secondsText(_ s: Int64) -> String {
        let minutes = Int(s) / 60
        if minutes < 60 { return "\(minutes) 分钟" }
        return "\(minutes / 60) 小时 \(minutes % 60) 分钟"
    }

    private func timeText(_ millis: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000)
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - 缓存管理

/// 缓存与 Cookie 管理（等价 Android CacheActivity）
struct CacheSettingsView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var message: String?
    @State private var cookies: [(url: String, cookie: String)] = []
    @State private var showCookies = false

    var body: some View {
        List {
            Section("章节缓存") {
                Button("清除过期缓存") {
                    let count = (try? container.cache.cleanupExpired()) ?? 0
                    message = "已清除 \(count) 条过期缓存"
                }
                Button("查看 Cookie") { showCookies.toggle() }
            }
            if showCookies {
                Section("Cookie（\(cookies.count)）") {
                    ForEach(cookies, id: \.url) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.url).font(.caption).lineLimit(1)
                            Text(item.cookie).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .swipeActions {
                            Button("删除", role: .destructive) {
                                try? container.cache.deleteCookie(url: item.url)
                                loadCookies()
                            }
                        }
                    }
                }
            }
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("缓存管理")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: loadCookies)
    }

    private func loadCookies() {
        cookies = (try? container.cache.allCookies()) ?? []
    }
}
