import Foundation
import GRDB
import CryptoKit

/// 通用导入服务（等价 Android OnLineImportActivity 的分派导入）：按识别类型写入对应仓库。
/// 纯逻辑可测（注入 in-memory 仓库）。
public struct ImportService {
    public let sources: BookSourceRepository
    public let rss: RssRepository
    public let search: SearchRepository
    public let system: SystemRepository

    public init(sources: BookSourceRepository, rss: RssRepository,
                search: SearchRepository, system: SystemRepository) {
        self.sources = sources
        self.rss = rss
        self.search = search
        self.system = system
    }

    /// 按识别类型导入文本，返回（类型, 数量, 错误信息）。
    @discardableResult
    public func importText(_ text: String) -> (kind: ImportKind, count: Int, error: String?) {
        importText(text, as: ImportRecognizer.recognize(text))
    }

    /// 指定类型供订阅复用；普通导入继续使用原有的宽松解析器。
    func importText(_ text: String, as kind: ImportKind) -> (kind: ImportKind, count: Int, error: String?) {
        importText(text, as: kind, receipt: nil)
    }

    func importShareItem(_ item: ShareImportInbox.Item) -> (kind: ImportKind, count: Int, error: String?) {
        importText(item.text, as: ImportRecognizer.recognize(item.text), receipt: ShareReceipt(item))
    }

    /// 只能在任务文件删除后调用；清理失败留下无害收据，不得重新入队已完成任务。
    func removeShareReceipt(for item: ShareImportInbox.Item, kind: ImportKind) throws {
        let queue: DatabaseQueue
        switch kind {
        case .bookSource: queue = sources.db
        case .rssSource: queue = rss.db
        case .replaceRule: queue = search.db
        case .txtTocRule, .dictRule, .httpTTS: queue = system.db
        case .unknown: return
        }
        try queue.write {
            try $0.execute(sql: "DELETE FROM share_import_receipts WHERE key = ?",
                           arguments: [ShareReceipt(item).key])
        }
    }

    private func importText(_ text: String, as kind: ImportKind,
                            receipt: ShareReceipt?) -> (kind: ImportKind, count: Int, error: String?) {
        do {
            let count: Int
            switch kind {
            case .bookSource:
                count = try persist(BookSourceImporter.parse(text), kind: kind, in: sources.db, receipt: receipt) {
                    try $0.grdbUpsert($1)
                }
            case .rssSource:
                count = try persist(RssSourceImporter.parse(text), kind: kind, in: rss.db, receipt: receipt) {
                    try $0.grdbUpsert($1)
                }
            case .replaceRule:
                count = try persist(decodeArray(ReplaceRule.self, from: text), kind: kind, in: search.db, receipt: receipt) {
                    try $0.grdbSave($1)
                }
            case .txtTocRule:
                count = try persist(decodeArray(TxtTocRule.self, from: text), kind: kind, in: system.db, receipt: receipt) {
                    try $0.grdbUpsert($1)
                }
            case .dictRule:
                count = try persist(decodeArray(DictRule.self, from: text), kind: kind, in: system.db, receipt: receipt) {
                    try $0.grdbUpsert($1)
                }
            case .httpTTS:
                count = try persist(decodeArray(HttpTTS.self, from: text), kind: kind, in: system.db, receipt: receipt) {
                    try $0.grdbUpsert($1)
                }
            case .unknown:
                return (kind, 0, "无法识别的导入内容")
            }
            return (kind, count, nil)
        } catch {
            return (kind, 0, error.localizedDescription)
        }
    }

    /// 使用目标仓库的同一队列，整批数据由一次事务提交；写入/提交失败均不得报成功数。
    private func persist<T>(_ records: [T], kind: ImportKind, in queue: DatabaseQueue,
                            receipt: ShareReceipt?,
                            save: (T, Database) throws -> Void) throws -> Int {
        guard !records.isEmpty else { throw ImportFailure.empty(kind) }
        return try queue.write { db in
            // 收据与内容共用事务，覆盖「已提交但删除文件失败/进程退出」的重试窗口。
            // 文件/收据已被其他消费者清理时，旧快照不能再次写入无 id 规则。
            if let receipt, !FileManager.default.fileExists(atPath: receipt.itemURL.path) { return 0 }
            if let receipt, try Bool.fetchOne(db,
                sql: "SELECT EXISTS (SELECT 1 FROM share_import_receipts WHERE key = ?)",
                arguments: [receipt.key]) == true { return 0 }
            for record in records { try save(record, db) }
            if let receipt {
                try db.execute(sql: "INSERT INTO share_import_receipts (key) VALUES (?)", arguments: [receipt.key])
            }
            return records.count
        }
    }

    private struct ShareReceipt {
        let key: String
        let itemURL: URL

        init(_ item: ShareImportInbox.Item) {
            itemURL = item.url
            let identity = item.url.standardizedFileURL.resolvingSymlinksInPath().path + "\u{0}" + item.text
            key = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        }
    }

    private enum ImportFailure: LocalizedError {
        case empty(ImportKind)

        var errorDescription: String? {
            switch self {
            case .empty(let kind): return "未解析到有效\(kind.displayName)"
            }
        }
    }

    /// 数组解码（兼容单个对象包装为数组）
    private func decodeArray<T: Decodable>(_ type: T.Type, from text: String) -> [T] {
        guard let data = text.data(using: .utf8) else { return [] }
        if let arr = try? JSONDecoder().decode([T].self, from: data) { return arr }
        if let single = try? JSONDecoder().decode(T.self, from: data) { return [single] }
        return []
    }
}
