import Foundation
import GRDB

/// 书源与分组数据访问（对齐 Android `BookSourceDao` / `BookGroupDao`）。
public struct BookSourceRepository {
    public let db: DatabaseQueue

    public init(db: DatabaseQueue) {
        self.db = db
    }

    // MARK: - BookSource

    /// 全部书源（响应式）
    public func flowAll() -> AsyncStream<[BookSource]> {
        db.stream { db in
            try BookSource.order(Column("customOrder"), Column("bookSourceName")).fetchAll(db)
        }
    }

    /// 全部书源（同步）
    public func allSources() throws -> [BookSource] {
        try db.read { db in
            try BookSource.order(Column("customOrder"), Column("bookSourceName")).fetchAll(db)
        }
    }

    /// 已启用的书源（响应式）
    public func flowEnabled() -> AsyncStream<[BookSource]> {
        db.stream { db in
            try BookSource
                .filter(Column("enabled") == true)
                .order(Column("customOrder"), Column("bookSourceName"))
                .fetchAll(db)
        }
    }

    /// 已启用的书源（同步）
    public func allEnabledSources() throws -> [BookSource] {
        try db.read { db in
            try BookSource
                .filter(Column("enabled") == true)
                .order(Column("customOrder"), Column("bookSourceName"))
                .fetchAll(db)
        }
    }

    /// 书源列表投影（轻量，不含规则大字段，响应式）
    public func flowParts() -> AsyncStream<[BookSourcePart]> {
        db.stream { db in
            try BookSourcePart.fetchAll(db)
        }
    }

    public func getSource(_ url: String) throws -> BookSource? {
        try db.read { db in
            try BookSource.fetchOne(db, key: url)
        }
    }

    public func saveSource(_ source: BookSource) throws {
        try db.write { db in
            try source.grdbUpsert(db)
        }
    }

    public func deleteSource(_ url: String) throws {
        try db.write { db in
            _ = try BookSource.deleteOne(db, key: url)
        }
    }

    // MARK: - 书源分组（bookSourceGroup 字符串，无独立表）

    /// 全部非空分组名（去重，按名称排序）。
    public func allSourceGroups() throws -> [String] {
        try db.read { db in
            try String.fetchAll(
                db,
                sql: "SELECT DISTINCT bookSourceGroup FROM book_sources WHERE bookSourceGroup IS NOT NULL AND bookSourceGroup <> '' ORDER BY bookSourceGroup")
        }
    }

    /// 重命名分组：把 `old` 分组下所有书源改为 `new`；`new` 为空则清空分组。
    public func renameSourceGroup(from old: String, to new: String) throws {
        let target: String? = new.isEmpty ? nil : new
        try db.write { db in
            try db.execute(
                sql: "UPDATE book_sources SET bookSourceGroup = ? WHERE bookSourceGroup = ?",
                arguments: [target, old])
        }
    }

    /// 删除分组：把该分组下所有书源的分组清空。
    public func removeSourceGroup(_ name: String) throws {
        try db.write { db in
            try db.execute(
                sql: "UPDATE book_sources SET bookSourceGroup = NULL WHERE bookSourceGroup = ?",
                arguments: [name])
        }
    }

    /// 批量设置一组书源的分组（`nil` 表示清空分组）。
    public func setGroup(_ group: String?, urls: Set<String>) throws {
        try db.write { db in
            for url in urls {
                try db.execute(
                    sql: "UPDATE book_sources SET bookSourceGroup = ? WHERE bookSourceUrl = ?",
                    arguments: [group, url])
            }
        }
    }

    // MARK: - BookGroup

    /// 全部分组（响应式）
    public func flowGroups() -> AsyncStream<[BookGroup]> {
        db.stream { db in
            try BookGroup.order(Column("order")).fetchAll(db)
        }
    }

    public func allGroups() throws -> [BookGroup] {
        try db.read { db in
            try BookGroup.order(Column("order")).fetchAll(db)
        }
    }

    public func saveGroup(_ group: BookGroup) throws {
        try db.write { db in
            try group.grdbUpsert(db)
        }
    }

    public func deleteGroup(_ groupId: Int64) throws {
        try db.write { db in
            _ = try BookGroup.deleteOne(db, key: groupId)
        }
    }
}
