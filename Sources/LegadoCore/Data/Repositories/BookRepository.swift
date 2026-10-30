import Foundation
import GRDB

/// 书籍与章节数据访问（对齐 Android `BookDao` / `BookChapterDao`）。
public struct BookRepository {
    public let db: DatabaseQueue

    public init(db: DatabaseQueue) {
        self.db = db
    }

    // MARK: - Book

    /// 书架全部书籍（响应式，等价 Flow）
    public func flowBooks() -> AsyncStream<[Book]> {
        db.stream { db in
            try Book.order(Column("order"), Column("name")).fetchAll(db)
        }
    }

    /// 指定分组（位掩码）的书籍（响应式）
    public func flowBooks(inGroup groupId: Int64) -> AsyncStream<[Book]> {
        db.stream { db in
            try Book
                .filter(sql: "(`group` & ?) != 0", arguments: [groupId])
                .order(Column("order"), Column("name"))
                .fetchAll(db)
        }
    }

    public func allBooks() throws -> [Book] {
        try db.read { db in
            try Book.order(Column("order"), Column("name")).fetchAll(db)
        }
    }

    public func getBook(_ bookUrl: String) throws -> Book? {
        try db.read { db in
            try Book.fetchOne(db, key: bookUrl)
        }
    }

    /// 新增或更新（INSERT … ON CONFLICT DO UPDATE，避免 REPLACE 触发外键级联）
    public func saveBook(_ book: Book) throws {
        try db.write { db in
            try book.grdbUpsert(db)
        }
    }

    /// 删除书籍（外键 ON DELETE CASCADE 自动清除章节）
    public func deleteBook(_ bookUrl: String) throws {
        try db.write { db in
            try Book.deleteOne(db, key: bookUrl)
        }
    }

    // MARK: - Chapter

    public func flowChapters(bookUrl: String) -> AsyncStream<[Chapter]> {
        db.stream { db in
            try Chapter
                .filter(Column("bookUrl") == bookUrl)
                .order(Column("index"))
                .fetchAll(db)
        }
    }

    public func chapters(bookUrl: String) throws -> [Chapter] {
        try db.read { db in
            try Chapter
                .filter(Column("bookUrl") == bookUrl)
                .order(Column("index"))
                .fetchAll(db)
        }
    }

    public func getChapter(url: String, bookUrl: String) throws -> Chapter? {
        try db.read { db in
            try Chapter
                .filter(Column("url") == url && Column("bookUrl") == bookUrl)
                .fetchOne(db)
        }
    }

    /// 新增或替换章节（复合主键 url+bookUrl；REPLACE 对子表无级联副作用）
    public func saveChapter(_ chapter: Chapter) throws {
        try db.write { db in
            try chapter.grdbInsert(db, onConflict: .replace)
        }
    }

    /// 批量保存章节（单事务）
    public func saveChapters(_ chapters: [Chapter]) throws {
        try db.write { db in
            for chapter in chapters {
                try chapter.grdbInsert(db, onConflict: .replace)
            }
        }
    }

    public func deleteChapters(bookUrl: String) throws {
        try db.write { db in
            try Chapter.filter(Column("bookUrl") == bookUrl).deleteAll(db)
        }
    }
}
