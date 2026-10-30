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
/// 导入分两阶段：
/// 1. 逐条目解密/解析全部已识别文件（不写库）；任一文件不可读、不可解密或 JSON 非法 → 抛错终止。
/// 2. 所有记录在**单个数据库事务**中提交；任一写入失败整体回滚。
/// 这样不会再出现「部分成功、无法回滚」的静默数据缺口。
public enum AndroidBackupImporter {

    public static func importZip(data: Data, password: String, database: AppDatabase) throws -> AndroidBackupImportResult {
        guard let archive = Archive(data: data, accessMode: .read) else {
            throw BackupError.invalidZip
        }
        // 阶段 1：解析校验（纯内存，不写库）
        var plan = ImportPlan()
        for entry in archive {
            guard entry.type == .file else { continue }
            let name = (entry.path as NSString).lastPathComponent
            guard ImportPlan.isRecognized(name) else { continue }
            let entryData: Data
            do {
                entryData = try readEntry(entry, in: archive)
            } catch {
                throw BackupError.unreadableFile(name)
            }
            try plan.add(name: name, data: entryData, password: password)
        }
        // 阶段 2：单事务提交（全有或全无）
        try database.dbQueue.write { db in
            do { for item in plan.bookSources { try item.grdbUpsert(db) } }
            catch { throw BackupError.writeFailed("bookSource.json") }
            do { for item in plan.books { try item.grdbUpsert(db) } }
            catch { throw BackupError.writeFailed("bookshelf.json") }
            do { for item in plan.bookGroups { try item.grdbUpsert(db) } }
            catch { throw BackupError.writeFailed("bookGroup.json") }
            do { for item in plan.txtTocRules { try item.grdbUpsert(db) } }
            catch { throw BackupError.writeFailed("txtTocRule.json") }
            do { for item in plan.httpTTS { try item.grdbUpsert(db) } }
            catch { throw BackupError.writeFailed("httpTTS.json") }
            do { for item in plan.replaceRules { try item.grdbSave(db) } }
            catch { throw BackupError.writeFailed("replaceRule.json") }
            do { for item in plan.searchKeywords { try item.grdbUpsert(db) } }
            catch { throw BackupError.writeFailed("searchHistory.json") }
        }
        var result = AndroidBackupImportResult()
        result.books = plan.books.count
        result.bookSources = plan.bookSources.count
        result.bookGroups = plan.bookGroups.count
        result.txtTocRules = plan.txtTocRules.count
        result.httpTTS = plan.httpTTS.count
        result.replaceRules = plan.replaceRules.count
        result.searchKeywords = plan.searchKeywords.count
        return result
    }

    public enum BackupError: Error, Equatable {
        case invalidZip
        /// 文件不可读（zip 条目读取失败）。
        case unreadableFile(String)
        /// 文件无法解密或 JSON 结构非法。
        case invalidFile(String)
        /// 数据库写入失败（事务已回滚）。
        case writeFailed(String)
    }

    // MARK: - 解析计划

    private struct ImportPlan {
        var bookSources: [BookSource] = []
        var books: [Book] = []
        var bookGroups: [BookGroup] = []
        var txtTocRules: [TxtTocRule] = []
        var httpTTS: [HttpTTS] = []
        var replaceRules: [ReplaceRule] = []
        var searchKeywords: [SearchKeyword] = []

        static func isRecognized(_ name: String) -> Bool {
            switch name {
            case "bookSource.json", "bookSources.json", "bookshelf.json", "book.json", "books.json",
                 "bookGroup.json", "bookGroups.json", "txtTocRule.json", "httpTTS.json",
                 "replaceRule.json", "searchHistory.json", "search_keywords.json":
                return true
            default:
                return false
            }
        }

        mutating func add(name: String, data: Data, password: String) throws {
            guard let json = AndroidBackupImporter.decryptOrPlain(data, password: password) else {
                throw BackupError.invalidFile(name)
            }
            switch name {
            case "bookSource.json", "bookSources.json":
                bookSources += try AndroidBackupImporter.parseBookSources(json, fileName: name)
            case "bookshelf.json", "book.json", "books.json":
                books += try AndroidBackupImporter.decodeArray(json, as: Book.self, fileName: name)
            case "bookGroup.json", "bookGroups.json":
                bookGroups += try AndroidBackupImporter.decodeArray(json, as: BookGroup.self, fileName: name)
            case "txtTocRule.json":
                txtTocRules += try AndroidBackupImporter.decodeArray(json, as: TxtTocRule.self, fileName: name)
            case "httpTTS.json":
                httpTTS += try AndroidBackupImporter.decodeArray(json, as: HttpTTS.self, fileName: name)
            case "replaceRule.json":
                replaceRules += try AndroidBackupImporter.decodeArray(json, as: ReplaceRule.self, fileName: name)
            case "searchHistory.json", "search_keywords.json":
                searchKeywords += try AndroidBackupImporter.decodeArray(json, as: SearchKeyword.self, fileName: name)
            default:
                break
            }
        }
    }

    // MARK: - 工具

    private static func readEntry(_ entry: Entry, in archive: Archive) throws -> Data {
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
           let s = String(data: decrypted, encoding: .utf8),
           s.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("[") {
            return s
        }
        return nil
    }

    /// 保持字段兼容映射；恢复不能静默丢弃数组中的无效成员。
    private static func parseBookSources(_ json: String, fileName: String) throws -> [BookSource] {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let members = object as? [Any] else {
            throw BackupError.invalidFile(fileName)
        }
        let sources = BookSourceImporter.parse(json)
        guard sources.count == members.count,
              sources.allSatisfy({ !$0.bookSourceUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw BackupError.invalidFile(fileName)
        }
        return sources
    }

    private static func decodeArray<T: Decodable>(_ json: String, as type: T.Type, fileName: String) throws -> [T] {
        guard let data = json.data(using: .utf8),
              let list = try? JSONDecoder().decode([T].self, from: data) else {
            throw BackupError.invalidFile(fileName)
        }
        return list
    }
}

extension AndroidBackupImporter.BackupError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidZip:
            return "不是有效的备份 zip 文件"
        case .unreadableFile(let name):
            return "备份文件无法读取：\(name)"
        case .invalidFile(let name):
            return "备份文件解析失败：\(name)（可能密码错误或文件损坏），本次未导入任何数据"
        case .writeFailed(let name):
            return "写入数据库失败：\(name)，本次导入已整体回滚"
        }
    }
}
