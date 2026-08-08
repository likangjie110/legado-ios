import SwiftUI
import LegadoCore

/// 书源搜索页（P2 接线）：搜索 → 结果列表 → 详情/加入书架/打开
/// P0-A：异步递增加载——每源完成立即追加结果，慢源不阻塞展示
struct SearchView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var keyword = ""
    @State private var results: [SearchBook] = []
    @State private var keywords: [SearchKeyword] = []
    @State private var searching = false
    @State private var errorMessage: String?
    @State private var noticeMessage: String?
    /// 搜索进度（增量）：已完成源数 / 参与源总数
    @State private var completedSources = 0
    @State private var totalSources = 0
    /// 当前搜索任务（支持取消）
    @State private var searchTask: Task<Void, Never>?
    /// P1-B：本次搜索失败的书源名（支持单源重试）与参与源（重试查找用）
    @State private var failedSourceNames: [String] = []
    @State private var searchSources: [BookSource] = []
    @AppStorage("search_concurrency") private var searchConcurrency = 6

    var body: some View {
        NavigationStack {
            List {
                if searching {
                    Section {
                        VStack(spacing: 8) {
                            ProgressView(value: Double(completedSources),
                                         total: Double(max(totalSources, 1)))
                            Text("已完成 \(completedSources)/\(totalSources) 个书源 · 已找到 \(results.count) 本")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("取消搜索") { cancelSearch() }
                                .font(.footnote)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    }
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
                if keyword.isEmpty && !keywords.isEmpty {
                    Section {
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
                    } header: {
                        HStack {
                            Text("搜索历史")
                            Spacer()
                            Button("清空") {
                                for kw in keywords {
                                    try? container.search.deleteKeyword(kw.word)
                                }
                            }
                            .font(.footnote)
                        }
                    }
                }
                Section("搜索结果（\(results.count)）") {
                    // P1-C：按类型分流——漫画（type==2）走网格封面流，文字书保持列表
                    let comics = results.filter { $0.type == 2 }
                    let textBooks = results.filter { $0.type != 2 }
                    if !textBooks.isEmpty {
                        ForEach(textBooks, id: \.bookUrl) { item in
                            NavigationLink {
                                BookDetailView(item: item)
                            } label: {
                                SearchResultRow(item: item) {
                                    addToShelf(item)
                                }
                            }
                        }
                    }
                    if !comics.isEmpty {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                                            GridItem(.flexible(), spacing: 12),
                                            GridItem(.flexible())], spacing: 12) {
                            ForEach(comics, id: \.bookUrl) { item in
                                NavigationLink {
                                    BookDetailView(item: item)
                                } label: {
                                    ComicGridCell(item: item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                if let noticeMessage {
                    Section {
                        Text(noticeMessage)
                            .foregroundStyle(.secondary)
                            .font(.footnote)
                    }
                }
                // P1-B：失败源明细 + 单源重试（非搜索进行中时展示）
                if !failedSourceNames.isEmpty && !searching {
                    Section("失败的书源（\(failedSourceNames.count)）") {
                        ForEach(failedSourceNames, id: \.self) { name in
                            HStack {
                                Text(name)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("重试") { retrySource(name) }
                                    .font(.caption)
                            }
                        }
                    }
                }
            }
            .overlay {
                // 搜索中进度在 Section 展示；无结果占位仅出现在非搜索、无错误时
                if !searching && results.isEmpty && !keyword.isEmpty && errorMessage == nil {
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
        // 取消上一次未完成的搜索
        searchTask?.cancel()
        searchTask = nil
        searching = true
        errorMessage = nil
        noticeMessage = nil
        results = []
        completedSources = 0
        totalSources = 0
        failedSourceNames = []

        let enabled = (try? container.sources.allEnabledSources()) ?? []
        guard !enabled.isEmpty else {
            errorMessage = "没有可用书源（请先导入书源）"
            searching = false
            return
        }
        // 记录搜索历史
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        try? container.search.saveKeyword(SearchKeyword(word: key, usage: 1, lastUseTime: now))

        // P0-A：异步递增——每源完成即追加结果，慢源不阻塞展示
        totalSources = enabled.count
        searchSources = enabled
        let concurrency = max(1, min(searchConcurrency, 12))
        let context = container.webBookContext()
        searchTask = Task {
            var seen = Set<String>()
            var failCount = 0
            let stream = await WebBookSearch.searchStream(
                sources: enabled, key: key,
                concurrency: concurrency,
                context: context
            )
            for await r in stream {
                if Task.isCancelled { break }
                for book in r.books where seen.insert(book.bookUrl).inserted {
                    results.append(book)
                }
                if r.error != nil {
                    failCount += 1
                    failedSourceNames.append(r.sourceName) // P1-B：记录失败源供单源重试
                }
                completedSources += 1
            }
            // 收尾（含取消后的状态归位）
            if Task.isCancelled {
                noticeMessage = "搜索已取消"
            } else if results.isEmpty {
                errorMessage = failCount == 0
                    ? "无结果"
                    : "搜索失败：\(failCount)/\(totalSources) 个书源失败"
            } else if failCount > 0 {
                noticeMessage = "\(failCount)/\(totalSources) 个书源失败，已跳过"
            }
            searching = false
        }
    }

    /// 取消进行中的搜索（取消 Task → AsyncStream 迭代器返回 nil → 收尾置位）
    private func cancelSearch() {
        searchTask?.cancel()
        searchTask = nil
    }

    /// P1-B：单个失败书源重试——重新搜索该源并追加结果
    private func retrySource(_ name: String) {
        guard let source = searchSources.first(where: { $0.bookSourceName == name }) else { return }
        failedSourceNames.removeAll { $0 == name }
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        let context = container.webBookContext()
        Task {
            var seen = Set(results.map(\.bookUrl))
            let stream = await WebBookSearch.searchStream(
                sources: [source], key: key, concurrency: 1, context: context)
            for await r in stream {
                if Task.isCancelled { break }
                for book in r.books where seen.insert(book.bookUrl).inserted {
                    results.append(book)
                }
                if r.error != nil {
                    failedSourceNames.append(r.sourceName)
                }
            }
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
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.headline)
                        .lineLimit(1)
                    if !item.originName.isEmpty {
                        Text(item.originName)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                Text(item.author.isEmpty ? "未知作者" : item.author)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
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

/// 漫画搜索结果网格单元（P1-C）：大封面 + 书名 + 来源
private struct ComicGridCell: View {
    let item: SearchBook

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            cover
            Text(item.name)
                .font(.caption)
                .lineLimit(1)
            if !item.originName.isEmpty {
                Text(item.originName)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var cover: some View {
        if let coverUrl = item.coverUrl, !coverUrl.isEmpty, let url = URL(string: coverUrl) {
            CachedRemoteImage(url: url) { phase, _ in
                switch phase {
                case .success(let ui):
                    Image(uiImage: ui).resizable().scaledToFill()
                case .failure, .empty:
                    coverPlaceholder
                }
            }
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 6))
        } else {
            coverPlaceholder
        }
    }

    private var coverPlaceholder: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Color.accentColor.opacity(0.15))
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay(
                Text(String(item.name.prefix(1)))
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
            )
    }
}
