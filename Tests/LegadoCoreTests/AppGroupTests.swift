import Testing
import Foundation
import GRDB
@testable import LegadoCore

/// App Group 共享容器与最近阅读（AppGroup）
struct AppGroupTests {

    @Test func sharedDatabaseURLEndsWithLegadoDB() {
        // 测试进程无 App Group 容器 → 回退 Application Support
        let url = AppGroup.sharedDatabaseURL()
        #expect(url.lastPathComponent == "legado.db")
    }

    @Test func migrationSnapshotsCommittedWALAndKeepsLegacyBackup() throws {
        let paths = try MigrationPaths()
        defer { paths.remove() }
        let legacy = try makeDatabase(at: paths.legacy)
        try checkpoint(legacy)
        let mainBefore = try Data(contentsOf: paths.legacy)
        try addBook("WAL 中的旧书", to: legacy)
        #expect(try Data(contentsOf: paths.legacy) == mainBefore)
        let wal = URL(fileURLWithPath: paths.legacy.path + "-wal")
        let walBefore = try Data(contentsOf: wal)
        #expect(!walBefore.isEmpty)

        try AppGroup.migrateDatabase(from: paths.legacy, to: paths.target)

        #expect(AppGroup.recentReading(databaseURL: paths.target).bookName == "WAL 中的旧书")
        #expect(try Data(contentsOf: paths.legacy) == mainBefore)
        #expect(try Data(contentsOf: wal) == walBefore)
        #expect(try bookNames(in: legacy.dbQueue) == ["WAL 中的旧书"])
        let installed = try readOnlyQueue(at: paths.target)
        #expect(try installed.read { try String.fetchOne($0, sql: "PRAGMA quick_check") } == "ok")
        #expect(try installed.read { try String.fetchAll($0, sql: "SELECT identifier FROM grdb_migrations ORDER BY identifier") }
            == ["v1", "v2", "v3", "v4"])
        #expect(try migrationTemporaryFiles(in: paths).isEmpty)
    }

    @Test func widgetFirstReadCannotCreateDatabaseOrBlockLegacyMigration() throws {
        let paths = try MigrationPaths()
        defer { paths.remove() }
        let legacy = try makeDatabase(at: paths.legacy)
        try addBook("升级前的书", to: legacy)
        try FileManager.default.createDirectory(at: paths.target.deletingLastPathComponent(), withIntermediateDirectories: true)

        #expect(AppGroup.recentReading(databaseURL: paths.target).bookName == nil)
        #expect(AppGroup.coverURL(forBook: "https://book", databaseURL: paths.target) == nil)
        #expect(!FileManager.default.fileExists(atPath: paths.target.path))

        try AppGroup.migrateLegacyDatabase(fileManager: paths.fileManager())

        #expect(AppGroup.recentReading(databaseURL: paths.target).bookName == "升级前的书")
        #expect(try bookNames(in: legacy.dbQueue) == ["升级前的书"])
    }

    @Test(arguments: ["zero-byte", "empty-sqlite", "empty-wal", "migration-metadata"])
    func existingUninitializedTargetIsRepaired(_ state: String) throws {
        let paths = try MigrationPaths()
        defer { paths.remove() }
        let legacy = try makeDatabase(at: paths.legacy)
        try addBook("应恢复的书", to: legacy)
        try FileManager.default.createDirectory(at: paths.target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if state == "zero-byte" {
            try Data().write(to: paths.target)
        } else {
            let empty = try DatabaseQueue(path: paths.target.path)
            try empty.writeWithoutTransaction { db in
                try db.execute(sql: "PRAGMA user_version = 1")
                if state == "empty-wal" {
                    _ = try String.fetchOne(db, sql: "PRAGMA journal_mode = WAL")
                } else if state == "migration-metadata" {
                    try db.execute(sql: "CREATE TABLE grdb_migrations (identifier TEXT PRIMARY KEY NOT NULL)")
                }
            }
            try empty.close()
        }

        try AppGroup.migrateLegacyDatabase(fileManager: paths.fileManager())

        #expect(AppGroup.recentReading(databaseURL: paths.target).bookName == "应恢复的书")
        #expect(try bookNames(in: legacy.dbQueue) == ["应恢复的书"])
    }

    @Test(arguments: [false, true])
    func initializedTargetIsNeverOverwritten(_ hasBooks: Bool) throws {
        let paths = try MigrationPaths()
        defer { paths.remove() }
        let legacy = try makeDatabase(at: paths.legacy)
        try addBook("旧库", to: legacy)
        let target = try makeDatabase(at: paths.target)
        if hasBooks { try addBook("共享库", to: target) }

        try AppGroup.migrateDatabase(from: paths.legacy, to: paths.target)

        #expect(try bookNames(in: target.dbQueue) == (hasBooks ? ["共享库"] : []))
        #expect(AppGroup.recentReading(databaseURL: paths.target).bookName == (hasBooks ? "共享库" : nil))
        #expect(try bookNames(in: legacy.dbQueue) == ["旧库"])
    }

    @Test func targetWithoutBooksButWithOtherUserDataIsProtected() throws {
        let paths = try MigrationPaths()
        defer { paths.remove() }
        let legacy = try makeDatabase(at: paths.legacy)
        try addBook("旧库", to: legacy)
        try FileManager.default.createDirectory(at: paths.target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let target = try DatabaseQueue(path: paths.target.path)
        try target.write {
            try $0.execute(sql: "CREATE TABLE notes (text TEXT); INSERT INTO notes VALUES ('不可覆盖')")
        }

        #expect(throws: (any Error).self) {
            try AppGroup.migrateDatabase(from: paths.legacy, to: paths.target)
        }

        #expect(try target.read { try String.fetchAll($0, sql: "SELECT text FROM notes") } == ["不可覆盖"])
        #expect(try bookNames(in: legacy.dbQueue) == ["旧库"])
    }

    @Test(arguments: ["legacy", "target"])
    func booksTableWithoutRequiredColumnsIsRejected(_ invalidLocation: String) throws {
        let paths = try MigrationPaths()
        defer { paths.remove() }
        if invalidLocation == "target" {
            let legacy = try makeDatabase(at: paths.legacy)
            try addBook("旧库", to: legacy)
            try legacy.dbQueue.close()
        }
        let invalid = invalidLocation == "legacy" ? paths.legacy : paths.target
        try FileManager.default.createDirectory(at: invalid.deletingLastPathComponent(), withIntermediateDirectories: true)
        let malformed = try DatabaseQueue(path: invalid.path)
        try malformed.write {
            try $0.execute(sql: "CREATE TABLE books (id INTEGER PRIMARY KEY, name TEXT); INSERT INTO books VALUES (1, '不能覆盖')")
        }
        try malformed.close()
        let before = try Data(contentsOf: invalid)

        #expect(throws: (any Error).self) {
            try AppGroup.migrateDatabase(from: paths.legacy, to: paths.target)
        }

        #expect(try Data(contentsOf: invalid) == before)
        if invalidLocation == "legacy" {
            #expect(!FileManager.default.fileExists(atPath: paths.target.path))
        }
    }

    @Test func oldBooksSchemaWithRequiredColumnsCanMigrate() throws {
        let paths = try MigrationPaths()
        defer { paths.remove() }
        try FileManager.default.createDirectory(at: paths.legacy.deletingLastPathComponent(), withIntermediateDirectories: true)
        let legacy = try DatabaseQueue(path: paths.legacy.path)
        try legacy.write {
            try $0.execute(sql: "CREATE TABLE books (bookUrl TEXT PRIMARY KEY, name TEXT); INSERT INTO books VALUES ('old', '老版本书籍')")
        }
        try legacy.close()

        try AppGroup.migrateDatabase(from: paths.legacy, to: paths.target)

        let installed = try readOnlyQueue(at: paths.target)
        #expect(try bookNames(in: installed) == ["老版本书籍"])
        #expect(FileManager.default.fileExists(atPath: paths.legacy.path))
    }

    @Test func closedWALLegacyDatabaseCanMigrate() throws {
        let paths = try MigrationPaths()
        defer { paths.remove() }
        let legacy = try makeDatabase(at: paths.legacy)
        try addBook("已关闭的 WAL 库", to: legacy)
        try legacy.dbQueue.close()

        try AppGroup.migrateDatabase(from: paths.legacy, to: paths.target)

        #expect(AppGroup.recentReading(databaseURL: paths.target).bookName == "已关闭的 WAL 库")
    }

    @Test func invalidLegacyThrowsWithoutInstallingEmptyTarget() throws {
        let paths = try MigrationPaths()
        defer { paths.remove() }
        try FileManager.default.createDirectory(at: paths.legacy.deletingLastPathComponent(), withIntermediateDirectories: true)
        let emptyLegacy = try DatabaseQueue(path: paths.legacy.path)
        try emptyLegacy.writeWithoutTransaction { try $0.execute(sql: "PRAGMA user_version = 1") }
        try emptyLegacy.close()
        let before = try Data(contentsOf: paths.legacy)

        #expect(throws: (any Error).self) {
            try AppGroup.migrateLegacyDatabase(fileManager: paths.fileManager())
        }

        #expect(try Data(contentsOf: paths.legacy) == before)
        #expect(!FileManager.default.fileExists(atPath: paths.target.path))
    }

    @Test func corruptTargetThrowsAndKeepsBothOriginalFiles() throws {
        let paths = try MigrationPaths()
        defer { paths.remove() }
        let legacy = try makeDatabase(at: paths.legacy)
        try addBook("旧库", to: legacy)
        try FileManager.default.createDirectory(at: paths.target.deletingLastPathComponent(), withIntermediateDirectories: true)
        // 损坏目标必须失败关闭，不能被当成可覆盖的空库。
        let corrupt = Data("not a SQLite database".utf8)
        try corrupt.write(to: paths.target)

        #expect(throws: (any Error).self) {
            try AppGroup.migrateLegacyDatabase(fileManager: paths.fileManager())
        }

        #expect(try Data(contentsOf: paths.target) == corrupt)
        #expect(try bookNames(in: legacy.dbQueue) == ["旧库"])
    }

    @Test(arguments: [false, true])
    func installationFailureKeepsLegacyMainAndWALAndAllowsRetry(_ existingEmptyTarget: Bool) throws {
        let paths = try MigrationPaths()
        defer { paths.remove() }
        let legacy = try makeDatabase(at: paths.legacy)
        try checkpoint(legacy)
        try addBook("不能丢失的 WAL 内容", to: legacy)
        let mainBefore = try Data(contentsOf: paths.legacy)
        let wal = URL(fileURLWithPath: paths.legacy.path + "-wal")
        let walBefore = try Data(contentsOf: wal)
        try FileManager.default.createDirectory(at: paths.target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if existingEmptyTarget { try Data().write(to: paths.target) }

        #expect(throws: (any Error).self) {
            try AppGroup.migrateLegacyDatabase(fileManager: paths.fileManager(failInstallation: true))
        }

        #expect(try Data(contentsOf: paths.legacy) == mainBefore)
        #expect(try Data(contentsOf: wal) == walBefore)
        #expect(try bookNames(in: legacy.dbQueue) == ["不能丢失的 WAL 内容"])
        #expect(try migrationTemporaryFiles(in: paths).isEmpty)
        if existingEmptyTarget {
            #expect(try Data(contentsOf: paths.target).isEmpty)
        } else {
            #expect(!FileManager.default.fileExists(atPath: paths.target.path))
        }

        try AppGroup.migrateLegacyDatabase(fileManager: paths.fileManager())
        #expect(AppGroup.recentReading(databaseURL: paths.target).bookName == "不能丢失的 WAL 内容")
    }

    @Test func targetDirectoryFailureIsThrownAndLegacyRetained() throws {
        let paths = try MigrationPaths()
        defer { paths.remove() }
        let legacy = try makeDatabase(at: paths.legacy)
        try addBook("旧库", to: legacy)
        let parent = paths.target.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("blocking file".utf8).write(to: parent)

        #expect(throws: (any Error).self) {
            try AppGroup.migrateLegacyDatabase(fileManager: paths.fileManager())
        }

        #expect(try bookNames(in: legacy.dbQueue) == ["旧库"])
        #expect(try String(contentsOf: parent, encoding: .utf8) == "blocking file")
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
        #expect(!fm.fileExists(atPath: dbURL.path))
        #expect(!fm.fileExists(atPath: dbURL.path + "-wal"))
        #expect(!fm.fileExists(atPath: dbURL.path + "-shm"))
    }

    @Test func coverLookupCannotCreateMissingDatabase() throws {
        let paths = try MigrationPaths()
        defer { paths.remove() }
        try FileManager.default.createDirectory(at: paths.target.deletingLastPathComponent(), withIntermediateDirectories: true)

        #expect(AppGroup.coverURL(forBook: "https://book", databaseURL: paths.target) == nil)
        #expect(!FileManager.default.fileExists(atPath: paths.target.path))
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
        // 主连接保持打开，Widget 独立连接必须读取 WAL 中的最新已提交进度。
        let reading = AppGroup.recentReading(databaseURL: dbURL)
        #expect(reading.bookName == "新书")
        #expect(reading.chapterTitle == "第三章")
        #expect(reading.progressText == "第 3 / 10 章")
        #expect(reading.bookUrl == "https://b/book")
    }

    private func makeDatabase(at url: URL) throws -> AppDatabase {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return try AppDatabase.open(at: url.path)
    }

    private func addBook(_ name: String, to app: AppDatabase) throws {
        try app.dbQueue.write {
            try $0.execute(sql: """
                INSERT INTO books (bookUrl, name, durChapterTitle, durChapterIndex, totalChapterNum, durChapterTime, coverUrl)
                VALUES ('https://book', ?, '第三章', 2, 10, 500, 'https://cover')
                """, arguments: [name])
        }
    }

    private func checkpoint(_ app: AppDatabase) throws {
        try app.dbQueue.writeWithoutTransaction {
            try $0.execute(sql: "PRAGMA wal_autocheckpoint = 0")
            _ = try Row.fetchOne($0, sql: "PRAGMA wal_checkpoint(TRUNCATE)")
        }
    }

    private func readOnlyQueue(at url: URL) throws -> DatabaseQueue {
        var configuration = Configuration()
        configuration.readonly = true
        return try DatabaseQueue(path: url.path, configuration: configuration)
    }

    private func bookNames(in queue: DatabaseQueue) throws -> [String] {
        try queue.read { try String.fetchAll($0, sql: "SELECT name FROM books ORDER BY name") }
    }

    private func migrationTemporaryFiles(in paths: MigrationPaths) throws -> [String] {
        guard FileManager.default.fileExists(atPath: paths.target.deletingLastPathComponent().path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: paths.target.deletingLastPathComponent().path)
            .filter { $0.contains("migration-") }
    }
}

private struct MigrationPaths {
    let root: URL
    let legacy: URL
    let target: URL
    let group: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("appgroup-\(UUID().uuidString)")
        legacy = root.appendingPathComponent("legacy/legado.db")
        group = root.appendingPathComponent("group")
        target = group.appendingPathComponent("Library/Application Support/legado.db")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func remove() { try? FileManager.default.removeItem(at: root) }

    func fileManager(failInstallation: Bool = false) -> MigrationFileManager {
        MigrationFileManager(paths: self, failInstallation: failInstallation)
    }
}

/// 只在文件安装边界注入失败；SQLite 源库、WAL、快照读写及其他文件操作均为真实实现。
private final class MigrationFileManager: FileManager, @unchecked Sendable {
    private let paths: MigrationPaths
    private let failInstallation: Bool

    init(paths: MigrationPaths, failInstallation: Bool) {
        self.paths = paths
        self.failInstallation = failInstallation
        super.init()
    }

    override func containerURL(forSecurityApplicationGroupIdentifier groupIdentifier: String) -> URL? {
        paths.group
    }

    override func urls(for directory: SearchPathDirectory, in domainMask: SearchPathDomainMask) -> [URL] {
        [paths.legacy.deletingLastPathComponent()]
    }

    override func moveItem(at srcURL: URL, to dstURL: URL) throws {
        if failInstallation && dstURL == paths.target { throw CocoaError(.fileWriteNoPermission) }
        try super.moveItem(at: srcURL, to: dstURL)
    }

    override func replaceItem(at originalItemURL: URL, withItemAt newItemURL: URL,
                              backupItemName: String?, options: ItemReplacementOptions,
                              resultingItemURL: AutoreleasingUnsafeMutablePointer<NSURL?>?) throws {
        if failInstallation && originalItemURL == paths.target { throw CocoaError(.fileWriteNoPermission) }
        try super.replaceItem(at: originalItemURL, withItemAt: newItemURL, backupItemName: backupItemName,
                              options: options, resultingItemURL: resultingItemURL)
    }
}
