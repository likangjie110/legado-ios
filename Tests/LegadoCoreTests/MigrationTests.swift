import Testing
import Foundation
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

    /// 旧库升级：v1 schema 建库（bookmarks 无 bookUrl）→ 新版本打开后数据保留、v2/v3 补列完成
    @Test func upgradingFromV1KeepsDataAndAddsColumns() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("legacy-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("legado.db").path

        let sql = try schemaV1SQL()
        let legacyQueue = try DatabaseQueue(path: path)
        // 模拟旧版本 App：当时只有 v1 迁移
        var v1Migrator = DatabaseMigrator()
        v1Migrator.registerMigration("v1") { db in
            try db.execute(sql: sql)
        }
        try v1Migrator.migrate(legacyQueue)
        try legacyQueue.read { db in
            let bookmarks = try db.columns(in: "bookmarks")
            let sources = try db.columns(in: "book_sources")
            #expect(!bookmarks.contains(where: { $0.name == "bookUrl" }))
            #expect(!sources.contains(where: { $0.name == "coverRule" }))
        }
        try legacyQueue.write { db in
            try db.execute(sql: """
                INSERT INTO book_sources (bookSourceUrl, bookSourceName, bookSourceType,
                                          lastUpdateTime, respondTime, weight)
                VALUES ('https://old-source', '旧源', 0, 0, 0, 0)
                """)
            try db.execute(sql: """
                INSERT INTO books (bookUrl, name) VALUES ('https://old.example.com/book', '旧书')
                """)
            try db.execute(sql: """
                INSERT INTO bookmarks (time, bookName, bookAuthor, chapterIndex, chapterPos,
                                       chapterName, bookText, content)
                VALUES (1, '旧书', '', 0, 0, '第一章', '', '')
                """)
        }
        try legacyQueue.close()

        // 新版本打开：完整迁移链（v1 幂等执行 + v2/v3 补列）
        let upgraded = try AppDatabase.open(at: path)
        try upgraded.dbQueue.read { db in
            let bookmarkColumns = Set(try db.columns(in: "bookmarks").map(\.name))
            #expect(bookmarkColumns.contains("bookUrl"), "旧库升级后 bookmarks 缺少 bookUrl（v2）")
            let sourceColumns = Set(try db.columns(in: "book_sources").map(\.name))
            #expect(sourceColumns.contains("coverRule"), "旧库升级后 book_sources 缺少 coverRule（v3）")
            let name = try String.fetchOne(db, sql: "SELECT name FROM books WHERE bookUrl = 'https://old.example.com/book'")
            #expect(name == "旧书", "旧库书籍数据丢失")
            let bookmarkCount = try Int.fetchOne(db, sql: "SELECT count(*) FROM bookmarks")
            #expect(bookmarkCount == 1, "旧库书签数据丢失")
            #expect(try String.fetchOne(db, sql: "SELECT bookSourceName FROM book_sources WHERE bookSourceUrl = 'https://old-source'") == "旧源")
            #expect(try db.tableExists("share_import_receipts"))
        }
    }

    /// 冻结的历史夹具独立于现行 schema，不能提前包含迁移待增加的列。
    private func schemaV1SQL() throws -> String {
        let testFile = URL(fileURLWithPath: #filePath)
        // Tests/LegadoCoreTests/MigrationTests.swift → Tests/LegadoCoreTests → Tests → 仓库根
        let repoRoot = testFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = repoRoot.appendingPathComponent("Tests/Fixtures/legacy-v1.sql")
        return try String(contentsOf: url, encoding: .utf8)
    }
}
