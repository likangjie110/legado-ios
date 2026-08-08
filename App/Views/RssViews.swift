import SwiftUI
import LegadoCore

// MARK: - RSS 源管理

/// RSS 订阅源列表（等价 Android RssSourceActivity，含编辑/排序/调试）
struct RssSourcesView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var sources: [RssSource] = []
    @State private var showEdit = false
    @State private var showDebug = false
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
                            Toggle("", isOn: Binding(
                                get: { source.enabled },
                                set: { on in toggle(source, enabled: on) }
                            ))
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

/// 订阅源文章列表（等价 Android RssArticleList，含刷新）
struct RssArticlesView: View {
    @EnvironmentObject private var container: AppContainer
    let source: RssSource
    @State private var articles: [RssArticle] = []
    @State private var refreshing = false
    @State private var message: String?

    var body: some View {
        List {
            ForEach(articles, id: \.link) { article in
                NavigationLink {
                    RssArticleReaderView(source: source, article: article)
                } label: {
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
            }
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle(source.sourceName.isEmpty ? "RSS 文章" : source.sourceName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    refresh()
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
            for await list in container.rss.flowArticles(origin: source.sourceUrl, sort: "") {
                articles = list
            }
        }
    }

    private func refresh() {
        guard !refreshing else { return }
        refreshing = true
        message = nil
        Task {
            do {
                let list = try await RssFetcher.fetch(url: source.sourceUrl, client: container.httpClient)
                for var article in list {
                    article.origin = source.sourceUrl
                    try? container.rss.saveArticle(article)
                }
                message = list.isEmpty ? "未解析到文章" : "已更新 \(list.count) 篇文章"
            } catch {
                message = "刷新失败: \(error.localizedDescription)"
            }
            refreshing = false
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
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(article.title)
                    .font(.title3)
                    .bold()
                if let date = article.pubDate, !date.isEmpty {
                    Text(date).font(.caption).foregroundStyle(.secondary)
                }
                Divider()
                Text(article.content ?? article.description ?? "")
                    .font(.body)
                    .textSelection(.enabled)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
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
                .accessibilityLabel(isStarred ? "取消收藏" : "收藏")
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
        .navigationTitle("RSS 收藏")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            for await list in container.rss.flowStars() {
                stars = list
            }
        }
    }
}
