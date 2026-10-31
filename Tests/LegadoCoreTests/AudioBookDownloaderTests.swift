import Foundation
import Testing

@testable import LegadoCore

/// 捕获请求 URL 的 mock（每套件独立协议类，串行执行避免静态污染）。
/// 按 url -> (statusCode, data) 返回，覆盖成功 / 失败 / 已存在跳过场景。
final class AudioMockProtocol: URLProtocol {
    static var responses: [String: (Int, Data)] = [:]

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let key = request.url?.absoluteString ?? ""
        let (code, data) = AudioMockProtocol.responses[key] ?? (404, Data())
        let resp = HTTPURLResponse(
            url: request.url ?? URL(string: "https://a.mock")!,
            statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite("AudioBookDownloader", .serialized)
struct AudioBookDownloaderTests {
    private let tmp: URL
    private let client: HttpClient

    init() throws {
        tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio-dl-\(UUID().uuidString)", isDirectory: true)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AudioMockProtocol.self]
        client = HttpClient(session: URLSession(configuration: config))
    }

    private func downloader(bookName: String) -> AudioBookDownloader {
        AudioBookDownloader(client: client, bookName: bookName, rootURL: tmp)
    }

    /// 成功章写盘、失败章跳过不中断；重复调用跳过已有。
    /// 参数化两本书名（含非法名字符）验证文件名安全转义。
    @Test("下载到 <书名>/<index>.mp3；失败跳过；重复跳过已有", arguments: ["正常书名", "a/b:*?"])
    func downloadWritesAndSkips(bookName: String) async throws {
        defer { try? FileManager.default.removeItem(at: tmp) }
        AudioMockProtocol.responses = [
            "https://a.test/1.mp3": (200, Data("audio-one".utf8)),
            "https://a.test/2.mp3": (200, Data("audio-two".utf8)),
            "https://a.test/3.mp3": (404, Data()),
        ]
        defer { AudioMockProtocol.responses = [:] }

        let d = downloader(bookName: bookName)
        let urls = ["https://a.test/1.mp3", "https://a.test/2.mp3", "https://a.test/3.mp3"]
        var written = 0
        for (index, url) in urls.enumerated() {
            if await d.download(index: index, url: url) { written += 1 }
        }
        #expect(written == 2)  // 3.mp3 404 被跳过
        #expect(d.isDownloaded(index: 0))
        #expect(d.isDownloaded(index: 1))
        #expect(!d.isDownloaded(index: 2))
        #expect(FileManager.default.fileExists(atPath: d.fileURL(index: 0).path))

        // 全部已有：重复调用不再写入
        for (index, url) in urls.enumerated() {
            let again = await d.download(index: index, url: url)
            #expect(again == false)
        }
    }

    @Test("下载前置判定：已下载 / 真实地址 / 解析失败跳过")
    func plannerSteps() {
        #expect(AudioBookDownloadPlanner.step(resolvedPlayUrl: "https://a.test/1.mp3", isDownloaded: true) == .alreadyDownloaded)
        #expect(
            AudioBookDownloadPlanner.step(resolvedPlayUrl: "https://a.test/1.mp3", isDownloaded: false) == .download("https://a.test/1.mp3")
        )
        // 未解析、空地址、占位非 http(s) 地址都算解析失败
        #expect(AudioBookDownloadPlanner.step(resolvedPlayUrl: nil, isDownloaded: false) == .unresolved)
        #expect(AudioBookDownloadPlanner.step(resolvedPlayUrl: "   ", isDownloaded: false) == .unresolved)
        #expect(AudioBookDownloadPlanner.step(resolvedPlayUrl: "chapter/ch0001", isDownloaded: false) == .unresolved)
        #expect(AudioBookDownloadPlanner.step(resolvedPlayUrl: "file:///tmp/a.mp3", isDownloaded: false) == .unresolved)
    }

    @Test("safeName 转义非法字符并防御目录越界/跨书共享")
    func safeNameEscapes() {
        // 非法字符替换 + 首尾标点/空白裁剪
        #expect(AudioBookDownloader.safeName("a/b:*?") == "a_b")
        // 空名 / "." / ".." / 纯空格 → 回退 "book"
        #expect(AudioBookDownloader.safeName("") == "book")
        #expect(AudioBookDownloader.safeName(".") == "book")
        #expect(AudioBookDownloader.safeName("..") == "book")
        #expect(AudioBookDownloader.safeName("  ") == "book")
        #expect(AudioBookDownloader.safeName("\u{2026}") == "book")
        // 首点隐藏目录名被裁剪为可见名，不越界
        #expect(AudioBookDownloader.safeName(".hidden") == "hidden")
        // 正常书名原样保留
        #expect(AudioBookDownloader.safeName("正常书名") == "正常书名")
    }
}
