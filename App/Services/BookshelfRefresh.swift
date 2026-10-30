import Foundation
import LegadoCore

/// 书架网络书目录刷新（手动下拉与自动定时共用，避免重复逻辑）。
enum BookshelfRefresh {
    /// 刷新单本网络书目录并持久化（success, chapterDelta）。
    static func refreshOne(book: Book, container: AppContainer) async -> (Bool, Int) {
        guard let source = try? container.sources.getSource(book.origin) else { return (false, 0) }
        let prev = (try? container.books.chapters(bookUrl: book.bookUrl).count) ?? Int(book.totalChapterNum)
        do {
            let result = try await BookshelfTocRefresher.refresh(
                book: book,
                source: source,
                previousChapterCount: prev,
                context: container.webBookContext()
            )
            try container.books.saveBook(result.book)
            try container.books.deleteChapters(bookUrl: book.bookUrl)
            try container.books.saveChapters(result.chapters)
            return (true, max(result.chapterDelta, 0))
        } catch {
            return (false, 0)
        }
    }

    /// 并行刷新一组网络书目录，返回 (成功数, 失败数, 新增章数)。
    static func refreshAll(books: [Book], container: AppContainer) async -> (ok: Int, fail: Int, newChapters: Int) {
        let targets = books.filter { BookshelfTocRefresher.canRefresh($0) }
        var ok = 0, fail = 0, newChapters = 0
        await withTaskGroup(of: (Bool, Int).self) { group in
            for book in targets {
                group.addTask { [container] in
                    await refreshOne(book: book, container: container)
                }
            }
            for await (success, delta) in group {
                if success {
                    ok += 1
                    if delta > 0 { newChapters += delta }
                } else {
                    fail += 1
                }
            }
        }
        return (ok, fail, newChapters)
    }
}
