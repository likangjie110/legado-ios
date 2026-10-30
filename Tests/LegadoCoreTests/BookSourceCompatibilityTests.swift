import Testing
import Foundation
@testable import LegadoCore

/// 书源兼容（P1）：列表规则模板补全、source.header 注入、jsLib 预加载。
final class SourceCompatMockProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data)?)?
    static var lastRequest: URLRequest?
    static var requestedURLs: [String] = []
    static var libRequestHeaders: [String: String]?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lastRequest = request
        let url = request.url?.absoluteString ?? ""
        Self.requestedURLs.append(url)
        if url.contains("/lib.js") {
            Self.libRequestHeaders = request.allHTTPHeaderFields
        }
        guard let (code, data) = Self.handler?(request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://compat.example.com")!,
            statusCode: code, httpVersion: nil,
            headerFields: ["Content-Type": "application/json; charset=utf-8"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite(.serialized)
struct BookSourceCompatibilityTests {
    private func context() -> WebBook.Context {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SourceCompatMockProtocol.self]
        return WebBook.Context(client: HttpClient(session: URLSession(configuration: config)))
    }

    private func source() -> BookSource {
        var s = BookSource()
        s.bookSourceUrl = "https://compat.example.com"
        s.bookSourceName = "兼容源"
        s.bookSourceType = 0
        s.searchUrl = "https://compat.example.com/search"
        s.ruleSearch = #"{"bookList":"$.list","name":"$.name","bookUrl":"$.id"}"#
        return s
    }

    @Test func listRuleTemplateIsExpandedBeforeDispatch() {
        final class LiteralJSExecutor: JSScriptExecutor {
            func evaluate(_ script: String, bindings: [String: Any]) -> Any? {
                let trimmed = script.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.count >= 2, trimmed.hasPrefix("'"), trimmed.hasSuffix("'") else { return nil }
                return String(trimmed.dropFirst().dropLast())
            }
        }
        let rule = AnalyzeRule(engine: LiteralJSExecutor())
        rule.setContent("<li>A</li><li>B</li>")

        let elements = rule.getElements("{{'<li>(.*?)</li>'}}")

        #expect(elements.count == 2, "列表规则中的 {{...}} 模板必须先展开再分发")
    }

    @Test func sourceHeaderIsInjectedIntoRequests() async throws {
        SourceCompatMockProtocol.lastRequest = nil
        SourceCompatMockProtocol.handler = { _ in
            (200, Data(#"{"list":[{"id":"b1","name":"书"}]}"#.utf8))
        }
        var s = source()
        s.header = #"{"X-Source-Header":"yes","Cookie":"sid=1"}"#

        _ = try await WebBook.searchBookAwait(bookSource: s, key: "x", context: context())

        let req = SourceCompatMockProtocol.lastRequest
        #expect(req?.value(forHTTPHeaderField: "X-Source-Header") == "yes")
        #expect(req?.value(forHTTPHeaderField: "Cookie") == "sid=1")
    }

    @Test func jsLibFunctionsAreAvailableInRuleJS() async throws {
        SourceCompatMockProtocol.handler = { _ in
            (200, Data(#"{"list":[{"id":"b1","name":"书名"}]}"#.utf8))
        }
        var s = source()
        s.jsLib = "function tag(s) { return '《' + s + '》'; }"
        s.ruleSearch = #"{"bookList":"$.list","name":"$.name@js: tag(result)","bookUrl":"$.id"}"#

        let books = try await WebBook.searchBookAwait(bookSource: s, key: "x", context: context())

        #expect(books.first?.name == "《书名》", "规则 JS 应能调用 jsLib 定义的函数")
    }

    @Test func sourceHeaderIsAppliedToJavaAjax() async throws {
        SourceCompatMockProtocol.lastRequest = nil
        SourceCompatMockProtocol.handler = { req in
            if req.url?.absoluteString.contains("/inner") == true {
                return (200, Data("inner-body".utf8))
            }
            return (200, Data(#"{"list":[{"id":"b1","name":"书名"}]}"#.utf8))
        }
        var s = source()
        s.header = #"{"X-Source-Header":"yes"}"#
        s.ruleSearch = #"{"bookList":"$.list","name":"$.name@js: java.ajax('https://compat.example.com/inner')","bookUrl":"$.id"}"#

        let books = try await WebBook.searchBookAwait(bookSource: s, key: "x", context: context())

        #expect(books.first?.name == "inner-body")
        #expect(SourceCompatMockProtocol.lastRequest?.value(forHTTPHeaderField: "X-Source-Header") == "yes",
                "java.ajax 属于书源请求，必须同样携带 source.header")
    }

    @Test func remoteJsLibIsFetchedBeforeRuleJS() async throws {
        SourceCompatMockProtocol.requestedURLs = []
        SourceCompatMockProtocol.libRequestHeaders = nil
        SourceCompatMockProtocol.handler = { req in
            if req.url?.absoluteString.contains("/lib.js") == true {
                return (200, Data("function tag(s) { return '【' + s + '】'; }".utf8))
            }
            return (200, Data(#"{"list":[{"id":"b1","name":"书名"}]}"#.utf8))
        }
        var s = source()
        s.header = #"{"X-Source-Header":"yes"}"#
        s.jsLib = "https://compat.example.com/lib.js"
        s.ruleSearch = #"{"bookList":"$.list","name":"$.name@js: tag(result)","bookUrl":"$.id"}"#

        let books = try await WebBook.searchBookAwait(bookSource: s, key: "x", context: context())

        #expect(books.first?.name == "【书名】", "jsLib 为远程脚本时应先抓取再求值")
        #expect(SourceCompatMockProtocol.requestedURLs.contains { $0.contains("/lib.js") })
        #expect(SourceCompatMockProtocol.libRequestHeaders?["X-Source-Header"] == "yes",
                "远程 jsLib 抓取应携带 source.header")

        // 同一书源再次调用不应重复抓取 jsLib（按源码 URL 缓存）
        _ = try await WebBook.searchBookAwait(bookSource: s, key: "y", context: context())
        let libRequests = SourceCompatMockProtocol.requestedURLs.filter { $0.contains("/lib.js") }
        #expect(libRequests.count == 1, "远程 jsLib 应缓存，实际抓取 \(libRequests.count) 次")
    }

    @Test func invalidHeaderJSONDoesNotCrash() async throws {
        SourceCompatMockProtocol.handler = { _ in
            (200, Data(#"{"list":[{"id":"b1","name":"书"}]}"#.utf8))
        }
        var s = source()
        s.header = "not-json"

        let books = try await WebBook.searchBookAwait(bookSource: s, key: "x", context: context())
        #expect(books.count == 1)
    }
}
