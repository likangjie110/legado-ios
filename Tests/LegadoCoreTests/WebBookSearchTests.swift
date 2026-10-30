import Testing
import Foundation
@testable import LegadoCore

// MARK: - Mock URLProtocol（按 host 路由：nil 返回 → 模拟网络失败）

final class WebBookSearchMockProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data)?)?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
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

private func makeSearchMockSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [WebBookSearchMockProtocol.self]
    return URLSession(configuration: config)
}

/// 多源搜索容错：单源失败（TLS/证书/403/超时）不中断整体
@Suite(.serialized)
struct WebBookSearchTests {

    private func makeSource(_ name: String, url: String, searchHost: String) -> BookSource {
        var s = BookSource()
        s.bookSourceUrl = url
        s.bookSourceName = name
        s.searchUrl = #"https://\#(searchHost)/search,{"method":"POST","body":{"key":"{{key}}"}}"#
        s.ruleSearch = #"""
        {"bookList":"$.content.content","name":"$.title","author":"$.author",
         "bookUrl":"$.id@js:'https://\#(searchHost)/book?bid='+result",
         "intro":"$.desc","lastChapter":"$.newestChapter","kind":"$.kind"}
        """#
        return s
    }

    private func context() -> WebBook.Context {
        WebBook.Context(client: HttpClient(session: makeSearchMockSession()))
    }

    @Test func mixedSuccessAndFailure() async throws {
        let json = #"""
        {"content":{"content":[
          {"id":"b1","title":"斗破苍穹","author":"天蚕土豆","desc":"简介","kind":"玄幻","newestChapter":"第100章"}
        ]}}
        """#
        // 好源返回 200；坏源 host 返回 nil → 网络失败
        WebBookSearchMockProtocol.handler = { req in
            if req.url?.host == "bad.example.com" { return nil }
            return (200, Data(json.utf8))
        }
        let sources = [
            makeSource("好源A", url: "https://ok1.example.com", searchHost: "ok1.example.com"),
            makeSource("坏源", url: "https://bad.example.com", searchHost: "bad.example.com")
        ]
        let summary = await WebBookSearch.searchAll(sources: sources, key: "斗破", context: context())

        #expect(summary.results.count == 1)
        #expect(summary.results[0].name == "斗破苍穹")
        #expect(summary.failures.count == 1)
        #expect(summary.failures[0].sourceName == "坏源")
        #expect(!(summary.failures[0].error ?? "").isEmpty)
        #expect(summary.totalSourceCount == 2)
        #expect(summary.successSourceCount == 1)
    }

    @Test func dedupAcrossSources() async throws {
        let json = #"""
        {"content":{"content":[
          {"id":"b1","title":"斗破苍穹","author":"天蚕土豆","desc":"简介","kind":"玄幻","newestChapter":"第100章"}
        ]}}
        """#
        WebBookSearchMockProtocol.handler = { _ in (200, Data(json.utf8)) }
        // 两个源指向同一站点 → 相同 bookUrl，应去重为 1
        let sources = [
            makeSource("源A", url: "https://ok1.example.com", searchHost: "ok1.example.com"),
            makeSource("源B", url: "https://ok1.example.com", searchHost: "ok1.example.com")
        ]
        let summary = await WebBookSearch.searchAll(sources: sources, key: "斗破", context: context())

        #expect(summary.results.count == 1)
        #expect(summary.failures.isEmpty)
        #expect(summary.successSourceCount == 2)
    }

    @Test func allFailKeepsFailures() async throws {
        WebBookSearchMockProtocol.handler = { _ in nil }
        let sources = [
            makeSource("坏1", url: "https://bad1.example.com", searchHost: "bad1.example.com"),
            makeSource("坏2", url: "https://bad2.example.com", searchHost: "bad2.example.com")
        ]
        let summary = await WebBookSearch.searchAll(sources: sources, key: "斗破", context: context())

        #expect(summary.results.isEmpty)
        #expect(summary.failures.count == 2)
        #expect(summary.successSourceCount == 0)
    }

    @Test func emptySources() async throws {
        let summary = await WebBookSearch.searchAll(sources: [], key: "斗破", context: context())
        #expect(summary.results.isEmpty)
        #expect(summary.failures.isEmpty)
        #expect(summary.totalSourceCount == 0)
    }

    // MARK: - searchStream（P0-A 异步递增加载）

    /// 流按源逐个 yield：2 好 1 坏 → 3 个元素，含 1 个失败
    @Test func streamYieldsPerSource() async throws {
        let json = #"""
        {"content":{"content":[
          {"id":"b1","title":"斗破苍穹","author":"天蚕土豆","desc":"简介","kind":"玄幻","newestChapter":"第100章"}
        ]}}
        """#
        WebBookSearchMockProtocol.handler = { req in
            if req.url?.host == "bad.example.com" { return nil }
            return (200, Data(json.utf8))
        }
        let sources = [
            makeSource("好源A", url: "https://ok1.example.com", searchHost: "ok1.example.com"),
            makeSource("坏源", url: "https://bad.example.com", searchHost: "bad.example.com"),
            makeSource("好源B", url: "https://ok2.example.com", searchHost: "ok2.example.com"),
        ]
        let stream = await WebBookSearch.searchStream(sources: sources, key: "斗破", context: context())
        var elements: [WebBookSearch.SourceResult] = []
        for await r in stream { elements.append(r) }

        #expect(elements.count == 3, "每个源应 yield 一次")
        let failures = elements.filter { $0.error != nil }
        #expect(failures.count == 1)
        #expect(failures.first?.sourceName == "坏源")
        let books = elements.flatMap { $0.books }
        #expect(books.count == 2)
    }

    /// 消费者端去重：同 bookUrl 多源命中只保留首个
    @Test func streamConsumerDedup() async throws {
        let json = #"""
        {"content":{"content":[
          {"id":"b1","title":"斗破苍穹","author":"天蚕土豆","desc":"简介","kind":"玄幻","newestChapter":"第100章"}
        ]}}
        """#
        WebBookSearchMockProtocol.handler = { _ in (200, Data(json.utf8)) }
        let sources = [
            makeSource("源A", url: "https://ok1.example.com", searchHost: "ok1.example.com"),
            makeSource("源B", url: "https://ok1.example.com", searchHost: "ok1.example.com"),
        ]
        let stream = await WebBookSearch.searchStream(sources: sources, key: "斗破", context: context())
        var seen = Set<String>()
        var books: [SearchBook] = []
        var sourceCount = 0
        for await r in stream {
            sourceCount += 1
            for book in r.books where seen.insert(book.bookUrl).inserted {
                books.append(book)
            }
        }
        #expect(sourceCount == 2)
        #expect(books.count == 1, "相同 bookUrl 应去重")
    }

    /// 消费者提前退出 → 流终止，其余源不再产出（concurrency=1 保证确定性）
    @Test func streamStopsEarlyWhenConsumerBreaks() async throws {
        let json = #"""
        {"content":{"content":[
          {"id":"b1","title":"斗破苍穹","author":"天蚕土豆","desc":"简介","kind":"玄幻","newestChapter":"第100章"}
        ]}}
        """#
        WebBookSearchMockProtocol.handler = { _ in (200, Data(json.utf8)) }
        let sources = [
            makeSource("源A", url: "https://ok1.example.com", searchHost: "ok1.example.com"),
            makeSource("源B", url: "https://ok2.example.com", searchHost: "ok2.example.com"),
            makeSource("源C", url: "https://ok3.example.com", searchHost: "ok3.example.com"),
        ]
        let stream = await WebBookSearch.searchStream(
            sources: sources, key: "斗破", concurrency: 1, context: context())
        let task = Task {
            var count = 0
            for await _ in stream {
                count += 1
                break
            }
            return count
        }
        let count = await task.value
        #expect(count == 1, "消费者提前退出后不应继续收到其余源")
    }
}
