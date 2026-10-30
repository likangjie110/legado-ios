import Foundation
import GRDB

/// 最近阅读（Widget 展示用，纯数据）。
public struct RecentReading: Equatable {
    public let bookName: String?
    public let chapterTitle: String?
    public let progressText: String?
    public let bookUrl: String?

    public init(bookName: String?, chapterTitle: String?, progressText: String?, bookUrl: String?) {
        self.bookName = bookName
        self.chapterTitle = chapterTitle
        self.progressText = progressText
        self.bookUrl = bookUrl
    }
}

/// App Group 常量与共享数据库路径（主 App 与 Widget 共用）。
/// 模拟器上无需开发者账号签名即可使用任意 App Group ID；真机需在开发者账号开启该 group。
public enum AppGroup {
    /// App Group ID（主 App 与 Widget 的 entitlements 中一致）
    public static let id = "group.io.legado.app"

    private static let migrationLock = NSLock()

    /// 共享数据库 URL：App Group 容器优先；容器不可用时回退 Application Support（测试/异常环境）。
    public static func sharedDatabaseURL(fileManager: FileManager = .default) -> URL {
        let url = databaseLocation(fileManager: fileManager)
        try? fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return url
    }

    /// Widget 仅解析路径，不创建主 App 尚未初始化的目录或数据库。
    private static func databaseLocation(fileManager: FileManager = .default) -> URL {
        if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: id) {
            return groupURL.appendingPathComponent("Library/Application Support/legado.db")
        }
        return legacyDatabaseURL(fileManager: fileManager)
    }

    /// 旧路径（App Group 引入前的 Application Support/legado.db）
    public static func legacyDatabaseURL(fileManager: FileManager = .default) -> URL {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("legado.db")
    }

    /// 启动打开共享库前迁移：缺失/未初始化目标使用旧库快照，合法 books 目标保留。
    /// 错误必须交给 App 启动处理；不能在失败后继续初始化空库。
    public static func migrateLegacyDatabase(fileManager: FileManager = .default) throws {
        guard let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: id) else { return }
        let target = groupURL.appendingPathComponent("Library/Application Support/legado.db")
        try migrateDatabase(from: legacyDatabaseURL(fileManager: fileManager), to: target, fileManager: fileManager)
    }

    /// SQLite backup 读取含已提交 WAL 的一致快照，临时库独立完整后才原子安装。
    /// 旧库及其伴随文件始终保留为备份，不存在先搬 main 再搬 WAL 的中断窗口。
    public static func migrateDatabase(from legacy: URL, to target: URL,
                                       fileManager: FileManager = .default) throws {
        migrationLock.lock()
        defer { migrationLock.unlock() }
        guard legacy.standardizedFileURL.resolvingSymlinksInPath()
                != target.standardizedFileURL.resolvingSymlinksInPath(),
              fileManager.fileExists(atPath: legacy.path) else { return }
        guard try !hasInitializedDatabase(at: target, fileManager: fileManager) else { return }

        let source = try readOnlyQueue(at: legacy)
        defer { try? source.close() }
        try validateLegacyDatabase(source)
        let directory = target.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appendingPathComponent(".legado-migration-\(UUID().uuidString).db")
        defer {
            for suffix in ["", "-wal", "-shm", "-journal"] {
                try? fileManager.removeItem(at: URL(fileURLWithPath: temporary.path + suffix))
            }
        }
        let snapshot = try DatabaseQueue(path: temporary.path)
        defer { try? snapshot.close() }
        try source.backup(to: snapshot)
        // 快照须脱离 WAL 才能作为一个文件安装；切换 journal mode 会完成必要的 checkpoint。
        try snapshot.writeWithoutTransaction { db in
            guard try String.fetchOne(db, sql: "PRAGMA journal_mode = DELETE") == "delete" else {
                throw MigrationError.incompleteSnapshot
            }
        }
        try validateLegacyDatabase(snapshot)
        try snapshot.close()

        // 快照生成期间若已有目标库完成初始化，保留该库，不覆盖其任何业务数据。
        guard try !hasInitializedDatabase(at: target, fileManager: fileManager) else { return }
        // 仅未初始化目标允许清理 sidecar；快照和旧库仍完整，清理/安装失败都可安全重试。
        for suffix in ["-wal", "-shm", "-journal"] {
            let sidecar = URL(fileURLWithPath: target.path + suffix)
            if fileManager.fileExists(atPath: sidecar.path) { try fileManager.removeItem(at: sidecar) }
        }
        if fileManager.fileExists(atPath: target.path) {
            _ = try fileManager.replaceItemAt(target, withItemAt: temporary, options: .usingNewMetadataOnly)
        } else {
            // 临时文件与目标在同目录/同卷，move 是完整快照的安装边界。
            try fileManager.moveItem(at: temporary, to: target)
        }
    }

    /// 仅合法 books 表算已初始化；无业务 schema 的空库可修复，其余不一致目标抛错。
    private static func hasInitializedDatabase(at url: URL, fileManager: FileManager) throws -> Bool {
        guard fileManager.fileExists(atPath: url.path) else { return false }
        let queue: DatabaseQueue
        do {
            queue = try readOnlyQueue(at: url)
        } catch let error as DatabaseError where error.resultCode == .SQLITE_CANTOPEN {
            // 空 WAL 库关闭后可能没有可读 WAL header，SQLite 只读打开会 CANTOPEN。
            // 仅启动迁移检查允许 SQLite 自行恢复/初始化 WAL；Widget 始终只用只读连接。
            var configuration = Configuration()
            configuration.busyMode = .timeout(1)
            queue = try DatabaseQueue(path: url.path, configuration: configuration)
        }
        defer { try? queue.close() }
        return try queue.read { db in
            if try db.tableExists("books") {
                guard try hasRequiredBookColumns(db) else { throw MigrationError.inconsistentTarget }
                return true
            }
            let objects = try String.fetchAll(db, sql: """
                SELECT name FROM sqlite_master
                WHERE name NOT LIKE 'sqlite_%' AND name <> 'grdb_migrations'
                """)
            guard objects.isEmpty else { throw MigrationError.inconsistentTarget }
            // 已有迁移记录但缺少业务 schema 是不一致状态，不能作为空目标覆盖。
            if try db.tableExists("grdb_migrations"),
               try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM grdb_migrations") != 0 {
                throw MigrationError.inconsistentTarget
            }
            return false
        }
    }

    private static func validateLegacyDatabase(_ queue: DatabaseQueue) throws {
        try queue.read { db in
            guard try db.tableExists("books"),
                  try hasRequiredBookColumns(db),
                  try String.fetchOne(db, sql: "PRAGMA quick_check") == "ok" else {
                throw MigrationError.invalidLegacyDatabase
            }
        }
    }

    private static func hasRequiredBookColumns(_ db: Database) throws -> Bool {
        let columns = Set(try db.columns(in: "books").map { $0.name.lowercased() })
        return columns.isSuperset(of: ["bookurl", "name"])
    }

    private static func readOnlyQueue(at url: URL) throws -> DatabaseQueue {
        var configuration = Configuration()
        configuration.readonly = true
        configuration.busyMode = .timeout(1)
        return try DatabaseQueue(path: url.path, configuration: configuration)
    }

    private enum MigrationError: LocalizedError {
        case invalidLegacyDatabase
        case inconsistentTarget
        case incompleteSnapshot

        var errorDescription: String? {
            switch self {
            case .invalidLegacyDatabase: return "旧数据库未初始化或已损坏，未迁移，原文件已保留"
            case .inconsistentTarget: return "共享数据库结构不完整或迁移状态不一致，原文件已保留"
            case .incompleteSnapshot: return "旧数据库快照未完成，原文件已保留"
            }
        }
    }

    /// 最近阅读（Widget 用）：只读查询共享库最近一本有进度的书。
    /// 不做迁移/建表（表不存在返回空态）；主 App 负责 schema 维护。
    public static func recentReading(databaseURL: URL? = nil) -> RecentReading {
        let url = databaseURL ?? databaseLocation()
        guard let queue = try? readOnlyQueue(at: url),
              let row = try? queue.read({ db in
                  try Row.fetchOne(db, sql: """
                      SELECT name, durChapterTitle, durChapterIndex, totalChapterNum, bookUrl
                      FROM books
                      WHERE durChapterTime > 0
                      ORDER BY durChapterTime DESC LIMIT 1
                  """)
              }) else {
            return RecentReading(bookName: nil, chapterTitle: nil, progressText: nil, bookUrl: nil)
        }
        let index = (row["durChapterIndex"] as? Int64) ?? 0
        let total = (row["totalChapterNum"] as? Int64) ?? 0
        let progress = total > 0 ? "第 \(index + 1) / \(total) 章" : nil
        return RecentReading(
            bookName: row["name"] as? String,
            chapterTitle: row["durChapterTitle"] as? String,
            progressText: progress,
            bookUrl: row["bookUrl"] as? String
        )
    }

    /// 指定书籍的封面 URL（Widget 用）：独立只读查询，不改变 `recentReading` 的返回结构。
    /// 表/列缺失或无可显示封面时返回 nil（不抛错）。
    public static func coverURL(forBook bookUrl: String?, databaseURL: URL? = nil) -> String? {
        guard let bookUrl, !bookUrl.isEmpty else { return nil }
        let url = databaseURL ?? databaseLocation()
        guard let queue = try? readOnlyQueue(at: url) else { return nil }
        return try? queue.read { db in
            try String.fetchOne(
                db,
                sql: "SELECT NULLIF(coverUrl, '') FROM books WHERE bookUrl = ?",
                arguments: [bookUrl]
            )
        }
    }
}
