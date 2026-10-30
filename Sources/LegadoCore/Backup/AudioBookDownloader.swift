import Foundation

/// 音频书后台下载器：用 `HttpClient.rawData` 逐章拉取音频字节写入
/// `Documents/audio/<书名>/<index>.mp3`，供离线播放（等价 Android DownloadService 音频分支）。
///
/// 与文本书 `ChapterDownloader` 不同：音频按章存原始字节文件，进度按 index 一一对应。
/// 纯逻辑可测（可注入 `rootURL`；默认 Documents/audio）。
public final class AudioBookDownloader {
    private let client: HttpClient
    private let bookName: String
    /// 下载根目录（默认 Documents/audio）
    private let rootURL: URL

    public init(client: HttpClient, bookName: String, rootURL: URL? = nil) {
        self.client = client
        self.bookName = bookName
        if let rootURL {
            self.rootURL = rootURL
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            self.rootURL = docs.appendingPathComponent("audio", isDirectory: true)
        }
    }

    /// 本书音频目录：Documents/audio/<安全书名>/
    public var bookDir: URL {
        rootURL.appendingPathComponent(Self.safeName(bookName), isDirectory: true)
    }

    /// 第 index 章的本地文件 URL：Documents/audio/<安全书名>/<index>.mp3
    public func fileURL(index: Int) -> URL {
        bookDir.appendingPathComponent("\(index).mp3")
    }

    /// 该章是否已下载（文件存在且非空；空文件视为未下载以便重试）
    public func isDownloaded(index: Int) -> Bool {
        let url = fileURL(index: index)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int else { return false }
        return size > 0
    }

    /// 逐章下载（跳过已有/失败单章跳过不中断），返回本次成功下载数。
    /// 仅前台并发下载；不做 BGTaskScheduler 真后台任务调度。
    public func downloadAll(
        count: Int,
        urls: [String],
        onProgress: ((Int, Int) -> Void)? = nil
    ) async -> Int {
        let fm = FileManager.default
        try? fm.createDirectory(at: bookDir, withIntermediateDirectories: true)
        var downloaded = 0
        for i in 0..<count {
            onProgress?(i + 1, count)
            guard i < urls.count else { continue }
            let dest = fileURL(index: i)
            guard !isDownloaded(index: i) else { continue }
            guard let (data, code) = try? await client.rawData(url: urls[i]) else { continue }
            guard code >= 200 && code < 300, !data.isEmpty else { continue }
            do {
                try data.write(to: dest, options: .atomic)
                downloaded += 1
            } catch {
                continue
            }
        }
        return downloaded
    }

    /// 文件名安全转义：非法文件名字符替换为 "_"，并裁剪首尾空白与标点。
    /// 防御 `.`/`..`/纯空格等导致目录越界（`Documents/audio/..`→`Documents/`）或同名跨书共享目录；空结果回退 "book"。
    public static func safeName(_ name: String) -> String {
        let illegal = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = name
            .components(separatedBy: illegal)
            .joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        // "."/".." 均为标点，裁剪后必为空；此处再显式防御一层，确保目录名非空、不越界。
        if cleaned.isEmpty || cleaned == "." || cleaned == ".." {
            return "book"
        }
        return cleaned
    }
}
