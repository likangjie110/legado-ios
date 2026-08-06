import Foundation
import GRDB

/// 备份与恢复（v1：JSON 格式导出核心表；Android AES zip 兼容留待后续）。
/// 等价 Android Backup 的语义：全量导出 → 可恢复。
public enum BackupManager {

    /// 导出核心表为 JSON
    public static func export(database: AppDatabase) throws -> Data {
        struct BackupPayload: Encodable {
            var version = 1
            var exportedAt: TimeInterval = Date().timeIntervalSince1970
            var books: [Book]
            var chapters: [Chapter]
            var bookSources: [BookSource]
            var bookGroups: [BookGroup]
        }
        let payload = try database.dbQueue.read { db in
            BackupPayload(
                books: try Book.fetchAll(db),
                chapters: try Chapter.fetchAll(db),
                bookSources: try BookSource.fetchAll(db),
                bookGroups: try BookGroup.fetchAll(db)
            )
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(payload)
    }

    /// 导入备份（按主键 upsert），返回导入的书籍数
    public static func importBackup(data: Data, database: AppDatabase) throws -> Int {
        struct BackupPayload: Decodable {
            var books: [Book]
            var chapters: [Chapter]
            var bookSources: [BookSource]
            var bookGroups: [BookGroup]
        }
        let payload = try JSONDecoder().decode(BackupPayload.self, from: data)
        try database.dbQueue.write { db in
            for group in payload.bookGroups {
                try group.grdbUpsert(db)
            }
            for source in payload.bookSources {
                try source.grdbUpsert(db)
            }
            for book in payload.books {
                try book.grdbUpsert(db)
            }
            for chapter in payload.chapters {
                try chapter.grdbInsert(db, onConflict: .replace)
            }
        }
        return payload.books.count
    }
}
