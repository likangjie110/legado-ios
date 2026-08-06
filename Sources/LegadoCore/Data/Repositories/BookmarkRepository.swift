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
}
