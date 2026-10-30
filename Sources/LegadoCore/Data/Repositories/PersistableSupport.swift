import Foundation
import GRDB

/// GRDB 的 `MutablePersistableRecord.insert/upsert/save` 是 mutating 方法，
/// 这里提供非 mutating 包装（拷贝后执行），便于在 Repository 的 `let` 参数上调用。
extension MutablePersistableRecord {
    func grdbInsert(_ db: Database, onConflict: Database.ConflictResolution? = nil) throws {
        var copy = self
        try copy.insert(db, onConflict: onConflict)
    }

    func grdbUpsert(_ db: Database) throws {
        var copy = self
        try copy.upsert(db)
    }

    func grdbSave(_ db: Database) throws {
        var copy = self
        try copy.save(db)
    }
}
