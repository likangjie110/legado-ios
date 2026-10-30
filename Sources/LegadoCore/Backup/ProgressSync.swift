import Foundation

/// 单本书的阅读进度快照（用于 WebDAV 跨设备同步）。
/// 与 `Book` 的进度字段对齐（bookUrl/name/durChapterIndex/durChapterTitle/durChapterPos），
/// `lastReadMs` 表示真实阅读时间，取自 `durChapterTime`（不能用查更时间/最新章节时间冒充）。
public struct ProgressEntry: Codable, Equatable {
    public var bookUrl: String
    public var name: String
    public var durChapterIndex: Int64
    public var durChapterTitle: String
    public var durChapterPos: Int64
    public var lastReadMs: Int64

    public init(
        bookUrl: String,
        name: String,
        durChapterIndex: Int64,
        durChapterTitle: String,
        durChapterPos: Int64,
        lastReadMs: Int64
    ) {
        self.bookUrl = bookUrl
        self.name = name
        self.durChapterIndex = durChapterIndex
        self.durChapterTitle = durChapterTitle
        self.durChapterPos = durChapterPos
        self.lastReadMs = lastReadMs
    }
}

/// 阅读进度同步逻辑（纯函数 + 落库），供 WebDAV 备份/同步复用。
public enum ProgressSync {
    /// 由书架书籍生成进度条目。只收 `bookUrl` 非空的书；
    /// `lastReadMs` 取真实阅读时间 `durChapterTime`（0 表示尚未阅读）。
    public static func entries(from books: [Book]) -> [ProgressEntry] {
        books.compactMap { book in
            guard !book.bookUrl.isEmpty else { return nil }
            return ProgressEntry(
                bookUrl: book.bookUrl,
                name: book.name,
                durChapterIndex: book.durChapterIndex,
                durChapterTitle: book.durChapterTitle ?? "",
                durChapterPos: book.durChapterPos,
                lastReadMs: max(book.durChapterTime, 0)
            )
        }
    }

    /// 合并本地与远端进度：按 `bookUrl` 聚合，`lastReadMs` 大者优先；
    /// 同一 bookUrl 同时存在时保留 `lastReadMs` 较大的完整条目。输出按 bookUrl 排序。
    public static func merge(local: [ProgressEntry], remote: [ProgressEntry]) -> [ProgressEntry] {
        var best: [String: ProgressEntry] = [:]
        for entry in local + remote {
            guard !entry.bookUrl.isEmpty else { continue }
            if let existing = best[entry.bookUrl] {
                if entry.lastReadMs > existing.lastReadMs {
                    best[entry.bookUrl] = entry
                }
            } else {
                best[entry.bookUrl] = entry
            }
        }
        return best.values.sorted { $0.bookUrl < $1.bookUrl }
    }

    /// 将合并后的进度写回本地：`repo.getBook(bookUrl)` 命中则更新
    /// `durChapterIndex/durChapterTitle/durChapterPos` 与真实阅读时间 `durChapterTime`（取条目时间），未命中跳过。
    /// 同步回写阅读时间，避免下一次同步把刚应用的远端进度判成旧进度来回覆盖。
    public static func apply(_ entries: [ProgressEntry], into repo: BookRepository) throws {
        for entry in entries {
            guard !entry.bookUrl.isEmpty else { continue }
            guard var book = try repo.getBook(entry.bookUrl) else { continue }
            book.durChapterIndex = entry.durChapterIndex
            book.durChapterTitle = entry.durChapterTitle
            book.durChapterPos = entry.durChapterPos
            book.durChapterTime = entry.lastReadMs
            try repo.saveBook(book)
        }
    }
}
