import Foundation
import GRDB

/// RSS 数据访问（对齐 Android `RssSourceDao` / `RssArticleDao` / `RssReadRecordDao` / `RssStarDao`）。
public struct RssRepository {
    public let db: DatabaseQueue

    public init(db: DatabaseQueue) {
        self.db = db
    }

    // MARK: - RssSource

    public func flowSources() -> AsyncStream<[RssSource]> {
        db.stream { db in
            try RssSource.order(Column("customOrder"), Column("sourceName")).fetchAll(db)
        }
    }

    public func getSource(_ url: String) throws -> RssSource? {
        try db.read { db in
            try RssSource.fetchOne(db, key: url)
        }
    }

    /// 全部 RSS 源（同步）
    public func allRssSources() throws -> [RssSource] {
        try db.read { db in
            try RssSource.order(Column("customOrder"), Column("sourceName")).fetchAll(db)
        }
    }

    public func saveSource(_ source: RssSource) throws {
        try db.write { db in
            try source.grdbUpsert(db)
        }
    }

    public func deleteSource(_ url: String) throws {
        try db.write { db in
            try RssSource.deleteOne(db, key: url)
        }
    }

    // MARK: - RssArticle

    /// 某源某分组的文章（响应式，按 order 排序）
    public func flowArticles(origin: String, sort: String) -> AsyncStream<[RssArticle]> {
        db.stream { db in
            try RssArticle
                .filter(Column("origin") == origin && Column("sort") == sort)
                .order(Column("order"))
                .fetchAll(db)
        }
    }

    public func saveArticle(_ article: RssArticle) throws {
        try db.write { db in
            try article.grdbInsert(db, onConflict: .replace)
        }
    }

    /// 某源某分组全部文章（按 order）。
    public func allArticles(origin: String, sort: String) throws -> [RssArticle] {
        try db.read { db in
            try RssArticle
                .filter(Column("origin") == origin && Column("sort") == sort)
                .order(Column("order"))
                .fetchAll(db)
        }
    }

    public func deleteArticles(origin: String, sort: String) throws {
        try db.write { db in
            try RssArticle
                .filter(Column("origin") == origin && Column("sort") == sort)
                .deleteAll(db)
        }
    }

    /// 按分类原子替换文章（删除 + 写入同一事务）。
    /// 刷新请求必须携带固定分类，避免慢请求完成后按「当前分类」写错分组。
    public func replaceArticles(origin: String, sort: String, articles: [RssArticle]) throws {
        try db.write { db in
            try RssArticle
                .filter(Column("origin") == origin && Column("sort") == sort)
                .deleteAll(db)
            for article in articles {
                try article.grdbInsert(db, onConflict: .replace)
            }
        }
    }

    // MARK: - RssReadRecord

    public func getReadRecord(_ record: String) throws -> RssReadRecord? {
        try db.read { db in
            try RssReadRecord.fetchOne(db, key: record)
        }
    }

    public func saveReadRecord(_ record: RssReadRecord) throws {
        try db.write { db in
            try record.grdbInsert(db, onConflict: .replace)
        }
    }

    // MARK: - RssStar

    public func flowStars() -> AsyncStream<[RssStar]> {
        db.stream { db in
            try RssStar.order(Column("starTime").desc).fetchAll(db)
        }
    }

    public func saveStar(_ star: RssStar) throws {
        try db.write { db in
            try star.grdbInsert(db, onConflict: .replace)
        }
    }

    public func deleteStar(origin: String, link: String) throws {
        try db.write { db in
            try RssStar
                .filter(Column("origin") == origin && Column("link") == link)
                .deleteAll(db)
        }
    }
}
