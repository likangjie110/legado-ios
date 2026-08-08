import Foundation
import GRDB

/// 缓存与 Cookie 数据访问（对齐 Android `CacheDao` / `CookieDao`）。
public struct CacheRepository {
    public let db: DatabaseQueue

    public init(db: DatabaseQueue) {
        self.db = db
    }

    // MARK: - Cache（通用 KV，带过期时间）

    public func get(_ key: String) throws -> String? {
        try db.read { db in
            guard let cache = try Cache.fetchOne(db, key: key) else { return nil }
            if cache.deadline > 0 && cache.deadline < Int64(Date().timeIntervalSince1970 * 1000) {
                return nil // 已过期
            }
            return cache.value
        }
    }

    public func put(_ key: String, value: String?, deadline: Int64) throws {
        try db.write { db in
            try Cache(key: key, value: value, deadline: deadline).grdbUpsert(db)
        }
    }

    public func remove(_ key: String) throws {
        try db.write { db in
            try Cache.deleteOne(db, key: key)
        }
    }

    /// 清理过期缓存，返回删除条数
    public func cleanupExpired() throws -> Int {
        try db.write { db in
            let now = Int64(Date().timeIntervalSince1970 * 1000)
            return try Cache
                .filter(Column("deadline") > 0 && Column("deadline") < now)
                .deleteAll(db)
        }
    }

    // MARK: - Cookie

    public func getCookie(url: String) throws -> String? {
        try db.read { db in
            try Cookie.fetchOne(db, key: url)?.cookie
        }
    }

    public func saveCookie(url: String, cookie: String) throws {
        try db.write { db in
            try Cookie(url: url, cookie: cookie).grdbUpsert(db)
        }
    }

    public func deleteCookie(url: String) throws {
        try db.write { db in
            try Cookie.deleteOne(db, key: url)
        }
    }

    /// 全部 Cookie（管理页展示）
    public func allCookies() throws -> [(url: String, cookie: String)] {
        try db.read { db in
            try Cookie.order(Column("url")).fetchAll(db).map { ($0.url, $0.cookie) }
        }
    }
}
