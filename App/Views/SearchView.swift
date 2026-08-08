import SwiftUI
import LegadoCore

/// 书源搜索页（P2 接线）：搜索 → 结果列表 → 详情/加入书架/打开
struct SearchView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var keyword = ""
    @State private var results: [SearchBook] = []
    @State private var keywords: [SearchKeyword] = []
    @State private var searching = false
    @State private var errorMessage: String?
    @State private var noticeMessage: String?
    @AppStorage("search_concurrency") private var searchConcurrency = 6

    var body: some View {
        NavigationStack {
            List {
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
                if keyword.isEmpty && !keywords.isEmpty {
                    Section("搜索历史") {
                        ForEach(keywords, id: \.word) { kw in
                            Button {
                                keyword = kw.word
                                search()
                            } label: {
                                HStack {
                                    Text(kw.word)
                                    Spacer()
                                    Image(systemName: "clock.arrow.circlepath")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete { offsets in
                            for i in offsets {
                                try? container.search.deleteKeyword(keywords[i].word)
                            }
                        }
                    }
                }
                Section("搜索结果（\(results.count)）") {
                    ForEach(results, id: \.bookUrl) { item in
                        NavigationLink {
                            BookDetailView(item: item)
                        } label: {
                            SearchResultRow(item: item) {
                                addToShelf(item)
                            }
                        }
                    }
                }
                if let noticeMessage {
                    Section {
                        Text(noticeMessage)
                            .foregroundStyle(.secondary)
                            .font(.footnote)
                    }
                }
            }
            .overlay {
                if searching {
                    ProgressView("搜索中…")
                } else if results.isEmpty && !keyword.isEmpty {
                    PlaceholderView(title: "无结果", systemImage: "magnifyingglass", message: "换个关键词试试")
                }
            }
            .navigationTitle("搜索")
            .searchable(text: $keyword, prompt: "输入书名/作者")
            .onSubmit(of: .search) { search() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        FullTextSearchView()
                    } label: {
                        Image(systemName: "doc.text.magnifyingglass")
                    }
                    .accessibilityLabel("全文搜索")
                }
            }
            .navigationDestination(for: Book.self) { book in
                ReaderDestinationView(book: book)
            }
            .task {
                for await list in container.search.flowKeywords() {
                    keywords = list
                }
            }
        }
    }

    private func search() {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        Task {
            searching = true
            errorMessage = nil
            noticeMessage = nil
            do {
                let enabled = try container.sources.allEnabledSources()
                guard !enabled.isEmpty else {
                    errorMessage = "没有可用书源（请先导入书源）"
                    return
                }
                // 记录搜索历史
                let now = Int64(Date().timeIntervalSince1970 * 1000)
                try? container.search.saveKeyword(SearchKeyword(word: key, usage: 1, lastUseTime: now))
                // 多书源并发搜索：单源失败（TLS/证书/403/超时）不中断整体
                let summary = await WebBookSearch.searchAll(
                    sources: enabled, key: key,
                    concurrency: max(1, min(searchConcurrency, 12)),
                    context: container.webBookContext()
                )
                results = summary.results
                if results.isEmpty {
                    errorMessage = summary.failures.isEmpty
                        ? "无结果"
                        : "搜索失败：\(summary.failures[0].error ?? "网络错误")"
                            + (summary.failures.count > 1 ? "（共 \(summary.failures.count) 个书源失败）" : "")
                } else if !summary.failures.isEmpty {
                    noticeMessage = "\(summary.failures.count)/\(summary.totalSourceCount) 个书源失败，已跳过"
                }
            } catch {
                errorMessage = "搜索失败: \(error.localizedDescription)"
            }
            searching = false
        }
    }

    /// 加入书架
    private func addToShelf(_ item: SearchBook) {
        var book = Book()
        book.bookUrl = item.bookUrl
        book.name = item.name
        book.author = item.author
        book.kind = item.kind
        book.coverUrl = item.coverUrl
        book.intro = item.intro
        book.wordCount = item.wordCount
        book.latestChapterTitle = item.latestChapterTitle
        book.origin = item.origin
        book.originName = item.originName
        book.type = item.type
        book.tocUrl = item.tocUrl.isEmpty ? item.bookUrl : item.tocUrl
        try? container.books.saveBook(book)
    }
}

/// 搜索结果行
private struct SearchResultRow: View {
    let item: SearchBook
    let onAdd: () -> Void
    @State private var added = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BookCoverView(name: item.name, coverUrl: item.coverUrl)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(item.author.isEmpty ? "未知作者" : item.author)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let last = item.latestChapterTitle, !last.isEmpty {
                    Text(last)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button(added ? "已加入" : "加入书架") {
                added = true
                Haptics.success()
                onAdd()
            }
            .buttonStyle(.bordered)
            .font(.caption)
            .disabled(added)
        }
        .padding(.vertical, 2)
    }
}
