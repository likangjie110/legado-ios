import SwiftUI
import LegadoCore

/// 发现页（P2 收尾）：按书源展示探索列表（exploreUrl + ExploreRule）
struct ExploreView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var sources: [BookSource] = []
    @State private var path: [Book] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section("发现频道") {
                    ForEach(sources, id: \.bookSourceUrl) { source in
                        NavigationLink(value: source) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(source.bookSourceName)
                                    .font(.body)
                                if let comment = source.bookSourceComment, !comment.isEmpty {
                                    Text(comment)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                        }
                    }
                }
            }
            .overlay {
                if sources.isEmpty {
                    PlaceholderView(
                        title: "无书源",
                        systemImage: "safari",
                        message: "请先在「我的 → 书源管理」导入书源"
                    )
                }
            }
            .navigationTitle("发现")
            .navigationDestination(for: BookSource.self) { source in
                ExploreSourceView(source: source)
            }
            .navigationDestination(for: Book.self) { book in
                ReaderDestinationView(book: book)
            }
        }
        .task {
            for await list in container.sources.flowEnabled() {
                sources = list.filter { !($0.exploreUrl ?? "").isEmpty }
            }
        }
    }
}

/// 单个书源的探索列表
private struct ExploreSourceView: View {
    @EnvironmentObject private var container: AppContainer
    let source: BookSource

    @State private var books: [SearchBook] = []
    @State private var loading = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if loading {
                ProgressView("加载中…")
            } else if let errorMessage {
                PlaceholderView(title: "加载失败", systemImage: "exclamationmark.triangle", message: errorMessage)
            } else if books.isEmpty {
                PlaceholderView(title: "暂无内容", systemImage: "tray", message: "该书源没有发现内容")
            } else {
                List(books, id: \.bookUrl) { item in
                    ExploreBookRow(item: item) {
                        addToShelf(item)
                    }
                }
            }
        }
        .navigationTitle(source.bookSourceName)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        defer { loading = false }
        guard let url = source.exploreUrl else { return }
        do {
            books = try await WebBook.exploreBookAwait(
                bookSource: source, url: url, context: container.webBookContext()
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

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

/// 探索结果行
private struct ExploreBookRow: View {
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
                if let intro = item.intro, !intro.isEmpty {
                    Text(intro)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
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
