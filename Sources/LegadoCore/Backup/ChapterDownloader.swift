import Foundation

/// 章节下载器：逐章拉取正文并写入内容存储（等价 Android DownloadService）。
public final class ChapterDownloader {
    private let contentStore: ChapterContentStore
    private let context: WebBook.Context

    public init(contentStore: ChapterContentStore, context: WebBook.Context) {
        self.contentStore = contentStore
        self.context = context
    }

    /// 下载全部章节（跳过已有缓存），返回下载数
    public func downloadAll(
        book: Book,
        source: BookSource,
        chapters: [Chapter],
        onProgress: ((Int, Int) -> Void)? = nil
    ) async throws -> Int {
        var downloaded = 0
        for (i, chapter) in chapters.enumerated() {
            onProgress?(i + 1, chapters.count)
            if contentStore.exists(bookUrl: book.bookUrl, chapterUrl: chapter.url) {
                continue
            }
            let content = try await WebBook.getContentAwait(
                bookSource: source, book: book, chapter: chapter, context: context
            )
            try contentStore.save(bookUrl: book.bookUrl, chapterUrl: chapter.url, content: content)
            downloaded += 1
        }
        return downloaded
    }
}
