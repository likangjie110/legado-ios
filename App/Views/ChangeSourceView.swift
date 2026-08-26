import SwiftUI
import LegadoCore

/// 阅读中换源：按书名搜索，筛选同名（优先同作者）候选，选中后回写书架并刷新目录。
/// 对齐 Android `ChangeBookSourceDialog` 的 v1 子集（手动搜索换源，无自动换源）。
struct ChangeSourceView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.dismiss) private var dismiss

    let book: Book
    /// 选中新源后回调（已写入数据库）
    var onChanged: (Book) -> Void

    @State private var keyword: String = ""
    @State private var results: [SearchBook] = []
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var applyingUrl: String?
    @AppStorage("search_concurrency") private var searchConcurrency = 6

    var body: some View {
        NavigationStack {
            List {
                if loading {
                    Section {
                        HStack {
                            ProgressView()
                            Text("正在搜索可用书源…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                Section {
                    if filtered.isEmpty && !loading {
                        Text("暂无匹配结果，可修改关键词重试")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filtered, id: \.bookUrl) { item in
                            Button {
                                apply(item)
                            } label: {
                                HStack(alignment: .top, spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.originName.isEmpty ? item.origin : item.originName)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                        Text(item.name + " · " + (item.author.isEmpty ? String(localized: "未知作者") : item.author))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        if let latest = item.latestChapterTitle, !latest.isEmpty {
                                            Text(latest)
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    if item.origin == book.origin && item.bookUrl == book.bookUrl {
                                        Text("当前")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    } else if applyingUrl == item.bookUrl {
                                        ProgressView()
                                    } else {
                                        Image(systemName: "arrow.triangle.2.circlepath")
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                            .disabled(applyingUrl != nil || (item.origin == book.origin && item.bookUrl == book.bookUrl))
                        }
                    }
                } header: {
                    Text("候选源（\(filtered.count)）")
                } footer: {
                    Text("优先展示同名同作者；选择后会替换当前书籍的书源与地址并重新加载目录。")
                        .font(.caption2)
                }
            }
            .navigationTitle("换源")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $keyword, prompt: "书名关键词")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("搜索") { Task { await search() } }
                        .disabled(loading || keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .task {
                if keyword.isEmpty { keyword = book.name }
                await search()
            }
        }
    }

    /// 同名同作者最前 → 同名 → 名称互相包含；bookUrl 去重
    private var filtered: [SearchBook] {
        let name = book.name
        let author = book.author
        func sameAuthor(_ a: String) -> Bool {
            author.isEmpty || a.isEmpty || a == author
        }
        let sameNameAuthor = results.filter { $0.name == name && sameAuthor($0.author) }
        let sameNameOnly = results.filter { $0.name == name && !sameAuthor($0.author) }
        let rest = results.filter { $0.name != name && ($0.name.contains(name) || name.contains($0.name)) }
        var seen = Set<String>()
        var out: [SearchBook] = []
        for item in sameNameAuthor + sameNameOnly + rest {
            if seen.insert(item.bookUrl).inserted { out.append(item) }
        }
        return out
    }

    private func search() async {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        loading = true
        errorMessage = nil
        results = []
        let enabled = (try? container.sources.allEnabledSources()) ?? []
        guard !enabled.isEmpty else {
            errorMessage = String(localized: "没有可用书源")
            loading = false
            return
        }
        let concurrency = max(1, min(searchConcurrency, 12))
        let context = container.webBookContext()
        var seen = Set<String>()
        let stream = await WebBookSearch.searchStream(
            sources: enabled, key: key, concurrency: concurrency, context: context)
        for await r in stream {
            for book in r.books where seen.insert(book.bookUrl).inserted {
                results.append(book)
            }
        }
        if results.isEmpty {
            errorMessage = String(localized: "未找到相关书籍")
        }
        loading = false
    }

    private func apply(_ item: SearchBook) {
        applyingUrl = item.bookUrl
        // 删除旧章节缓存后换 URL/源
        let oldUrl = book.bookUrl
        var next = book
        next.bookUrl = item.bookUrl
        next.origin = item.origin
        next.originName = item.originName
        next.name = item.name.isEmpty ? next.name : item.name
        next.author = item.author.isEmpty ? next.author : item.author
        next.coverUrl = item.coverUrl ?? next.coverUrl
        next.intro = item.intro ?? next.intro
        next.kind = item.kind ?? next.kind
        next.latestChapterTitle = item.latestChapterTitle ?? next.latestChapterTitle
        next.tocUrl = item.tocUrl.isEmpty ? item.bookUrl : item.tocUrl
        next.durChapterIndex = 0
        next.durChapterPos = 0
        next.durChapterTitle = nil
        next.totalChapterNum = 0

        do {
            if oldUrl != next.bookUrl {
                try? container.books.deleteChapters(bookUrl: oldUrl)
                // 主键变更：先删旧书再存新书（清掉旧书本地自定义封面，避免孤儿文件）
                CustomCoverStore.deleteCover(for: oldUrl)
                try? container.books.deleteBook(oldUrl)
            }
            try container.books.saveBook(next)
            Haptics.success()
            onChanged(next)
            dismiss()
        } catch {
            errorMessage = String(localized: "换源失败：\(error.localizedDescription)")
            applyingUrl = nil
        }
    }
}
