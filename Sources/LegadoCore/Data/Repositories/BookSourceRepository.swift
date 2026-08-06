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
