import Testing
import Foundation
@testable import LegadoCore

// MARK: - Mock URLSession（URLProtocol 拦截，无真实网络）
// 每套件一个独立协议类（各自静态状态），避免并行测试污染

final class AnalyzeUrlMockProtocol: URLProtocol {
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
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://mock")!,
            statusCode: code, httpVersion: nil,
            headerFields: ["Content-Type": "application/json; charset=utf-8"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class WebBookMockProtocol: URLProtocol {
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
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://mock")!,
            statusCode: code, httpVersion: nil,
            headerFields: ["Content-Type": "application/json; charset=utf-8"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

func makeMockSession(protocolClass: URLProtocol.Type) -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [protocolClass]
    return URLSession(configuration: config)
}

/// URLSession 会把 httpBody 转成 httpBodyStream，读取请求体需两者兼顾
func requestBody(_ request: URLRequest) -> String {
    if let body = request.httpBody {
        return String(data: body, encoding: .utf8) ?? ""
    }
    guard let stream = request.httpBodyStream else { return "" }
    stream.open()
    defer { stream.close() }
    var data = Data()
    let bufferSize = 4096
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
    defer { buffer.deallocate() }
    while stream.hasBytesAvailable {
        let read = stream.read(buffer, maxLength: bufferSize)
        if read <= 0 { break }
        data.append(buffer, count: read)
    }
    return String(data: data, encoding: .utf8) ?? ""
}

// MARK: - AnalyzeUrl

@Suite(.serialized)
struct AnalyzeUrlTests {
    private func makeEngine() -> (DefaultJavaSourceBridge, LegadoScriptEngine) {
        let bridge = DefaultJavaSourceBridge()
        return (bridge, LegadoScriptEngine(bridge: bridge))
    }

    @Test func pageAndKeyReplacement() async throws {
        AnalyzeUrlMockProtocol.handler = { _ in (200, Data("ok".utf8)) }
        let client = HttpClient(session: makeMockSession(protocolClass: AnalyzeUrlMockProtocol.self))
        let (bridge, engine) = makeEngine()
        let url = AnalyzeUrl(
            mUrl: "https://x.com/s?key={{key}}&page=<1,2>",
            key: "凡人", page: 2, baseUrl: "https://x.com/",
            source: bridge, engine: engine, client: client
        )
        url.initUrl()
        _ = try await url.getStrResponse()
        let requestURL = AnalyzeUrlMockProtocol.lastRequest?.url?.absoluteString ?? ""
        #expect(requestURL.contains("page=2"))
        #expect(requestURL.contains("key=%E5%87%A1%E4%BA%BA")) // 凡人 编码后
    }

    @Test func jsInnerExpression() async throws {
        AnalyzeUrlMockProtocol.handler = { _ in (200, Data("ok".utf8)) }
        let client = HttpClient(session: makeMockSession(protocolClass: AnalyzeUrlMockProtocol.self))
        let (bridge, engine) = makeEngine()
        let url = AnalyzeUrl(
            mUrl: "https://x.com/{{'a' + 'b'}}/list",
            baseUrl: "https://x.com/",
            source: bridge, engine: engine, client: client
        )
        url.initUrl()
        #expect(url.url.contains("/ab/list"))
    }

    @Test func postWithJsonOptions() async throws {
        AnalyzeUrlMockProtocol.handler = { _ in (200, Data(#"{"ok":true}"#.utf8)) }
        let client = HttpClient(session: makeMockSession(protocolClass: AnalyzeUrlMockProtocol.self))
        let url = AnalyzeUrl(
            mUrl: #"https://x.com/api,{"method":"POST","body":{"key":"v1"},"charset":"UTF-8"}"#,
            baseUrl: "https://x.com/", client: client
        )
        url.initUrl()
        _ = try await url.getStrResponse()
        let req = AnalyzeUrlMockProtocol.lastRequest
        #expect(req?.httpMethod == "POST")
        #expect(req?.url?.absoluteString == "https://x.com/api")
        let body = req.map(requestBody) ?? ""
        #expect(body.contains("key"))
        #expect(body.contains("v1"))
    }

    @Test func httpErrorPropagates() async throws {
        AnalyzeUrlMockProtocol.handler = { _ in nil }
        let client = HttpClient(session: makeMockSession(protocolClass: AnalyzeUrlMockProtocol.self))
        let url = AnalyzeUrl(mUrl: "https://x.com/fail", client: client)
        url.initUrl()
        await #expect(throws: (any Error).self) {
            try await url.getStrResponse()
        }
    }
}

// MARK: - WebBook 端到端（真实书源规则 + mock HTTP）

@Suite(.serialized)
struct WebBookTests {
    private func makeSource() -> BookSource {
        var s = BookSource()
        s.bookSourceUrl = "https://src.example.com"
        s.bookSourceName = "测试源"
        s.bookSourceType = 0
        s.searchUrl = #"https://api.example.com/search,{"method":"POST","body":{"key":"{{key}}","page":"{{page}}"}}"#
        s.ruleSearch = #"""
        {"bookList":"$.content.content","name":"$.title","author":"$.author",
         "bookUrl":"$.id@js:java.put('bookId', result); 'https://api.example.com/book?bookId=' + result",
         "coverUrl":"$.cover@js:var c=JSON.parse(result);'https://api.example.com/pic?f='+c.storeFilePath",
         "intro":"$.desc","lastChapter":"$.newestChapter","kind":"$.kind"}
        """#
        s.ruleBookInfo = #"{"name":"$.name","author":"$.author","intro":"$.intro","coverUrl":"$.cover","tocUrl":"$.tocUrl","lastChapter":"$.lastChapter","wordCount":"$.wordCount","canReName":"$.canReName"}"#
        s.ruleToc = #"""
        {"chapterList":"$.content.content","chapterName":"$.chapterTitle",
         "chapterUrl":"$.id@js: 'https://api.example.com/content?cid=' + result",
         "isVip":"$.isVip","isPay":"$.isPay","isVolume":"$.isVolume"}
        """#
        s.ruleContent = #"{"content":"$.content"}"#
        return s
    }

    private func context() -> WebBook.Context {
        WebBook.Context(client: HttpClient(session: makeMockSession(protocolClass: WebBookMockProtocol.self)))
    }

    @Test func searchEndToEnd() async throws {
        let json = #"""
        {"content":{"content":[
          {"id":"b1","title":"斗破苍穹","author":"天蚕土豆","desc":"简介一","kind":"玄幻","cover":"{\"storeFilePath\":\"c1.jpg\"}","newestChapter":"第100章"},
          {"id":"b2","title":"凡人修仙传","author":"忘语","desc":"简介二","kind":"仙侠","cover":"{\"storeFilePath\":\"c2.jpg\"}","newestChapter":"第50章"}
        ]}}
        """#
        WebBookMockProtocol.handler = { _ in (200, Data(json.utf8)) }

        let books = try await WebBook.searchBookAwait(
            bookSource: makeSource(), key: "斗破", context: context()
        )
        #expect(books.count == 2)
        let first = books[0]
        #expect(first.name == "斗破苍穹")
        #expect(first.author == "天蚕土豆")
        #expect(first.kind == "玄幻")
        #expect(first.bookUrl == "https://api.example.com/book?bookId=b1")
        #expect(first.coverUrl == "https://api.example.com/pic?f=c1.jpg")
        #expect(first.latestChapterTitle == "第100章")
        // POST 请求验证
        let req = WebBookMockProtocol.lastRequest
        #expect(req?.httpMethod == "POST")
        let body = req.map(requestBody) ?? ""
        #expect(body.contains("斗破"))
    }

    @Test func bookInfoEndToEnd() async throws {
        let json = #"{"name":"斗破苍穹","author":"天蚕土豆","intro":"三十年河东","cover":"https://api.example.com/c.jpg","tocUrl":"https://api.example.com/toc","lastChapter":"第200章","wordCount":"300万","canReName":"1"}"#
        WebBookMockProtocol.handler = { _ in (200, Data(json.utf8)) }

        var book = Book(bookUrl: "https://api.example.com/book?bookId=b1", name: "旧名", author: "旧作者")
        book = try await WebBook.getBookInfoAwait(bookSource: makeSource(), book: book, context: context())

        #expect(book.name == "斗破苍穹")
        #expect(book.author == "天蚕土豆")
        #expect(book.intro == "三十年河东")
        #expect(book.tocUrl == "https://api.example.com/toc")
        #expect(book.latestChapterTitle == "第200章")
        #expect(book.wordCount == "300万")
    }

    @Test func chapterListEndToEnd() async throws {
        let json = #"""
        {"content":{"content":[
          {"id":"c1","chapterTitle":"第一章","isVip":"0","isPay":"0","isVolume":"0"},
          {"id":"c2","chapterTitle":"第二章","isVip":"1","isPay":"1","isVolume":"1"}
        ]}}
        """#
        WebBookMockProtocol.handler = { _ in (200, Data(json.utf8)) }

        var book = Book(bookUrl: "https://api.example.com/book?bookId=b1", name: "书")
        book.tocUrl = "https://api.example.com/toc"
        let chapters = try await WebBook.getChapterListAwait(
            bookSource: makeSource(), book: book, context: context()
        )
        #expect(chapters.count == 2)
        #expect(chapters[0].title == "第一章")
        #expect(chapters[0].url == "https://api.example.com/content?cid=c1")
        #expect(chapters[0].isVip == false)
        #expect(chapters[1].isVip == true)
        #expect(chapters[1].isVolume == true)
        #expect(chapters[1].index == 1)
    }

    @Test func contentEndToEnd() async throws {
        let json = #"{"content":"三十年河东，三十年河西，莫欺少年穷。"}"#
        WebBookMockProtocol.handler = { _ in (200, Data(json.utf8)) }

        var book = Book(bookUrl: "https://api.example.com/book?bookId=b1", name: "书")
        book.tocUrl = "https://api.example.com/toc"
        let chapter = Chapter(
            url: "https://api.example.com/content?cid=c1",
            title: "第一章", baseUrl: "https://api.example.com/content", bookUrl: book.bookUrl, index: 0
        )
        let content = try await WebBook.getContentAwait(
            bookSource: makeSource(), book: book, chapter: chapter, context: context()
        )
        #expect(content.contains("三十年河东"))
    }
}
