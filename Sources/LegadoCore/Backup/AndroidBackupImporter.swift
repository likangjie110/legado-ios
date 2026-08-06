import Foundation
import ZIPFoundation

/// Android 备份导入结果
public struct AndroidBackupImportResult: Equatable {
    public var books = 0
    public var bookSources = 0
    public var bookGroups = 0
    public var txtTocRules = 0
    public var httpTTS = 0
    public var replaceRules = 0
    public var searchKeywords = 0
    public var skippedFiles: [String] = []

    public init() {}
}

/// Android 备份 zip 导入（数据迁移通道）。
///
/// Android 备份 = zip（含 bookshelf.json/bookSource.json/bookGroup.json/…，个别文件 AES 加密）。
/// 逐条目按文件名匹配，先按明文解析，失败则 AES 解密后解析。
public enum AndroidBackupImporter {

    public static func importZip(data: Data, password: String, database: AppDatabase) throws -> AndroidBackupImportResult {
        guard let archive = Archive(data: data, accessMode: .read) else {
            throw BackupError.invalidZip
        }
        var result = AndroidBackupImportResult()
        for entry in archive {
            guard entry.type == .file else { continue }
            let name = (entry.path as NSString).lastPathComponent
            guard let entryData = try? readEntry(entry, in: archive) else { continue }
            switch name {
            case "bookSource.json", "bookSources.json":
                result.bookSources += importBookSources(entryData, password: password, database: database)
            case "bookshelf.json", "book.json", "books.json":
                result.books += importBooks(entryData, password: password, database: database)
            case "bookGroup.json", "bookGroups.json":
                result.bookGroups += importBookGroups(entryData, password: password, database: database)
            case "txtTocRule.json":
                result.txtTocRules += importTxtTocRules(entryData, password: password, database: database)
            case "httpTTS.json":
                result.httpTTS += importHttpTTS(entryData, password: password, database: database)
            case "replaceRule.json":
                result.replaceRules += importReplaceRules(entryData, password: password, database: database)
            case "searchHistory.json", "search_keywords.json":
                result.searchKeywords += importSearchKeywords(entryData, password: password, database: database)
            default:
                break
            }
        }
        return result
    }

    public enum BackupError: Error, Equatable {
        case invalidZip
    }

    // MARK: - 各类导入

    private static func importBookSources(_ data: Data, password: String, database: AppDatabase) -> Int {
        guard let json = decryptOrPlain(data, password: password) else { return 0 }
        let sources = BookSourceImporter.parse(json)
        guard !sources.isEmpty else { return 0 }
        let repo = BookSourceRepository(db: database.dbQueue)
        var count = 0
        for s in sources {
            if (try? repo.saveSource(s)) != nil { count += 1 }
        }
        return count
    }

    private static func importBooks(_ data: Data, password: String, database: AppDatabase) -> Int {
        guard let json = decryptOrPlain(data, password: password),
              let list = decodeJSONArray(json, as: Book.self) else { return 0 }
        let repo = BookRepository(db: database.dbQueue)
        var count = 0
        for book in list {
            if (try? repo.saveBook(book)) != nil { count += 1 }
        }
        return count
    }

    private static func importBookGroups(_ data: Data, password: String, database: AppDatabase) -> Int {
        guard let json = decryptOrPlain(data, password: password),
              let list = decodeJSONArray(json, as: BookGroup.self) else { return 0 }
        let repo = BookSourceRepository(db: database.dbQueue)
        var count = 0
        for g in list {
            if (try? repo.saveGroup(g)) != nil { count += 1 }
        }
        return count
    }

    private static func importTxtTocRules(_ data: Data, password: String, database: AppDatabase) -> Int {
        guard let json = decryptOrPlain(data, password: password),
              let list = decodeJSONArray(json, as: TxtTocRule.self) else { return 0 }
        let repo = SystemRepository(db: database.dbQueue)
        var count = 0
        for r in list {
            if (try? repo.saveTxtTocRule(r)) != nil { count += 1 }
        }
        return count
    }

    private static func importHttpTTS(_ data: Data, password: String, database: AppDatabase) -> Int {
        guard let json = decryptOrPlain(data, password: password),
              let list = decodeJSONArray(json, as: HttpTTS.self) else { return 0 }
        let repo = SystemRepository(db: database.dbQueue)
        var count = 0
        for t in list {
            if (try? repo.saveTTS(t)) != nil { count += 1 }
        }
        return count
    }

    private static func importReplaceRules(_ data: Data, password: String, database: AppDatabase) -> Int {
        guard let json = decryptOrPlain(data, password: password),
              let list = decodeJSONArray(json, as: ReplaceRule.self) else { return 0 }
        let repo = SearchRepository(db: database.dbQueue)
        var count = 0
        for r in list {
            if (try? repo.saveReplaceRule(r)) != nil { count += 1 }
        }
        return count
    }

    private static func importSearchKeywords(_ data: Data, password: String, database: AppDatabase) -> Int {
        guard let json = decryptOrPlain(data, password: password),
              let list = decodeJSONArray(json, as: SearchKeyword.self) else { return 0 }
        let repo = SearchRepository(db: database.dbQueue)
        var count = 0
        for k in list {
            if (try? repo.saveKeyword(k)) != nil { count += 1 }
        }
        return count
    }

    // MARK: - 工具

    private static func readEntry(_ entry: Entry, in archive: Archive) throws -> Data? {
        var data = Data()
        _ = try archive.extract(entry, consumer: { chunk in data.append(chunk) })
        return data
    }

    /// 先按明文解析，失败则 AES 解密（Android 部分文件加密）
    private static func decryptOrPlain(_ data: Data, password: String) -> String? {
        if let s = String(data: data, encoding: .utf8), s.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("[") {
            return s
        }
        if let decrypted = AndroidBackupAES.decrypt(data, password: password),
           let s = String(data: decrypted, encoding: .utf8) {
            return s
        }
        return String(data: data, encoding: .utf8)
    }

    private static func decodeJSONArray<T: Decodable>(_ json: String, as type: T.Type) -> [T]? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode([T].self, from: data)
    }
}
