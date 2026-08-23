import Foundation

/// 书架/阅读器：刷新单本书目录（对齐 Android 下拉刷新更新目录）。
public enum BookshelfTocRefresher {
    public enum RefreshError: Error, Equatable, LocalizedError {
        case localBook
        case missingSource
        case emptyBookUrl

        public var errorDescription: String? {
            switch self {
            case .localBook: return "本地书无需刷新目录"
            case .missingSource: return "未找到书源"
            case .emptyBookUrl: return "书籍 URL 为空"
            }
        }
    }

    public struct Result: Equatable {
        public var book: Book
        public var chapters: [Chapter]
        public var chapterDelta: Int

        public init(book: Book, chapters: [Chapter], chapterDelta: Int) {
            self.book = book
            self.chapters = chapters
            self.chapterDelta = chapterDelta
        }
    }

    /// 是否可刷新（网络书）。
    public static func canRefresh(_ book: Book) -> Bool {
        !book.bookUrl.isEmpty && !book.origin.hasPrefix("loc_")
    }

    /// 拉详情 + 目录，写回 totalChapterNum / latestChapterTitle。调用方负责持久化。
    public static func refresh(
        book: Book,
        source: BookSource,
        previousChapterCount: Int = 0,
        context: WebBook.Context = .init()
    ) async throws -> Result {
        guard canRefresh(book) else { throw RefreshError.localBook }
        var seed = book
        if seed.tocUrl.isEmpty { seed.tocUrl = seed.bookUrl }
        let info = try await WebBook.getBookInfoAwait(
            bookSource: source, book: seed, context: context)
        let list = try await WebBook.getChapterListAwait(
            bookSource: source, book: info, context: context)
        var updated = info
        updated.totalChapterNum = Int64(list.count)
        updated.lastCheckTime = Int64(Date().timeIntervalSince1970 * 1000)
        if let last = list.last {
            updated.latestChapterTitle = last.title
            updated.latestChapterTime = updated.lastCheckTime
        }
        let delta = list.count - previousChapterCount
        return Result(book: updated, chapters: list, chapterDelta: delta)
    }
}
