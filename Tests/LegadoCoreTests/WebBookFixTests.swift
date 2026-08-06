import Testing
import Foundation
@testable import LegadoCore

// MARK: - 独立 Mock（避免与其他套件并行冲突）

final class WebBookFixMockProtocol: URLProtocol {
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

// MARK: - 遗留项修复测试

@Suite(.serialized)
struct WebBookFixTests {
    private func context() -> WebBook.Context {
        WebBook.Context(client: HttpClient(session: makeMockSession(protocolClass: WebBookFixMockProtocol.self)))
    }

    /// loginCheckJs：请求后求值（可写入变量）
    @Test func loginCheckJsRuns() async throws {
        SourceBridgeRegistry.reset()
        var s = BookSource()
        s.bookSourceUrl = "https://fix1.example.com"
        s.bookSourceName = "登录源"
        s.searchUrl = "https://api.fix1.com/search"
        s.ruleSearch = #"{"bookList":"$.list","name":"$.name","bookUrl":"$.id"}"#
        s.loginCheckJs = "java.put('checked','yes')"
        let json = #"{"list":[{"id":"b1","name":"书名"}]}"#
        WebBookFixMockProtocol.handler = { _ in (200, Data(json.utf8)) }

        let books = try await WebBook.searchBookAwait(bookSource: s, key: "x", context: context())
        #expect(books.count == 1)
        let bridge = SourceBridgeRegistry.bridge(for: "https://fix1.example.com", client: HttpClient())
        #expect(bridge.get("checked") == "yes")
    }

    /// java 桥跨请求持久化：搜索 put 的 bookId 在取目录时可 get
    @Test func bridgePersistsAcrossCalls() async throws {
        SourceBridgeRegistry.reset()
        var s = BookSource()
        s.bookSourceUrl = "https://fix2.example.com"
        s.bookSourceName = "持久化源"
        s.searchUrl = "https://api.fix2.com/search"
        s.ruleSearch = #"{"bookList":"$.list","name":"$.name","bookUrl":"$.id@js:java.put('bookId', result); 'https://api.fix2.com/book/' + result"}"#
        s.ruleToc = #"{"chapterList":"$.content.content","chapterName":"$.chapterTitle","chapterUrl":"$.id@js: 'https://api.fix2.com/content?bookId=' + java.get('bookId') + '&cid=' + result"}"#
        let searchJSON = #"{"list":[{"id":"b1","name":"书"}]}"#
        let tocJSON = #"{"content":{"content":[{"id":"c1","chapterTitle":"第一章"}]}}"#
        WebBookFixMockProtocol.handler = { req in
            if req.url?.absoluteString.contains("/search") == true { return (200, Data(searchJSON.utf8)) }
            return (200, Data(tocJSON.utf8))
        }

        let books = try await WebBook.searchBookAwait(bookSource: s, key: "x", context: context())
        #expect(books.first?.bookUrl == "https://api.fix2.com/book/b1")

        var book = Book(bookUrl: books.first!.bookUrl, name: "书")
        book.tocUrl = "https://api.fix2.com/toc"
        let chapters = try await WebBook.getChapterListAwait(bookSource: s, book: book, context: context())
        #expect(chapters.first?.url == "https://api.fix2.com/content?bookId=b1&cid=c1")
    }

    /// ruleBookInfo.init：内容重定位后再取字段
    @Test func bookInfoInitRule() async throws {
        SourceBridgeRegistry.reset()
        var s = BookSource()
        s.bookSourceUrl = "https://fix3.example.com"
        s.bookSourceName = "init源"
        s.bookSourceType = 0
        s.searchUrl = "https://api.fix3.com/search"
        s.ruleBookInfo = #"{"init":"$.data.book","name":"$.name","author":"$.author","intro":"$.intro"}"#
        let json = #"{"data":{"book":{"name":"书名","author":"作者","intro":"简介"}}}"#
        WebBookFixMockProtocol.handler = { _ in (200, Data(json.utf8)) }

        var book = Book(bookUrl: "https://api.fix3.com/book/1", name: "")
        book = try await WebBook.getBookInfoAwait(bookSource: s, book: book, context: context())
        #expect(book.name == "书名")
        #expect(book.author == "作者")
        #expect(book.intro == "简介")
    }

    /// formatJs：逐章节 JS 格式化标题
    @Test func formatJsTitles() async throws {
        SourceBridgeRegistry.reset()
        var s = BookSource()
        s.bookSourceUrl = "https://fix4.example.com"
        s.bookSourceName = "format源"
        s.bookSourceType = 0
        s.searchUrl = "https://api.fix4.com/search"
        s.ruleToc = #"{"chapterList":"$.content.content","chapterName":"$.chapterTitle","chapterUrl":"$.id","formatJs":"'第' + index + '章'"}"#
        let json = #"{"content":{"content":[{"id":"c1","chapterTitle":"旧标题一"},{"id":"c2","chapterTitle":"旧标题二"}]}}"#
        WebBookFixMockProtocol.handler = { _ in (200, Data(json.utf8)) }

        var book = Book(bookUrl: "https://api.fix4.com/book/1", name: "书")
        book.tocUrl = "https://api.fix4.com/toc"
        let chapters = try await WebBook.getChapterListAwait(bookSource: s, book: book, context: context())
        #expect(chapters.count == 2)
        #expect(chapters[0].title == "第1章")
        #expect(chapters[1].title == "第2章")
    }

    /// webJs 接线：useWebView/webJs 选项走 WebJsExecutor
    @Test func webJsWiring() async throws {
        final class FakeWebJsExecutor: WebJsExecutor {
            var capturedHTML = ""
            var capturedJS = ""
            func execute(html: String, url: String?, js: String, headers: [String: String]) async throws -> String {
                capturedHTML = html
                capturedJS = js
                return "处理后的正文"
            }
        }
        let fake = FakeWebJsExecutor()
        WebBookFixMockProtocol.handler = { _ in (200, Data("<html><body>原始</body></html>".utf8)) }
        let client = HttpClient(session: makeMockSession(protocolClass: WebBookFixMockProtocol.self))
        let url = AnalyzeUrl(
            mUrl: #"https://x.com/page,{"webView":true,"webJs":"document.body.innerText"}"#,
            baseUrl: "https://x.com/", client: client, webJsExecutor: fake
        )
        url.initUrl()
        let res = try await url.getStrResponse()
        #expect(res.body == "处理后的正文")
        #expect(fake.capturedJS == "document.body.innerText")
        #expect(fake.capturedHTML.contains("原始"))
    }
}
