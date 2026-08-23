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

    /// 共享数据库目录名（App Group 容器内）
    private static let dbSubpath = "Library/Application Support/legado.db"

    /// 共享数据库 URL：App Group 容器优先；容器不可用时回退 Application Support（测试/异常环境）。
    public static func sharedDatabaseURL(fileManager: FileManager = .default) -> URL {
        if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: id) {
            let dir = groupURL.appendingPathComponent("Library/Application Support", isDirectory: true)
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir.appendingPathComponent("legado.db")
        }
        return fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("legado.db")
    }

    /// 旧路径（App Group 引入前的 Application Support/legado.db）
    public static func legacyDatabaseURL(fileManager: FileManager = .default) -> URL {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("legado.db")
    }

    /// 迁移旧库到共享容器：App Group 无库而旧路径有 → 移动主文件与伴随文件（-wal/-shm）。
    /// 在 App 启动时调用一次。
    public static func migrateLegacyDatabase(fileManager: FileManager = .default) {
        guard let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: id) else { return }
        let dir = groupURL.appendingPathComponent("Library/Application Support", isDirectory: true)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent("legado.db")
        guard !fileManager.fileExists(atPath: target.path) else { return }
        let legacy = legacyDatabaseURL(fileManager: fileManager)
        guard fileManager.fileExists(atPath: legacy.path) else { return }
        migrateDatabase(from: legacy, to: target, fileManager: fileManager)
    }

    /// 迁移核心（可测）：把 from 及其 -wal/-shm 移动到 to。
    public static func migrateDatabase(from legacy: URL, to target: URL, fileManager: FileManager = .default) {
        for suffix in ["", "-wal", "-shm"] {
            let src = URL(fileURLWithPath: legacy.path + suffix)
            let dst = URL(fileURLWithPath: target.path + suffix)
            if fileManager.fileExists(atPath: src.path) {
                try? fileManager.moveItem(at: src, to: dst)
            }
        }
    }

    /// 最近阅读（Widget 用）：只读查询共享库最近一本有进度的书。
    /// 不做迁移/建表（表不存在返回空态）；主 App 负责 schema 维护。
    public static func recentReading(databaseURL: URL? = nil) -> RecentReading {
        let url = databaseURL ?? sharedDatabaseURL()
        guard let queue = try? DatabaseQueue(path: url.path),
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
        let url = databaseURL ?? sharedDatabaseURL()
        guard let queue = try? DatabaseQueue(path: url.path) else { return nil }
        return try? queue.read { db in
            try String.fetchOne(
                db,
                sql: "SELECT NULLIF(coverUrl, '') FROM books WHERE bookUrl = ?",
                arguments: [bookUrl]
            )
        }
    }
}
