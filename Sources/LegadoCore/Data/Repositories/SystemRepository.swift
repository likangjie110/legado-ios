import Foundation
import GRDB

/// 其余系统配置数据访问（对齐 Android `HttpTTSDao` / `TxtTocRuleDao` / `ReadRecordDao` /
/// `RuleSubDao` / `DictRuleDao` / `KeyboardAssistsDao` / `ServerDao`）。
public struct SystemRepository {
    public let db: DatabaseQueue

    public init(db: DatabaseQueue) {
        self.db = db
    }

    // MARK: - HttpTTS

    public func allTTS() throws -> [HttpTTS] {
        try db.read { db in
            try HttpTTS.order(Column("id")).fetchAll(db)
        }
    }

    public func saveTTS(_ tts: HttpTTS) throws {
        try db.write { db in
            try tts.grdbUpsert(db)
        }
    }

    public func deleteTTS(id: Int64) throws {
        try db.write { db in
            try HttpTTS.deleteOne(db, key: id)
        }
    }

    // MARK: - TxtTocRule

    public func allTxtTocRules() throws -> [TxtTocRule] {
        try db.read { db in
            try TxtTocRule.order(Column("serialNumber")).fetchAll(db)
        }
    }

    public func saveTxtTocRule(_ rule: TxtTocRule) throws {
        try db.write { db in
            try rule.grdbUpsert(db)
        }
    }

    // MARK: - ReadRecord

    public func saveReadRecord(_ record: ReadRecord) throws {
        try db.write { db in
            try record.grdbInsert(db, onConflict: .replace)
        }
    }

    public func readRecord(deviceId: String, bookName: String) throws -> ReadRecord? {
        try db.read { db in
            try ReadRecord
                .filter(Column("deviceId") == deviceId && Column("bookName") == bookName)
                .fetchOne(db)
        }
    }

    // MARK: - RuleSub

    public func allRuleSubs() throws -> [RuleSub] {
        try db.read { db in
            try RuleSub.order(Column("customOrder"), Column("id")).fetchAll(db)
        }
    }

    public func saveRuleSub(_ sub: RuleSub) throws {
        try db.write { db in
            try sub.grdbSave(db)
        }
    }

    // MARK: - DictRule

    public func enabledDictRules() throws -> [DictRule] {
        try db.read { db in
            try DictRule.filter(Column("enabled") == true).order(Column("sortNumber")).fetchAll(db)
        }
    }

    public func saveDictRule(_ rule: DictRule) throws {
        try db.write { db in
            try rule.grdbUpsert(db)
        }
    }

    // MARK: - KeyboardAssist

    public func allKeyboardAssists() throws -> [KeyboardAssist] {
        try db.read { db in
            try KeyboardAssist.order(Column("serialNo")).fetchAll(db)
        }
    }

    public func saveKeyboardAssist(_ assist: KeyboardAssist) throws {
        try db.write { db in
            try assist.grdbInsert(db, onConflict: .replace)
        }
    }

    // MARK: - Server

    public func allServers() throws -> [Server] {
        try db.read { db in
            try Server.order(Column("sortNumber")).fetchAll(db)
        }
    }

    public func saveServer(_ server: Server) throws {
        try db.write { db in
            try server.grdbUpsert(db)
        }
    }
}
