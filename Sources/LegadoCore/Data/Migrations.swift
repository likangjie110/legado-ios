import Foundation
import GRDB

extension AppDatabase {
    /// 数据库迁移链。
    ///
    /// v1：从 Android Room schema v89（`app/schemas/io.legado.app.data.AppDatabase/89.json`）
    /// 生成的 `schema-v1.sql` 建全部表/索引/视图。
    /// 新 App 不移植 Android 89 版历史迁移；Android → iOS 数据迁移走备份 zip 恢复（P5）。
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        // 开发构建也不能因旧 schema 指纹不同而清空用户数据；升级只能由增量迁移完成。
        migrator.registerMigration("v1") { db in
            guard let url = Bundle.module.url(forResource: "schema-v1", withExtension: "sql"),
                  let sql = try? String(contentsOf: url, encoding: .utf8) else {
                throw MigrationError.missingSchemaResource
            }
            try db.execute(sql: sql)
        }
        // v2：书签增加 bookUrl 列（删除书籍时精确级联清理书签；旧库升级补列，新库也统一走此迁移）
        migrator.registerMigration("v2") { db in
            let columns = try db.columns(in: "bookmarks")
            if !columns.contains(where: { $0.name == "bookUrl" }) {
                try db.execute(sql: "ALTER TABLE bookmarks ADD COLUMN bookUrl TEXT")
            }
        }
        // v3：书源增加 coverRule 列（封面规则 v2；旧库升级补列，新库也统一走此迁移）
        migrator.registerMigration("v3") { db in
            let columns = try db.columns(in: "book_sources")
            if !columns.contains(where: { $0.name == "coverRule" }) {
                try db.execute(sql: "ALTER TABLE book_sources ADD COLUMN coverRule TEXT")
            }
        }
        // Share 导入收据与业务记录同事务，防止文件删除失败或进程退出后重复导入。
        migrator.registerMigration("v4") { db in
            try db.execute(sql: "CREATE TABLE IF NOT EXISTS share_import_receipts (key TEXT PRIMARY KEY NOT NULL)")
        }
        return migrator
    }

    enum MigrationError: Error {
        case missingSchemaResource
    }
}
