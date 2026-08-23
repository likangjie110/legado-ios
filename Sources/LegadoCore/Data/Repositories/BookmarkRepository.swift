import Foundation
import GRDB

/// 书签数据访问（对齐 Android `BookmarkDao`）。
public struct BookmarkRepository {
    public let db: DatabaseQueue

    public init(db: DatabaseQueue) {
        self.db = db
    }

    /// 某本书的全部书签（响应式）
    public func flowBookmarks(bookName: String, bookAuthor: String) -> AsyncStream<[Bookmark]> {
        db.stream { db in
            try Bookmark
                .filter(Column("bookName") == bookName && Column("bookAuthor") == bookAuthor)
                .order(Column("time").desc)
                .fetchAll(db)
        }
    }

    /// 某本书书签（一次性查询，目录 sheet 用）
    public func bookmarks(bookName: String, bookAuthor: String) throws -> [Bookmark] {
        try db.read { db in
            try Bookmark
                .filter(Column("bookName") == bookName && Column("bookAuthor") == bookAuthor)
                .order(Column("chapterIndex").asc, Column("time").desc)
                .fetchAll(db)
        }
    }

    /// 优先按 bookUrl，回退 name+author
    public func bookmarks(bookUrl: String?, bookName: String, bookAuthor: String) throws -> [Bookmark] {
        if let bookUrl, !bookUrl.isEmpty {
            let byUrl: [Bookmark] = try db.read { db in
                try Bookmark
                    .filter(Column("bookUrl") == bookUrl)
                    .order(Column("chapterIndex").asc, Column("time").desc)
                    .fetchAll(db)
            }
            if !byUrl.isEmpty { return byUrl }
        }
        return try bookmarks(bookName: bookName, bookAuthor: bookAuthor)
    }

    /// 全部书签（响应式，等价 Android AllBookmarkActivity）
    public func flowAllBookmarks() -> AsyncStream<[Bookmark]> {
        db.stream { db in
            try Bookmark.order(Column("time").desc).fetchAll(db)
        }
    }

    public func saveBookmark(_ bookmark: Bookmark) throws {
        try db.write { db in
            try bookmark.grdbUpsert(db)
        }
    }

    public func deleteBookmark(time: Int64) throws {
        try db.write { db in
            try Bookmark.deleteOne(db, key: time)
        }
    }

    /// 删除某本书的全部书签（删除书籍级联用，按 bookUrl 精确匹配）
    public func deleteBookmarks(bookUrl: String) throws {
        try db.write { db in
            try Bookmark
                .filter(Column("bookUrl") == bookUrl)
                .deleteAll(db)
        }
    }
}
