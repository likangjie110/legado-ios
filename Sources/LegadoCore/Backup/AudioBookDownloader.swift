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
            let size = attrs[.size] as? Int
        else { return false }
        return size > 0
    }

    /// 下载单章音频到 `<index>.mp3`，返回是否真的写入（已存在跳过、请求或写入失败均为 false）。
    /// 仅前台下载；不做 BGTaskScheduler 真后台任务调度。
    public func download(index: Int, url: String) async -> Bool {
        guard index >= 0, !isDownloaded(index: index) else { return false }
        let fm = FileManager.default
        try? fm.createDirectory(at: bookDir, withIntermediateDirectories: true)
        guard let (data, code) = try? await client.rawData(url: url) else { return false }
        guard code >= 200 && code < 300, !data.isEmpty else { return false }
        do {
            try data.write(to: fileURL(index: index), options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// 文件名安全转义：非法文件名字符替换为 "_"，并裁剪首尾空白与标点。
    /// 防御 `.`/`..`/纯空格等导致目录越界（`Documents/audio/..`→`Documents/`）或同名跨书共享目录；空结果回退 "book"。
    public static func safeName(_ name: String) -> String {
        let illegal = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned =
            name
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

/// 音频书逐章下载的前置判定（纯逻辑，可单测）：
/// 已下载章跳过；未解析或解析不到可用媒体地址的章跳过并计数；其余按真实地址下载。
public enum AudioBookDownloadPlanner {
    public enum Step: Equatable {
        /// 本地已有非空文件，无需重复下载
        case alreadyDownloaded
        /// 可下载的真实媒体地址
        case download(String)
        /// 解析失败、无地址或地址不适用于下载器
        case unresolved
    }

    /// 判定单章的下载步骤。
    /// - Parameters:
    ///   - resolvedPlayUrl: 书源 content rule 解析出的播放地址（未解析 / 解析失败为 nil）
    ///   - isDownloaded: 该章本地文件是否已存在且非空
    public static func step(resolvedPlayUrl: String?, isDownloaded: Bool) -> Step {
        if isDownloaded { return .alreadyDownloaded }
        // 只认 http(s)：本地 file:// 地址已在本机，下载器无法也无必要再抓取。
        guard let raw = resolvedPlayUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty,
            let scheme = URL(string: raw)?.scheme?.lowercased(),
            scheme == "http" || scheme == "https"
        else {
            return .unresolved
        }
        return .download(raw)
    }
}
