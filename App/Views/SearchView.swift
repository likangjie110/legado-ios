import SwiftUI
import LegadoCore

/// 书源搜索页（P2 接线）：搜索 → 列表 → 加入书架/打开
struct SearchView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var keyword = ""
    @State private var results: [SearchBook] = []
    @State private var searching = false
    @State private var errorMessage: String?
    @State private var path: [Book] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
                Section("搜索结果（\(results.count)）") {
                    ForEach(results, id: \.bookUrl) { item in
                        SearchResultRow(item: item) {
                            addToShelf(item)
                        }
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
            .navigationDestination(for: Book.self) { book in
                ReaderContainerView(book: book)
            }
        }
    }

    private func search() {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        Task {
            searching = true
            errorMessage = nil
            do {
                let enabled = try container.sources.allEnabledSources()
                guard let source = enabled.first else {
                    errorMessage = "没有可用书源（请先导入书源）"
                    return
                }
                let books = try await WebBook.searchBookAwait(
                    bookSource: source, key: key, context: container.webBookContext()
                )
                results = books
            } catch {
                errorMessage = "搜索失败: \(error.localizedDescription)"
            }
            searching = false
        }
    }

    /// 加入书架（保存 Book + 进入阅读器）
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
        path.append(book)
    }
}

/// 搜索结果行
private struct SearchResultRow: View {
    let item: SearchBook
    let onAdd: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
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
            Button("加入书架", action: onAdd)
                .buttonStyle(.bordered)
                .font(.caption)
        }
        .padding(.vertical, 2)
    }
}
