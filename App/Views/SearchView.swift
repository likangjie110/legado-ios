import SwiftUI
import LegadoCore

/// 书源搜索页（P2 接线）：搜索 → 聚合结果列表 → 详情/加入书架/打开
/// P0-A：异步递增加载——每源完成立即追加结果，慢源不阻塞展示
/// P3：同名同作者聚合 + 命中源数徽标（对齐 Android SearchModel.mergeItems）
struct SearchView: View {
    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var router: AppRouter
    @State private var keyword = ""
    @State private var results: [SearchBook] = []
    @State private var aggregated: [AggregatedSearchBook] = []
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
    @AppStorage("search_precision") private var precisionSearch = false
    // B12：搜索范围（0 全部 / 1 按分组 / 2 按单源）
    @AppStorage("search_scope") private var searchScope = 0
    @AppStorage("search_scope_value") private var searchScopeValue = ""
    /// 当前书架 URL 集合（响应式流维护，用于结果行/详情页的加入状态）
    @State private var shelfUrls: Set<String> = []
    /// 当前书架书籍（按 bookUrl 索引，用于结果行展示书架上已有的自定义封面）
    @State private var shelfBooks: [String: Book] = [:]

    var body: some View {
        NavigationStack {
            List {
                if searching {
                    Section {
                        VStack(spacing: 8) {
                            ProgressView(value: Double(completedSources),
                                         total: Double(max(totalSources, 1)))
                            Text("已完成 \(completedSources)/\(totalSources) 个书源 · \(aggregated.count) 部（\(results.count) 条）")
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
                Section {
                    // P1-C：按类型分流——漫画（type==2）走网格封面流，文字书保持列表
                    let comics = aggregated.filter { $0.type == 2 }
                    let textBooks = aggregated.filter { $0.type != 2 }
                    if !textBooks.isEmpty {
                        ForEach(textBooks) { item in
                            NavigationLink {
                                BookDetailView(item: item.primary, alternateSources: item.sources)
                            } label: {
                                SearchResultRow(
                                    item: item,
                                    isAdded: shelfUrls.contains(item.primary.bookUrl),
                                    customCoverUrl: shelfBooks[item.primary.bookUrl]?.customCoverUrl
                                ) {
                                    toggleShelf(item.primary)
                                }
                            }
                        }
                    }
                    if !comics.isEmpty {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12),
                                            GridItem(.flexible(), spacing: 12),
                                            GridItem(.flexible())], spacing: 12) {
                            ForEach(comics) { item in
                                NavigationLink {
                                    BookDetailView(item: item.primary, alternateSources: item.sources)
                                } label: {
                                    ComicGridCell(item: item, customCoverUrl: shelfBooks[item.primary.bookUrl]?.customCoverUrl)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("搜索结果（\(aggregated.count) 部）")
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
            .listTransparentBackground()
            .overlay {
                // 搜索中进度在 Section 展示；无结果占位仅出现在非搜索、无错误时
                if !searching && results.isEmpty && !keyword.isEmpty && errorMessage == nil {
                    PlaceholderView(title: String(localized: "无结果"), systemImage: "magnifyingglass", message: String(localized: "换个关键词试试"))
                }
            }
            .navigationTitle("搜索")
            .searchable(text: $keyword, prompt: "输入书名/作者")
            .onSubmit(of: .search) { search() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Toggle("精准搜索", isOn: $precisionSearch)
                        NavigationLink {
                            FullTextSearchView()
                        } label: {
                            Label("全文搜索", systemImage: "doc.text.magnifyingglass")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel(String(localized: "搜索选项"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    scopeMenu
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
            .task {
                for await books in container.books.flowBooks() {
                    shelfUrls = Set(books.map(\.bookUrl))
                    shelfBooks = Dictionary(uniqueKeysWithValues: books.map { ($0.bookUrl, $0) })
                }
            }
            .onAppear { consumePendingSearch() }
            .onChange(of: router.pendingSearchText) { _ in consumePendingSearch() }
        }
    }

    private func reaggregate() {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        aggregated = SearchResultAggregator.aggregate(results, keyword: key, precision: precisionSearch)
    }

    /// B5-4：消费 `AppRouter.pendingSearchText`（深链 `legado://search?q=`）——预填关键词并触发搜索，一次性
    private func consumePendingSearch() {
        guard let text = router.pendingSearchText, !text.isEmpty else { return }
        router.pendingSearchText = nil
        keyword = text
        search()
    }

    // MARK: - 搜索范围（B12）

    private var enabledSourceList: [BookSource] {
        (try? container.sources.allEnabledSources()) ?? []
    }

    private var distinctSourceGroups: [String] {
        enabledSourceList.compactMap { $0.bookSourceGroup }
            .filter { !$0.isEmpty }
            .reduce(into: []) { r, g in if !r.contains(g) { r.append(g) } }
            .sorted()
    }

    private var searchScopeLabel: String {
        switch searchScope {
        case 1: return String(localized: "分组·\(searchScopeValue)")
        case 2: return String(localized: "书源·\(searchScopeValue)")
        default: return String(localized: "全部")
        }
    }

    private func applyScope(_ sources: [BookSource]) -> [BookSource] {
        switch searchScope {
        case 1: return sources.filter { ($0.bookSourceGroup ?? "") == searchScopeValue }
        case 2: return sources.filter { $0.bookSourceUrl == searchScopeValue }
        default: return sources
        }
    }

    private var scopeMenu: some View {
        Menu {
            Button { searchScope = 0; searchScopeValue = "" } label: {
                Label("全部书源", systemImage: searchScope == 0 ? "checkmark" : "")
            }
            Menu("按分组") {
                ForEach(distinctSourceGroups, id: \.self) { g in
                    Button { searchScope = 1; searchScopeValue = g } label: {
                        Label(g, systemImage: searchScope == 1 && searchScopeValue == g ? "checkmark" : "")
                    }
                }
            }
            Menu("按书源") {
                ForEach(enabledSourceList, id: \.bookSourceUrl) { s in
                    Button { searchScope = 2; searchScopeValue = s.bookSourceUrl } label: {
                        Label(s.bookSourceName, systemImage: searchScope == 2 && searchScopeValue == s.bookSourceUrl ? "checkmark" : "")
                    }
                }
            }
        } label: {
            Label(searchScopeLabel, systemImage: "scope")
        }
        .accessibilityLabel(String(localized: "搜索范围"))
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
        aggregated = []
        completedSources = 0
        totalSources = 0
        failedSourceNames = []

        let enabled = (try? container.sources.allEnabledSources()) ?? []
        guard !enabled.isEmpty else {
            errorMessage = String(localized: "没有可用书源（请先导入书源）")
            searching = false
            return
        }
        let scoped = applyScope(enabled)
        guard !scoped.isEmpty else {
            errorMessage = String(localized: "\(searchScopeLabel)范围内没有可用书源")
            searching = false
            return
        }
        // 记录搜索历史
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        try? container.search.saveKeyword(SearchKeyword(word: key, usage: 1, lastUseTime: now))

        // P0-A：异步递增——每源完成即追加结果，慢源不阻塞展示
        totalSources = scoped.count
        searchSources = scoped
        let concurrency = max(1, min(searchConcurrency, 12))
        let precision = precisionSearch
        let context = container.webBookContext()
        searchTask = Task {
            var seen = Set<String>()
            var failCount = 0
            let stream = await WebBookSearch.searchStream(
                sources: scoped, key: key,
                concurrency: concurrency,
                context: context
            )
            for await r in stream {
                if Task.isCancelled { break }
                var batch: [SearchBook] = []
                for book in r.books where seen.insert(book.bookUrl).inserted {
                    results.append(book)
                    batch.append(book)
                }
                if !batch.isEmpty {
                    aggregated = SearchResultAggregator.merge(
                        existing: aggregated, newBooks: batch, keyword: key, precision: precision)
                }
                if r.error != nil {
                    failCount += 1
                    failedSourceNames.append(r.sourceName) // P1-B：记录失败源供单源重试
                }
                completedSources += 1
            }
            // 收尾（含取消后的状态归位）
            if Task.isCancelled {
                noticeMessage = String(localized: "搜索已取消")
            } else if results.isEmpty {
                errorMessage = failCount == 0
                    ? String(localized: "无结果")
                    : String(localized: "搜索失败：\(failCount)/\(totalSources) 个书源失败")
            } else if failCount > 0 {
                noticeMessage = String(localized: "\(failCount)/\(totalSources) 个书源失败，已跳过")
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
        let precision = precisionSearch
        let context = container.webBookContext()
        Task {
            var seen = Set(results.map(\.bookUrl))
            let stream = await WebBookSearch.searchStream(
                sources: [source], key: key, concurrency: 1, context: context)
            for await r in stream {
                if Task.isCancelled { break }
                var batch: [SearchBook] = []
                for book in r.books where seen.insert(book.bookUrl).inserted {
                    results.append(book)
                    batch.append(book)
                }
                if !batch.isEmpty {
                    aggregated = SearchResultAggregator.merge(
                        existing: aggregated, newBooks: batch, keyword: key, precision: precision)
                }
                if r.error != nil {
                    failedSourceNames.append(r.sourceName)
                }
            }
        }
    }

    /// 加入/移出书架（搜索结果行按钮，可在已加入状态再次点击移除）
    private func toggleShelf(_ item: SearchBook) {
        let url = item.bookUrl
        if shelfUrls.contains(url) {
            container.deleteBookCascading(url)
            shelfUrls.remove(url)
            Haptics.success()
            return
        }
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
        shelfUrls.insert(url)
        Haptics.success()
    }
}

/// 搜索结果行（聚合：显示源数徽标）
private struct SearchResultRow: View {
    let item: AggregatedSearchBook
    let isAdded: Bool
    /// 书架上对应书籍的自定义封面（任务5，与书架行为一致）
    let customCoverUrl: String?
    let onToggle: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BookCoverView(name: item.name, coverUrl: item.primary.coverUrl, customCoverUrl: customCoverUrl)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.name)
                        .font(.headline)
                        .lineLimit(1)
                    if item.originCount > 1 {
                        Text("\(item.originCount)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.accentColor))
                            .accessibilityLabel("\(item.originCount) 个书源")
                    } else if !item.primary.originName.isEmpty {
                        Text(item.primary.originName)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                Text(item.author.isEmpty ? String(localized: "未知作者") : item.author)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if item.originCount > 1 {
                    Text(item.sources.map(\.originName).filter { !$0.isEmpty }.prefix(3).joined(separator: " · ")
                         + (item.originCount > 3 ? String(localized: " 等") : ""))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                } else if let last = item.primary.latestChapterTitle, !last.isEmpty {
                    Text(last)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button(isAdded ? String(localized: "已在书架") : String(localized: "加入书架")) {
                Haptics.success()
                onToggle()
            }
            .buttonStyle(.bordered)
            .font(.caption)
        }
        .padding(.vertical, 2)
    }
}

/// 漫画搜索结果网格单元（P1-C）：大封面 + 书名 + 源数
private struct ComicGridCell: View {
    let item: AggregatedSearchBook
    /// 书架上对应书籍的自定义封面（任务5，与搜索结果行/书架行为一致）
    let customCoverUrl: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topTrailing) {
                cover
                if item.originCount > 1 {
                    Text("\(item.originCount)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(4)
                        .background(Circle().fill(Color.accentColor))
                        .padding(4)
                }
            }
            Text(item.name)
                .font(.caption)
                .lineLimit(1)
            if !item.primary.originName.isEmpty {
                Text(item.primary.originName)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var cover: some View {
        // 自定义封面优先（与文字书行一致：custom → network → placeholder）
        if let path = customCoverUrl.flatMap({ CustomCoverStore.resolve($0) }),
           let ui = UIImage(contentsOfFile: path) {
            Image(uiImage: ui).resizable().scaledToFill()
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 6))
        } else if let coverUrl = item.primary.coverUrl, !coverUrl.isEmpty, let url = URL(string: coverUrl) {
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
