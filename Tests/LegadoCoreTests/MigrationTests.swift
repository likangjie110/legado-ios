import Testing
import GRDB
@testable import LegadoCore

struct MigrationTests {
    /// 期望的 21 张表（对齐 Android Room schema v89 实体清单）
    private let expectedTables: Set<String> = [
        "books", "book_groups", "book_sources", "chapters", "replace_rules",
        "searchBooks", "search_keywords", "cookies", "rssSources", "bookmarks",
        "rssArticles", "rssReadRecords", "rssStars", "txtTocRules", "readRecord",
        "httpTTS", "caches", "ruleSubs", "dictRules", "keyboardAssists", "servers",
    ]

    @Test func migrationCreatesAllTablesAndView() throws {
        let app = try AppDatabase.inMemory()
        try app.dbQueue.read { db in
            let names = try String.fetchAll(
                db,
                sql: "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'"
            )
            let tableSet = Set(names)
            #expect(expectedTables.isSubset(of: tableSet),
                    "缺少表: \(expectedTables.subtracting(tableSet))")

            // 视图
            let viewCount = try Int.fetchOne(db, sql: "SELECT count(*) FROM sqlite_master WHERE type='view' AND name='book_sources_part'")
            #expect(viewCount == 1, "缺少 book_sources_part 视图")

            // 索引抽查
            let indexCount = try Int.fetchOne(
                db,
                sql: "SELECT count(*) FROM sqlite_master WHERE type='index' AND name LIKE 'index_%'"
            )
            #expect((indexCount ?? 0) >= 10, "索引数量不足")

            // 外键级联抽查：chapters.bookUrl → books.bookUrl
            let fkCount = try Int.fetchOne(
                db,
                sql: "SELECT count(*) FROM pragma_foreign_key_list('chapters') WHERE \"table\"='books' AND on_delete='CASCADE'"
            )
            #expect(fkCount == 1, "chapters→books 外键级联缺失")
        }
    }

    @Test func migrationIsIdempotent() throws {
        let app = try AppDatabase.inMemory()
        // 再次执行同一迁移链不应抛错（迁移已记录）
        #expect(throws: Never.self) {
            try AppDatabase.migrator.migrate(app.dbQueue)
        }
    }

    @Test func booksTableStructure() throws {
        let app = try AppDatabase.inMemory()
        try app.dbQueue.read { db in
            let columns = try db.columns(in: "books")
            let names = Set(columns.map(\.name))
            for expected in ["bookUrl", "tocUrl", "name", "author", "type", "group",
                             "durChapterIndex", "durChapterPos", "readConfig", "variable"] {
                #expect(names.contains(expected), "books 缺少列 \(expected)")
            }
            // 主键
            let pk = try db.primaryKey("books")
            #expect(pk.columns == ["bookUrl"])
        }
    }

    /// v2 迁移：bookmarks 表应含 bookUrl 列（删除书籍级联清理书签用）
    @Test func bookmarksHasBookUrlColumn() throws {
        let app = try AppDatabase.inMemory()
        try app.dbQueue.read { db in
            let columns = try db.columns(in: "bookmarks")
            let names = Set(columns.map(\.name))
            #expect(names.contains("bookUrl"), "bookmarks 缺少 bookUrl 列（v2 迁移）")
        }
        // 幂等：重复执行迁移链不报错（v2 含列存在检查）
        #expect(throws: Never.self) {
            try AppDatabase.migrator.migrate(app.dbQueue)
        }
    }
}
