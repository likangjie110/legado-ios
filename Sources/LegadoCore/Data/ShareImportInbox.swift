import Foundation

/// Share 导入收件箱：扩展写入独立任务文件，主 App 逐条导入，成功后删除、失败保留重试。
///
/// 设计要点：
/// - 文件名含时间戳 + UUID，多个分享任务互不覆盖（旧实现固定单文件会丢内容）。
/// - 兼容读取旧单文件通道 `legado-share-import.txt`（迁移期）。
public enum ShareImportInbox {
    /// 收件箱目录名（App Group 容器内）。
    public static let directoryName = "ShareInbox"
    /// 旧版固定文件名（只读兼容，不再写入）。
    public static let legacyFileName = "legado-share-import.txt"
    /// 任务文件前缀（与 Share 扩展内实现保持一致）。
    public static let filePrefix = "share-"

    public struct Item: Equatable {
        public let url: URL
        public let text: String

        public init(url: URL, text: String) {
            self.url = url
            self.text = text
        }
    }

    /// 将分享内容写入独立任务文件，返回文件 URL。
    @discardableResult
    public static func enqueue(text: String, in containerURL: URL?, now: Date = Date()) throws -> URL {
        guard let containerURL else { throw InboxError.containerUnavailable }
        let dir = containerURL.appendingPathComponent(directoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = taskURL(in: dir, now: now)
        try Data(text.utf8).write(to: url, options: .atomic)
        return url
    }

    /// 待导入项：收件箱内的任务文件（按文件名排序，时间戳前缀保证先后顺序），
    /// 追加旧单文件通道内容（仅当存在且非空）。
    public static func pendingItems(in containerURL: URL) -> [Item] {
        var items: [Item] = []
        let dir = containerURL.appendingPathComponent(directoryName, isDirectory: true)
        if let urls = try? taskURLs(in: dir) {
            for url in urls {
                if let text = nonEmptyText(at: url) { items.append(Item(url: url, text: text)) }
            }
        }
        let legacy = containerURL.appendingPathComponent(legacyFileName)
        if let text = nonEmptyText(at: legacy) {
            items.append(Item(url: legacy, text: text))
        }
        return items
    }

    /// 导入成功后删除任务文件；失败时不得调用（保留重试）。
    public static func remove(_ item: Item) throws {
        try FileManager.default.removeItem(at: item.url)
    }

    /// 消费前将旧固定文件原子移动为独立任务：重试沿用同一文件身份，旧生产者可继续投递。
    /// 移动后进程退出也不会丢失任务，下次扫描仍能找到它。
    static func claimLegacyFile(in containerURL: URL) throws {
        let legacy = containerURL.appendingPathComponent(legacyFileName)
        guard FileManager.default.fileExists(atPath: legacy.path) else { return }
        let dir = containerURL.appendingPathComponent(directoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            try FileManager.default.moveItem(at: legacy, to: taskURL(in: dir, now: Date()))
        } catch {
            // 其他进程可能已经认领旧文件；仅忽略源文件确实已不存在的情况。
            if FileManager.default.fileExists(atPath: legacy.path) { throw error }
        }
    }

    /// 严格消费入口：目录/文件读取错误交由消费者报告，避免把失败任务当作「没有内容」。
    static func pendingURLs(in containerURL: URL) throws -> [URL] {
        let dir = containerURL.appendingPathComponent(directoryName, isDirectory: true)
        guard FileManager.default.fileExists(atPath: dir.path) else { return [] }
        return try taskURLs(in: dir)
    }

    static func readItem(at url: URL) throws -> Item {
        let text = try String(contentsOf: url, encoding: .utf8)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw InboxError.emptyContent
        }
        return Item(url: url, text: text)
    }

    private static func taskURL(in directory: URL, now: Date) -> URL {
        let stamp = Int64(now.timeIntervalSince1970 * 1000)
        return directory.appendingPathComponent("\(filePrefix)\(stamp)-\(UUID().uuidString).txt")
    }

    private static func taskURLs(in directory: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasSuffix(".txt") }
            .sorted()
            .map { directory.appendingPathComponent($0) }
    }

    private static func nonEmptyText(at url: URL) -> String? {
        guard let data = try? Data(contentsOf: url),
            let text = String(data: data, encoding: .utf8)
        else { return nil }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    public enum InboxError: LocalizedError {
        case containerUnavailable
        case emptyContent

        public var errorDescription: String? {
            switch self {
            case .containerUnavailable: return "无法访问共享容器，分享内容未保存"
            case .emptyContent: return "分享任务内容为空"
            }
        }
    }
}
