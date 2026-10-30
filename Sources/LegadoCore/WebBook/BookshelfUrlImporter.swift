import Foundation

/// 按书籍详情 URL 匹配书源并拉详情/目录（对齐 Android 网址导入 / `addToBookshelf`）。
public enum BookshelfUrlImporter {
    public enum ImportError: Error, Equatable, LocalizedError {
        case emptyURL
        case noMatchingSource
        case invalidURL

        public var errorDescription: String? {
            switch self {
            case .emptyURL: return "网址为空"
            case .noMatchingSource: return "未找到匹配书源（bookUrlPattern）"
            case .invalidURL: return "网址格式无效"
            }
        }
    }

    public struct Result: Equatable {
        public var book: Book
        public var chapters: [Chapter]
        public var sourceName: String

        public init(book: Book, chapters: [Chapter], sourceName: String) {
            self.book = book
            self.chapters = chapters
            self.sourceName = sourceName
        }
    }

    /// 规范化用户输入：去空白、补 https、校验可解析。
    public static func normalizeURL(_ raw: String) throws -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ImportError.emptyURL }
        if !text.contains("://") {
            text = "https://" + text
        }
        guard let url = URL(string: text), url.host != nil else {
            throw ImportError.invalidURL
        }
        return text
    }

    /// 解析匹配书源（可单测）。
    public static func resolveSource(url: String, sources: [BookSource]) throws -> BookSource {
        let normalized = try normalizeURL(url)
        guard let source = WebBook.matchSource(url: normalized, sources: sources) else {
            throw ImportError.noMatchingSource
        }
        return source
    }

    /// 匹配书源 → 拉详情 → 拉目录。调用方负责 `saveBook` / `saveChapters`。
    public static func importBook(
        url raw: String,
        sources: [BookSource],
        context: WebBook.Context = .init()
    ) async throws -> Result {
        let urlText = try normalizeURL(raw)
        let source = try resolveSource(url: urlText, sources: sources)
        var seed = Book()
        seed.bookUrl = urlText
        seed.origin = source.bookSourceUrl
        seed.originName = source.bookSourceName
        seed.tocUrl = urlText
        let info = try await WebBook.getBookInfoAwait(
            bookSource: source, book: seed, context: context)
        let chapters = try await WebBook.getChapterListAwait(
            bookSource: source, book: info, context: context)
        var book = info
        book.totalChapterNum = Int64(chapters.count)
        return Result(book: book, chapters: chapters, sourceName: source.bookSourceName)
    }
}
