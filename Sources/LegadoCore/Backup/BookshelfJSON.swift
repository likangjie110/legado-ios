import Foundation

/// 书架 JSON 导入/导出（v1：书籍元数据，不含章节缓存）。
public enum BookshelfJSON {
    public static let currentVersion = 1

    public struct Payload: Codable, Equatable {
        public var version: Int
        public var exportedAt: Int64
        public var books: [Book]

        public init(version: Int = BookshelfJSON.currentVersion,
                    exportedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
                    books: [Book]) {
            self.version = version
            self.exportedAt = exportedAt
            self.books = books
        }
    }

    public enum JSONError: Error, Equatable, LocalizedError {
        case empty
        case decodeFailed
        case unsupportedVersion(Int)

        public var errorDescription: String? {
            switch self {
            case .empty: return "JSON 为空"
            case .decodeFailed: return "书架 JSON 解析失败"
            case .unsupportedVersion(let v): return "不支持的书架 JSON 版本 \(v)"
            }
        }
    }

    /// 导出为 pretty JSON。
    public static func encode(_ books: [Book], now: Int64? = nil) throws -> Data {
        let payload = Payload(
            exportedAt: now ?? Int64(Date().timeIntervalSince1970 * 1000),
            books: books
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(payload)
    }

    /// 解码：支持完整 Payload 或裸 `[Book]` 数组（兼容手工整理）。
    public static func decode(_ data: Data) throws -> [Book] {
        guard !data.isEmpty else { throw JSONError.empty }
        let dec = JSONDecoder()
        if let payload = try? dec.decode(Payload.self, from: data) {
            if payload.version > currentVersion {
                throw JSONError.unsupportedVersion(payload.version)
            }
            return payload.books
        }
        if let books = try? dec.decode([Book].self, from: data) {
            return books
        }
        throw JSONError.decodeFailed
    }

    /// 合并策略：以 `bookUrl` 为键，新导入覆盖同 URL，保留原有不同 URL。
    public static func merge(existing: [Book], imported: [Book]) -> [Book] {
        var map: [String: Book] = [:]
        for b in existing { map[b.bookUrl] = b }
        for b in imported where !b.bookUrl.isEmpty {
            map[b.bookUrl] = b
        }
        // 稳定：先旧后新追加顺序
        var order: [String] = []
        var seen = Set<String>()
        for b in existing + imported where !b.bookUrl.isEmpty {
            if seen.insert(b.bookUrl).inserted { order.append(b.bookUrl) }
        }
        return order.compactMap { map[$0] }
    }
}
