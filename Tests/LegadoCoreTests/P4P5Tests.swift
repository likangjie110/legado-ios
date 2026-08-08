import Testing
import Foundation
@testable import LegadoCore

// MARK: - BookSourceImporter

struct BookSourceImporterTests {
    private let singleJSON = #"""
    {"bookSourceUrl":"https://a.com/catalog.json","bookSourceName":"源A",
     "bookSourceType":0,"enabled":true,"ruleSearch":{"bookList":"$.list","name":"$.name"}}
    """#

    @Test func parseSingleSource() {
        let sources = BookSourceImporter.parse(singleJSON)
        #expect(sources.count == 1)
        #expect(sources[0].bookSourceName == "源A")
        #expect(sources[0].enabled == true)
        // rule 对象被字符串化
        let rule = sources[0].ruleSearch ?? ""
        #expect(rule.contains("\"bookList\""))
    }

    @Test func parseArray() {
        let json = "[\(singleJSON),{\"bookSourceUrl\":\"https://b.com/c.json\",\"bookSourceName\":\"源B\"}]"
        let sources = BookSourceImporter.parse(json)
        #expect(sources.count == 2)
        #expect(sources[1].bookSourceName == "源B")
    }

    @Test func parseInvalid() {
        #expect(BookSourceImporter.parse("not json").isEmpty)
    }

    @Test func exportRoundTrip() {
        var s = BookSource()
        s.bookSourceUrl = "https://x.com"
        s.bookSourceName = "源"
        s.ruleSearch = #"{"bookList":"$.list"}"#
        let json = BookSourceImporter.export([s])
        let back = BookSourceImporter.parse(json)
        #expect(back.count == 1)
        #expect(back[0].bookSourceUrl == "https://x.com")
    }
}

// MARK: - DefaultData

struct DefaultDataTests {
    @Test func installWhenEmpty() throws {
        let app = try AppDatabase.inMemory()
        let repo = BookSourceRepository(db: app.dbQueue)
        try DefaultData.installDefaultSources(into: repo)
        let sources = try repo.allSources()
        #expect(!sources.isEmpty, "应安装捆绑的默认书源")
    }

    @Test func skipWhenNotEmpty() throws {
        let app = try AppDatabase.inMemory()
        let repo = BookSourceRepository(db: app.dbQueue)
        try repo.saveSource(BookSource(bookSourceUrl: "https://x.com", bookSourceName: "自定义"))
        try DefaultData.installDefaultSources(into: repo)
        #expect(try repo.allSources().count == 1, "已有书源时不重复安装")
    }
}

// MARK: - HttpTtsEngine

struct HttpTtsEngineTests {
    @Test func buildURLReplacesSpeakText() {
        let url = HttpTtsEngine.buildURL(
            template: "https://tts.x.com/api?text={{speakText}}&lang=zh",
            text: "你好世界"
        )
        #expect(url.contains("text="))
        #expect(url.contains("%E4%BD%A0%E5%A5%BD")) // 你好 编码
        #expect(!url.contains("{{speakText}}"))
    }

    @Test func headersParsing() {
        let headers = HttpTtsEngine.parseHeaders(#"{"Authorization":"Bearer x"}"#)
        #expect(headers["Authorization"] == "Bearer x")
    }
}

// MARK: - TextFileReader（字节偏移）

struct TextFileReaderTests {
    @Test func readByByteRange() throws {
        let text = "第一章标题\n这是正文内容。\n第二章标题\n更多正文。"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rf-\(UUID().uuidString).txt")
        try Data(text.utf8).write(to: url)
        // "第一章标题\n" 的 UTF-8 字节数
        let prefix = "第一章标题\n"
        let start = Int64(prefix.utf8.count)
        let content = TextFileReader.read(url: url, charset: "UTF-8", startByte: start, endByte: Int64(text.utf8.count))
        #expect(content.hasPrefix("这是正文内容"))
        try? FileManager.default.removeItem(at: url)
    }

    @Test func byteOffsetsMatchChapterRanges() throws {
        let longBody = String(repeating: "这是正文内容，讲述故事的发展。", count: 90)
        let text = "第一章 开局\n\(longBody)\n\n第二章 发展\n\(longBody)"
        let data = Data(text.utf8)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bo-\(UUID().uuidString).txt")
        try data.write(to: url)
        let rule = TxtTocRule(id: 1, name: "章节", rule: "^(第[一二三四五六七八九十百千0-9]+章)", replacement: "", example: nil, serialNumber: 0, enable: true)
        let imported = try LocalBookImporter.importFile(url: url, tocRules: [rule])
        guard imported.chapters.count >= 2 else {
            #expect(imported.chapters.count >= 2)
            return
        }
        // 通过字节偏移读出的正文应等于导入时切片的正文
        let chapter0 = imported.chapters[0]
        let read = TextFileReader.read(
            url: url, charset: imported.book.charset,
            startByte: chapter0.start ?? 0, endByte: chapter0.end ?? 0
        )
        #expect(read == imported.contents[0])
        try? FileManager.default.removeItem(at: url)
    }
}

// MARK: - BackupManager

struct BackupManagerTests {
    @Test func exportImportRoundTrip() throws {
        let app = try AppDatabase.inMemory()
        let books = BookRepository(db: app.dbQueue)
        try books.saveBook(Book(bookUrl: "https://x/book", name: "书A"))
        try books.saveChapters([
            Chapter(url: "c1", title: "第一章", baseUrl: "https://x", bookUrl: "https://x/book", index: 0),
        ])

        let data = try BackupManager.export(database: app)
        let data2 = try BackupManager.export(database: app)
        #expect(!data.isEmpty)

        // 导入到空库
        let app2 = try AppDatabase.inMemory()
        let count = try BackupManager.importBackup(data: data, database: app2)
        #expect(count == 1)
        let restored = BookRepository(db: app2.dbQueue)
        #expect(try restored.getBook("https://x/book")?.name == "书A")
        #expect(try restored.chapters(bookUrl: "https://x/book").count == 1)
        _ = data2
    }
}

// MARK: - WebDavClient

/// WebDavClientTests 独立 mock（与并行套件隔离，避免共享静态状态）
final class WebDavMockProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data)?)?
    static var lastRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lastRequest = request
        guard let (code, data) = Self.handler?(request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let response = HTTPURLResponse(url: request.url ?? URL(string: "https://mock")!,
                                       statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private func makeWebDavSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [WebDavMockProtocol.self]
    return URLSession(configuration: config)
}

@Suite(.serialized)
struct WebDavClientTests {
    @Test func listParsesMultiStatus() throws {
        let xml = """
        <?xml version="1.0"?>
        <D:multistatus xmlns:D="DAV:">
          <D:response>
            <D:href>/dav/backup/</D:href>
            <D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop></D:propstat>
          </D:response>
          <D:response>
            <D:href>/dav/backup/legado.json</D:href>
            <D:propstat><D:prop><D:getcontentlength>1024</D:getcontentlength></D:prop></D:propstat>
          </D:response>
        </D:multistatus>
        """
        let items = try WebDavClient.parseMultiStatus(Data(xml.utf8))
        guard items.count == 2 else {
            #expect(items.count == 2)
            return
        }
        #expect(items[0].isDirectory == true)
        #expect(items[1].isDirectory == false)
        #expect(items[1].size == 1024)
    }

    @Test func putSendsBasicAuth() async throws {
        WebDavMockProtocol.handler = { _ in (201, Data()) }
        let client = WebDavClient(
            config: WebDavConfig(baseURL: "https://dav.example.com", username: "user", password: "pass"),
            client: HttpClient(session: makeWebDavSession())
        )
        try await client.put("backup/legado.json", data: Data(#"{"k":1}"#.utf8))
        let req = WebDavMockProtocol.lastRequest
        #expect(req?.httpMethod == "PUT")
        #expect(req?.value(forHTTPHeaderField: "Authorization") == "Basic dXNlcjpwYXNz") // user:pass
    }

    @Test func listRequires207() async throws {
        WebDavMockProtocol.handler = { _ in (404, Data()) }
        let client = WebDavClient(
            config: WebDavConfig(baseURL: "https://dav.example.com", username: "u", password: "p"),
            client: HttpClient(session: makeWebDavSession())
        )
        await #expect(throws: (any Error).self) {
            _ = try await client.list("backup/")
        }
    }
}

// MARK: - ChapterDownloader

/// ChapterDownloaderTests 独立 mock（与并行套件隔离）
final class ChapterDownloaderMockProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data)?)?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let (code, data) = Self.handler?(request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let response = HTTPURLResponse(url: request.url ?? URL(string: "https://mock")!,
                                       statusCode: code, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private func makeDownloaderSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [ChapterDownloaderMockProtocol.self]
    return URLSession(configuration: config)
}

// MARK: - ChapterDownloader

@Suite(.serialized)
struct ChapterDownloaderTests {
    private func makeSource() -> BookSource {
        var s = BookSource()
        s.bookSourceUrl = "https://dl.example.com"
        s.bookSourceName = "下载源"
        s.bookSourceType = 0
        s.ruleContent = #"{"content":"$.content"}"#
        return s
    }

    @Test func downloadsAllChapters() async throws {
        let contentJSON = #"{"content":"第X章正文"}"#
        ChapterDownloaderMockProtocol.handler = { _ in (200, Data(contentJSON.utf8)) }
        let store = ChapterContentStore(baseURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("dl-\(UUID().uuidString)"))
        let downloader = ChapterDownloader(
            contentStore: store,
            context: WebBook.Context(client: HttpClient(session: makeDownloaderSession()))
        )
        var book = Book(bookUrl: "https://dl.example.com/book/1", name: "书")
        book.tocUrl = "https://dl.example.com/toc"
        let chapters = (0..<3).map { i in
            Chapter(url: "https://dl.example.com/content/\(i)", title: "第\(i)章",
                    baseUrl: "https://dl.example.com/content", bookUrl: book.bookUrl, index: Int64(i))
        }
        var progress: [Int] = []
        let count = try await downloader.downloadAll(book: book, source: makeSource(), chapters: chapters) { done, total in
            progress.append(done)
        }
        #expect(count == 3)
        #expect(progress == [1, 2, 3])
        #expect(store.load(bookUrl: book.bookUrl, chapterUrl: chapters[0].url)?.contains("正文") == true)
        // 二次下载全部跳过
        let again = try await downloader.downloadAll(book: book, source: makeSource(), chapters: chapters)
        #expect(again == 0)
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory
            .appendingPathComponent("dl-\(UUID().uuidString)"))
    }
}
