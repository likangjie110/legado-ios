import Foundation
import CryptoKit

/// 章节正文存储（等价 Android book_cache/<书名>/ 目录）。
///
/// 目录结构：`<base>/chapters/<md5(bookUrl)>/<md5(chapterUrl)>.txt`
public final class ChapterContentStore {
    private let baseURL: URL

    public init(baseURL: URL? = nil) {
        if let baseURL {
            self.baseURL = baseURL
        } else {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.baseURL = dir.appendingPathComponent("legado/chapters", isDirectory: true)
        }
    }

    /// 保存章节内容
    public func save(bookUrl: String, chapterUrl: String, content: String) throws {
        let url = try fileURL(bookUrl: bookUrl, chapterUrl: chapterUrl)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: url, atomically: true, encoding: .utf8)
    }

    /// 读取章节内容（无则 nil）
    public func load(bookUrl: String, chapterUrl: String) -> String? {
        guard let url = try? fileURL(bookUrl: bookUrl, chapterUrl: chapterUrl) else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// 是否存在
    public func exists(bookUrl: String, chapterUrl: String) -> Bool {
        guard let url = try? fileURL(bookUrl: bookUrl, chapterUrl: chapterUrl) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// 删除某本书的全部章节内容缓存（删除书籍级联用）
    public func deleteBook(bookUrl: String) throws {
        let dir = baseURL.appendingPathComponent(md5(bookUrl), isDirectory: true)
        if FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.removeItem(at: dir)
        }
    }

    // MARK: - 私有

    private func fileURL(bookUrl: String, chapterUrl: String) throws -> URL {
        let bookDir = md5(bookUrl)
        let chapterFile = md5(chapterUrl) + ".txt"
        return baseURL
            .appendingPathComponent(bookDir, isDirectory: true)
            .appendingPathComponent(chapterFile)
    }

    private func md5(_ s: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(s.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
