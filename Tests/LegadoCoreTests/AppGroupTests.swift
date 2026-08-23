import Testing
import Foundation
@testable import LegadoCore

/// App Group 共享容器与最近阅读（AppGroup）
struct AppGroupTests {

    @Test func sharedDatabaseURLEndsWithLegadoDB() {
        // 测试进程无 App Group 容器 → 回退 Application Support
        let url = AppGroup.sharedDatabaseURL()
        #expect(url.lastPathComponent == "legado.db")
    }

    @Test func migrateMovesDatabaseAndSidecars() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("wg-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let from = dir.appendingPathComponent("old/legado.db")
        let to = dir.appendingPathComponent("new/legado.db")
        try fm.createDirectory(at: from.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("db".utf8).write(to: from)
        try Data("wal".utf8).write(to: URL(fileURLWithPath: from.path + "-wal"))
        try Data("shm".utf8).write(to: URL(fileURLWithPath: from.path + "-shm"))

        AppGroup.migrateDatabase(from: from, to: to, fileManager: fm)
        #expect(!fm.fileExists(atPath: from.path))
        #expect(fm.fileExists(atPath: to.path))
        #expect(fm.fileExists(atPath: to.path + "-wal"))
        #expect(fm.fileExists(atPath: to.path + "-shm"))
    }

    @Test func migrateKeepsExistingTarget() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("wg-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let from = dir.appendingPathComponent("legado.db")
        let to = dir.appendingPathComponent("target.db")
        try Data("from".utf8).write(to: from)
        try Data("existing".utf8).write(to: to)

        AppGroup.migrateDatabase(from: from, to: to, fileManager: fm)
        // 目标已存在时不覆盖，源保留
        #expect(try String(contentsOf: to, encoding: .utf8) == "existing")
        #expect(fm.fileExists(atPath: from.path))
    }

    @Test func recentReadingEmptyWithoutTable() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("wg-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("empty.db")
        // 未建表 → 空态（不抛错）
        let reading = AppGroup.recentReading(databaseURL: dbURL)
        #expect(reading.bookName == nil)
        #expect(reading.bookUrl == nil)
    }

    @Test func recentReadingReturnsLatestProgress() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("wg-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("test.db")

        // 建库 + 建表 + 存两本书（一本有进度、一本无）
        let app = try AppDatabase.open(at: dbURL.path)
        try app.dbQueue.write { db in
            try db.execute(sql: """
                CREATE TABLE IF NOT EXISTS books (
                    bookUrl TEXT PRIMARY KEY NOT NULL,
                    name TEXT NOT NULL,
                    durChapterTitle TEXT,
                    durChapterIndex INTEGER NOT NULL DEFAULT 0,
                    totalChapterNum INTEGER NOT NULL DEFAULT 0,
                    durChapterTime INTEGER NOT NULL DEFAULT 0,
                    tocUrl TEXT NOT NULL DEFAULT '',
                    origin TEXT NOT NULL DEFAULT '',
                    originName TEXT NOT NULL DEFAULT '',
                    author TEXT NOT NULL DEFAULT '',
                    latestChapterTime INTEGER NOT NULL DEFAULT 0,
                    lastCheckTime INTEGER NOT NULL DEFAULT 0,
                    lastCheckCount INTEGER NOT NULL DEFAULT 0,
                    durVolumeIndex INTEGER NOT NULL DEFAULT 0,
                    chapterInVolumeIndex INTEGER NOT NULL DEFAULT 0,
                    durChapterPos INTEGER NOT NULL DEFAULT 0,
                    canUpdate INTEGER NOT NULL DEFAULT 1,
                    "order" INTEGER NOT NULL DEFAULT 0,
                    originOrder INTEGER NOT NULL DEFAULT 0,
                    syncTime INTEGER NOT NULL DEFAULT 0
                )
                """)
            try db.execute(sql: """
                INSERT INTO books (bookUrl, name, durChapterIndex, totalChapterNum, durChapterTime)
                VALUES ('https://a/book', '旧书', 0, 0, 100)
                """)
            try db.execute(sql: """
                INSERT INTO books (bookUrl, name, durChapterTitle, durChapterIndex, totalChapterNum, durChapterTime)
                VALUES ('https://b/book', '新书', '第三章', 2, 10, 500)
                """)
        }
        // 关闭主连接后再查询（模拟 Widget 独立进程读取）
        let reading = AppGroup.recentReading(databaseURL: dbURL)
        #expect(reading.bookName == "新书")
        #expect(reading.chapterTitle == "第三章")
        #expect(reading.progressText == "第 3 / 10 章")
        #expect(reading.bookUrl == "https://b/book")
    }
}
