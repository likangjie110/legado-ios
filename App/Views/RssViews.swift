import LegadoCore
import SwiftUI

// MARK: - RSS 源管理

/// RSS 订阅源列表（等价 Android RssSourceActivity，含编辑/排序/调试）
struct RssSourcesView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var sources: [RssSource] = []
    @State private var showEdit = false
    @State private var showDebug = false
    @State private var showFilter = false
    @State private var editingSource: RssSource?
    @State private var message: String?

    var body: some View {
        List {
            Section("订阅源（\(sources.count)）") {
                ForEach(sources, id: \.sourceUrl) { source in
                    NavigationLink {
                        RssArticlesView(source: source)
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(source.sourceName.isEmpty ? source.sourceUrl : source.sourceName)
                                    .font(.body)
                                    .lineLimit(1)
                                Text(source.sourceUrl)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Toggle(
                                "",
                                isOn: Binding(
                                    get: { source.enabled },
                                    set: { on in toggle(source, enabled: on) }
                                )
                            )
                            .labelsHidden()
                            .accessibilityLabel("启用 \(source.sourceName)")
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button("编辑") {
                            editingSource = source
                            showEdit = true
                        }
                        .tint(.blue)
                        Button("删除", role: .destructive) {
                            try? container.rss.deleteSource(source.sourceUrl)
                        }
                    }
                }
                .onMove { from, to in move(from, to) }
                .onDelete { offsets in
                    for i in offsets {
                        try? container.rss.deleteSource(sources[i].sourceUrl)
                    }
                }
            }
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .listTransparentBackground()
        .navigationTitle("RSS 订阅")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                EditButton()
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("添加 RSS 源") {
                        editingSource = nil
                        showEdit = true
                    }
                    Button("RSS 源调试") { showDebug = true }
                    Button("正文过滤设置") { showFilter = true }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("添加")
            }
        }
        .sheet(isPresented: $showEdit) {
            RssSourceEditView(source: editingSource) { saved in
                try? container.rss.saveSource(saved)
            }
        }
        .sheet(isPresented: $showDebug) {
            NavigationStack { RssSourceDebugView() }
        }
        .sheet(isPresented: $showFilter) {
            NavigationStack { RssUrlFilterSettingsView() }
        }
        .task {
            for await list in container.rss.flowSources() {
                sources = list
            }
        }
    }

    /// 拖拽排序（保存 customOrder）
    private func move(_ from: IndexSet, _ to: Int) {
        var list = sources
        list.move(fromOffsets: from, toOffset: to)
        for (index, var source) in list.enumerated() {
            source.customOrder = Int64(index)
            try? container.rss.saveSource(source)
        }
    }

    private func toggle(_ source: RssSource, enabled: Bool) {
        var s = source
        s.enabled = enabled
        try? container.rss.saveSource(s)
    }
}

// MARK: - RSS 文章列表

/// 订阅源文章列表（P1-3：分类 chips + 布局切换 + 分页刷新；按 sort 分类存储）
struct RssArticlesView: View {
    @EnvironmentObject private var container: AppContainer
    let source: RssSource
    @State private var articles: [RssArticle] = []
    @State private var refreshing = false
    @State private var message: String?
    /// 分类（sortUrl 解析；第一分类 sort="" 用源 URL）
    @State private var categories: [RssSortResolver.Category] = []
    @State private var selectedIndex = 0
    /// 布局：0 列表 / 1 大图卡片 / 2 双列 / 3 瀑布流 / 4 三列（映射见 `RssArticleLayout`）
    @State private var layout: RssArticleLayout = .list
    /// B3：分页加载（标准 feed `<link rel="next">`）
    @State private var nextPageURL: String?
    @State private var loadingMore = false
    /// 分类刷新代次：切分类后旧请求返回时不得写当前分类/覆盖 UI 状态
    @State private var fetchGeneration = 0

    private var selectedSort: String {
        selectedIndex == 0 ? "" : (categories[safe: selectedIndex]?.name ?? "")
    }

    var body: some View {
        Group {
            switch layout {
            case .list:
                list
            case .singleLargeCard:
                largeCardList
            case .doubleColumn, .tripleColumn:
                gridList
            case .waterfall:
                waterfallList
            }
        }
        .safeAreaInset(edge: .top) { categoryChips }
        .navigationTitle(source.sourceName.isEmpty ? String(localized: "RSS 文章") : source.sourceName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                layoutMenu
                Button {
                    refreshCurrent()
                } label: {
                    if refreshing {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .accessibilityLabel("刷新")
                .disabled(refreshing)
            }
        }
        .task {
            categories = RssSortResolver.resolve(sortUrl: source.sortUrl, sourceUrl: source.sourceUrl)
            layout = RssArticleLayout(styleValue: source.articleStyle)
        }
        .task(id: selectedSort) {
            for await list in container.rss.flowArticles(origin: source.sourceUrl, sort: selectedSort) {
                articles = list
            }
        }
    }

    private var list: some View {
        List {
            ForEach(articles, id: \.link) { article in
                NavigationLink {
                    RssArticleReaderView(source: source, article: article)
                } label: {
                    articleRow(article)
                }
            }
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
            if nextPageURL != nil {
                Section {
                    loadMoreRow
                }
                .listRowBackground(Color.clear)
            }
        }
    }

    /// B3：加载更多行（列表/网格共用）
    private var loadMoreRow: some View {
        Button {
            Task { await loadMore() }
        } label: {
            HStack {
                Spacer()
                if loadingMore {
                    ProgressView()
                } else {
                    Text("加载更多")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .disabled(loadingMore)
        .accessibilityLabel(loadingMore ? String(localized: "加载中") : String(localized: "加载更多"))
    }

    private var gridList: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 12),
            count: layout.fixedColumnCount ?? 2)
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(articles, id: \.link) { article in
                    NavigationLink {
                        RssArticleReaderView(source: source, article: article)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(article.title)
                                .font(.subheadline)
                                .lineLimit(3)
                                .foregroundStyle(article.read ? .secondary : .primary)
                            if let date = article.pubDate, !date.isEmpty {
                                Text(date)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
                if nextPageURL != nil {
                    loadMoreRow
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
        }
    }

    /// 样式 1：单列大图卡片（封面 + 标题 + 摘要）
    private var largeCardList: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if let message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(articles, id: \.link) { article in
                    NavigationLink {
                        RssArticleReaderView(source: source, article: article)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            articleCover(article, height: 190)
                            articleTitle(article, font: .headline, lineLimit: 3)
                            if let summary = article.summary {
                                Text(summary)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                            }
                            articleMeta(article)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
                if nextPageURL != nil {
                    loadMoreRow
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
        }
    }

    /// 样式 3：自适应瀑布流（按宽度分列，卡片高度随标题长度不等）
    private var waterfallList: some View {
        GeometryReader { proxy in
            let buckets = waterfallBuckets(forWidth: proxy.size.width)
            ScrollView {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(Array(buckets.enumerated()), id: \.offset) { _, column in
                        LazyVStack(spacing: 10) {
                            ForEach(column, id: \.link) { article in
                                NavigationLink {
                                    RssArticleReaderView(source: source, article: article)
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        articleCover(article, height: 120)
                                        articleTitle(article, font: .subheadline, lineLimit: 4)
                                        articleMeta(article)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                if let message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                }
                if nextPageURL != nil {
                    loadMoreRow
                        .padding(.horizontal, 14)
                }
            }
        }
    }

    /// 瀑布流分列：列数按可用宽度自适应，权重按标题/摘要长度估算
    private func waterfallBuckets(forWidth width: CGFloat) -> [[RssArticle]] {
        let columnCount = RssArticleLayout.waterfallColumns(forWidth: Double(width))
        let weights = articles.map { article in
            130 + min(article.title.count, 40) * 6 + min(article.summary?.count ?? 0, 120) * 3
        }
        let columns = RssArticleLayout.distribute(weights: weights, columnCount: columnCount)
        return columns.map { $0.compactMap { articles[safe: $0] } }
    }

    /// 卡片标题（已读降级为次要色）
    private func articleTitle(_ article: RssArticle, font: Font, lineLimit: Int) -> some View {
        Text(article.title)
            .font(font)
            .lineLimit(lineLimit)
            .multilineTextAlignment(.leading)
            .foregroundStyle(article.read ? .secondary : .primary)
    }

    /// 卡片元信息（日期 / 已读）
    private func articleMeta(_ article: RssArticle) -> some View {
        HStack(spacing: 8) {
            if let date = article.pubDate, !date.isEmpty {
                Text(date).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
            }
            if article.read {
                Text("已读").font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }

    /// 卡片封面：有图放图，无图或加载失败用占位块（保持卡片高度稳定）
    @ViewBuilder
    private func articleCover(_ article: RssArticle, height: CGFloat) -> some View {
        if let value = article.image, !value.isEmpty, let url = URL(string: value) {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    coverPlaceholder
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            coverPlaceholder
                .frame(height: height)
        }
    }

    private var coverPlaceholder: some View {
        ZStack {
            Color.secondary.opacity(0.12)
            Image(systemName: "photo")
                .font(.title2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    /// 列表行（标题 + 日期/已读）
    private func articleRow(_ article: RssArticle) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(article.title)
                .font(.body)
                .lineLimit(1)
            HStack(spacing: 8) {
                if let date = article.pubDate, !date.isEmpty {
                    Text(date).font(.caption2).foregroundStyle(.secondary)
                }
                if article.read {
                    Text("已读").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// 分类 chips（横向滚动；点击切换并拉取该分类）
    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(categories.enumerated()), id: \.element.id) { index, category in
                    Button {
                        selectCategory(index)
                    } label: {
                        Text(category.name)
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(
                                index == selectedIndex ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12),
                                in: Capsule()
                            )
                            .foregroundStyle(index == selectedIndex ? Color.accentColor : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .background(.bar)
    }

    /// 布局切换（5 种样式写回源 articleStyle）
    private var layoutMenu: some View {
        Menu {
            layoutButton(.list, title: "列表", icon: "list.bullet")
            layoutButton(.singleLargeCard, title: "大图卡片", icon: "rectangle.portrait")
            layoutButton(.doubleColumn, title: "双列", icon: "square.grid.2x2")
            layoutButton(.waterfall, title: "瀑布流", icon: "rectangle.grid.2x2")
            layoutButton(.tripleColumn, title: "三列", icon: "square.grid.3x3")
        } label: {
            Image(systemName: "square.grid.2x2")
        }
        .accessibilityLabel("布局")
    }

    /// 布局菜单项（当前布局显示 checkmark）
    private func layoutButton(_ target: RssArticleLayout, title: String, icon: String) -> some View {
        Button {
            setStyle(target)
        } label: {
            Label(title, systemImage: layout == target ? "checkmark" : icon)
        }
    }

    private func selectCategory(_ index: Int) {
        guard index != selectedIndex else { return }
        selectedIndex = index
        // 固定本次请求的 URL 与分类；旧请求返回时代次不匹配会被丢弃
        startFetch(url: categories[safe: index]?.url ?? source.sourceUrl, sort: selectedSort)
    }

    /// 切换布局并写回源 `articleStyle`（越界值由 `RssArticleLayout` 回落为列表）
    private func setStyle(_ newLayout: RssArticleLayout) {
        layout = newLayout
        var src = source
        src.articleStyle = newLayout.styleValue
        try? container.rss.saveSource(src)
    }

    private func refreshCurrent() {
        startFetch(url: categories[safe: selectedIndex]?.url ?? source.sourceUrl, sort: selectedSort)
    }

    private func startFetch(url: String, sort: String) {
        fetchGeneration += 1
        let generation = fetchGeneration
        refreshing = true
        message = nil
        loadingMore = false
        nextPageURL = nil
        Task { await fetchCategory(url: url, sort: sort, generation: generation) }
    }

    private func fetchCategory(url: String, sort: String, generation: Int) async {
        do {
            let (list, next) = try await RssFetcher.fetchPage(url: url, client: container.httpClient)
            guard generation == fetchGeneration else { return }
            var prepared = list
            for i in prepared.indices {
                prepared[i].origin = source.sourceUrl
                prepared[i].sort = sort
            }
            // 删除 + 写入同一事务，且始终写入请求发起时固定的分类
            try? container.rss.replaceArticles(origin: source.sourceUrl, sort: sort, articles: prepared)
            nextPageURL = next
            message =
                prepared.isEmpty
                ? String(localized: "未解析到文章")
                : String(format: NSLocalizedString("已更新 %lld 篇文章", comment: ""), prepared.count)
        } catch {
            guard generation == fetchGeneration else { return }
            message = String(format: NSLocalizedString("刷新失败: %@", comment: ""), error.localizedDescription)
            nextPageURL = nil
        }
        if generation == fetchGeneration { refreshing = false }
    }

    /// B3：加载下一页并追加（标准 feed `<link rel="next">`）
    private func loadMore() async {
        guard let url = nextPageURL, !loadingMore else { return }
        let sort = selectedSort
        let generation = fetchGeneration
        loadingMore = true
        defer { if generation == fetchGeneration { loadingMore = false } }
        do {
            let (list, next) = try await RssFetcher.fetchPage(url: url, client: container.httpClient)
            guard generation == fetchGeneration else { return }
            for var article in list {
                article.origin = source.sourceUrl
                article.sort = sort
                try? container.rss.saveArticle(article)
            }
            nextPageURL = next
        } catch {
            guard generation == fetchGeneration else { return }
            nextPageURL = nil
            message = String(format: NSLocalizedString("加载更多失败: %@", comment: ""), error.localizedDescription)
        }
    }
}

// MARK: - RSS 文章阅读

/// RSS 文章阅读（正文 + 收藏 + 标记已读）
struct RssArticleReaderView: View {
    @EnvironmentObject private var container: AppContainer
    let source: RssSource
    let article: RssArticle
    @State private var isStarred = false
    @State private var toastMessage: String?

    private var star: RssStar {
        var s = RssStar()
        s.origin = article.origin
        s.link = article.link
        s.title = article.title
        s.sort = article.sort
        s.pubDate = article.pubDate
        s.description = article.description
        s.content = article.content
        s.starTime = Int64(Date().timeIntervalSince1970 * 1000)
        return s
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text(article.title)
                    .font(.title3)
                    .bold()
                if let date = article.pubDate, !date.isEmpty {
                    Text(date).font(.caption).foregroundStyle(.secondary)
                }
                Divider()
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            // P1-3：WebView 渲染正文（注入源 style）
            RSSArticleWebView(html: renderedHTML, onToast: { msg in toastMessage = msg })
        }
        .toast(toastMessage)
        .navigationTitle("文章")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    toggleStar()
                } label: {
                    Image(systemName: isStarred ? "star.fill" : "star")
                        .foregroundStyle(isStarred ? .yellow : .primary)
                }
                .accessibilityLabel(isStarred ? String(localized: "取消收藏") : String(localized: "收藏"))
            }
        }
        .onAppear {
            markRead()
        }
        .task {
            for await stars in container.rss.flowStars() {
                isStarred = stars.contains { $0.origin == article.origin && $0.link == article.link }
                break
            }
        }
    }

    /// 正文 HTML：转义纯文本 + 分段 + 源 style（RssFetcher v1 输出为纯文本）
    private var renderedHTML: String {
        let text = article.content ?? article.description ?? ""
        let body = Self.escapeHTML(text).replacingOccurrences(of: "\n", with: "<br>")
        let style = source.style ?? ""
        return """
            <html><head><meta name="viewport" content="width=device-width, initial-scale=1.0">
            <style>body{font-family:-apple-system,system-ui;font-size:17px;line-height:1.7;padding:14px 16px;color:#1a1a1a;word-break:break-word;margin:0}\(style)</style>
            </head><body>\(body)</body></html>
            """
    }

    private static func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private func toggleStar() {
        if isStarred {
            try? container.rss.deleteStar(origin: article.origin, link: article.link)
            isStarred = false
        } else {
            try? container.rss.saveStar(star)
            isStarred = true
        }
    }

    private func markRead() {
        var a = article
        a.read = true
        try? container.rss.saveArticle(a)
        var record = RssReadRecord()
        record.record = article.link
        record.title = article.title
        record.origin = article.origin
        record.sort = article.sort
        record.readTime = Int64(Date().timeIntervalSince1970 * 1000)
        record.read = true
        try? container.rss.saveReadRecord(record)
    }
}

// MARK: - RSS 收藏

/// RSS 收藏列表（等价 Android RssFavoritesActivity）
struct RssFavoritesView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var stars: [RssStar] = []

    var body: some View {
        List {
            Section("收藏（\(stars.count)）") {
                ForEach(stars, id: \.link) { star in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(star.title).font(.body).lineLimit(1)
                        if let date = star.pubDate, !date.isEmpty {
                            Text(date).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { offsets in
                    for i in offsets {
                        try? container.rss.deleteStar(origin: stars[i].origin, link: stars[i].link)
                    }
                }
            }
        }
        .listTransparentBackground()
        .navigationTitle("RSS 收藏")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            for await list in container.rss.flowStars() {
                stars = list
            }
        }
    }
}

// MARK: - RSS 正文过滤设置

/// 4.5：RSS 正文 WebView URL 黑白名单设置页（存 UserDefaults，换行分隔）。
struct RssUrlFilterSettingsView: View {
    @State private var allowlist = UserDefaults.standard.string(forKey: "rss_url_allowlist") ?? ""
    @State private var blocklist = UserDefaults.standard.string(forKey: "rss_url_blocklist") ?? ""

    var body: some View {
        Form {
            Section {
                Text(String(localized: "黑名单命中一律拦截；白名单非空时仅放行白名单。每行一条规则。"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("白名单") {
                TextEditor(text: $allowlist)
                    .frame(minHeight: 110)
                    .font(.footnote)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Text(String(localized: "示例：example.com 或 *.example.com 或 https://example.com/图片/"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Section("黑名单") {
                TextEditor(text: $blocklist)
                    .frame(minHeight: 110)
                    .font(.footnote)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
        }
        .navigationTitle("RSS 正文过滤")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: allowlist) { _ in save() }
        .onChange(of: blocklist) { _ in save() }
    }

    private func save() {
        UserDefaults.standard.set(allowlist, forKey: "rss_url_allowlist")
        UserDefaults.standard.set(blocklist, forKey: "rss_url_blocklist")
    }
}

extension RssArticle {
    /// 卡片摘要（description 已是去标签后的纯文本；空白即视为无摘要）
    fileprivate var summary: String? {
        let text = (description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

extension Array {
    /// 越界安全下标（分类切换等场景）
    fileprivate subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
