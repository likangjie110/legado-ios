import Foundation
import GRDB

/// 搜索相关数据访问（对齐 Android `SearchBookDao` / `SearchKeywordDao` / `ReplaceRuleDao`）。
public struct SearchRepository {
    public let db: DatabaseQueue

    public init(db: DatabaseQueue) {
        self.db = db
    }

    // MARK: - SearchBook

    /// 保存搜索结果（REPLACE：同 bookUrl 覆盖，等价 Android insertOrUpdate）
    public func saveSearchResult(_ book: SearchBook) throws {
        try db.write { db in
            try book.grdbInsert(db, onConflict: .replace)
        }
    }

    public func clearSearchResults() throws {
        try db.write { db in
            try SearchBook.deleteAll(db)
        }
    }

    /// 最近搜索到的书（按时间倒序）
    public func recentSearchResults(limit: Int = 200) throws -> [SearchBook] {
        try db.read { db in
            try SearchBook
                .order(Column("time").desc)
                .limit(limit)
                .fetchAll(db)
        }
    }

    // MARK: - SearchKeyword

    /// 搜索历史（响应式，按使用次数/时间排序）
    public func flowKeywords() -> AsyncStream<[SearchKeyword]> {
        db.stream { db in
            try SearchKeyword
                .order(Column("usage").desc, Column("lastUseTime").desc)
                .limit(50)
                .fetchAll(db)
        }
    }

    public func saveKeyword(_ keyword: SearchKeyword) throws {
        try db.write { db in
            try keyword.grdbUpsert(db)
        }
    }

    public func deleteKeyword(_ word: String) throws {
        try db.write { db in
            try SearchKeyword.deleteOne(db, key: word)
        }
    }

    // MARK: - ReplaceRule

    public func flowReplaceRules() -> AsyncStream<[ReplaceRule]> {
        db.stream { db in
            try ReplaceRule.order(Column("sortOrder"), Column("id")).fetchAll(db)
        }
    }

    /// 全部替换规则（同步，Web 服务等场景）
    public func allReplaceRules() throws -> [ReplaceRule] {
        try db.read { db in
            try ReplaceRule.order(Column("sortOrder"), Column("id")).fetchAll(db)
        }
    }

    public func enabledReplaceRules() throws -> [ReplaceRule] {
        try db.read { db in
            try ReplaceRule
                .filter(Column("isEnabled") == true)
                .order(Column("sortOrder"), Column("id"))
                .fetchAll(db)
        }
    }

    public func saveReplaceRule(_ rule: ReplaceRule) throws {
        try db.write { db in
            try rule.grdbSave(db)
        }
    }

    public func deleteReplaceRule(id: Int64) throws {
        try db.write { db in
            try ReplaceRule.deleteOne(db, key: id)
        }
    }
}
