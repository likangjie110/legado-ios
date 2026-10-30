import Testing
import Foundation
@testable import LegadoCore

/// 目录分页合并（P1）：多页索引连续、URL 去重、nextTocUrl 防循环、页数上限截断可诊断。
final class TocPaginationMockProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data)?)?
    static var requestCount = 0

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requestCount += 1
        guard let (code, data) = Self.handler?(request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://toc.example.com")!,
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
struct WebBookTocPaginationTests {
    private func context() -> WebBook.Context {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TocPaginationMockProtocol.self]
        return WebBook.Context(client: HttpClient(session: URLSession(configuration: config)))
    }

    private func source() -> BookSource {
        var s = BookSource()
        s.bookSourceUrl = "https://toc.example.com"
        s.bookSourceName = "目录源"
        s.bookSourceType = 0
        s.ruleToc = #"{"chapterList":"$.list","chapterName":"$.t","chapterUrl":"$.u","nextTocUrl":"$.next"}"#
        return s
    }

    private func book() -> Book {
        var b = Book(bookUrl: "https://toc.example.com/book/1", name: "书")
        b.tocUrl = "https://toc.example.com/p1"
        return b
    }

    @Test func multiPageIndexesAreContinuous() async throws {
        TocPaginationMockProtocol.requestCount = 0
        TocPaginationMockProtocol.handler = { req in
            let url = req.url?.absoluteString ?? ""
            if url.hasSuffix("/p2") {
                return (200, Data(#"{"list":[{"t":"C","u":"https://toc.example.com/c/3"}],"next":""}"#.utf8))
            }
            return (200, Data(#"{"list":[{"t":"A","u":"https://toc.example.com/c/1"},{"t":"B","u":"https://toc.example.com/c/2"}],"next":"https://toc.example.com/p2"}"#.utf8))
        }

        let result = try await WebBook.getChapterListResultAwait(bookSource: source(), book: book(), context: context())
        #expect(result.chapters.map(\.title) == ["A", "B", "C"])
        #expect(result.chapters.map(\.index) == [0, 1, 2])
        #expect(!result.truncated)
    }

    @Test func duplicateChapterUrlsAcrossPagesAreDropped() async throws {
        TocPaginationMockProtocol.requestCount = 0
        TocPaginationMockProtocol.handler = { req in
            let url = req.url?.absoluteString ?? ""
            if url.hasSuffix("/p2") {
                // 第二页重复上一页末章（B），再追加 C
                return (200, Data(#"{"list":[{"t":"B","u":"https://toc.example.com/c/2"},{"t":"C","u":"https://toc.example.com/c/3"}],"next":""}"#.utf8))
            }
            return (200, Data(#"{"list":[{"t":"A","u":"https://toc.example.com/c/1"},{"t":"B","u":"https://toc.example.com/c/2"}],"next":"https://toc.example.com/p2"}"#.utf8))
        }

        let chapters = try await WebBook.getChapterListAwait(bookSource: source(), book: book(), context: context())
        #expect(chapters.map(\.url) == ["https://toc.example.com/c/1", "https://toc.example.com/c/2", "https://toc.example.com/c/3"])
        #expect(chapters.map(\.index) == [0, 1, 2])
    }

    @Test func nextTocUrlCycleStopsInsteadOfLoopingForever() async throws {
        TocPaginationMockProtocol.requestCount = 0
        TocPaginationMockProtocol.handler = { _ in
            (200, Data(#"{"list":[{"t":"A","u":"https://toc.example.com/c/1"}],"next":"https://toc.example.com/p1"}"#.utf8))
        }

        let result = try await WebBook.getChapterListResultAwait(bookSource: source(), book: book(), context: context())
        #expect(result.chapters.count == 1)
        #expect(TocPaginationMockProtocol.requestCount == 1)
        #expect(!result.truncated)
    }

    @Test func pageLimitMarksResultTruncated() async throws {
        TocPaginationMockProtocol.requestCount = 0
        TocPaginationMockProtocol.handler = { req in
            let url = req.url?.absoluteString ?? ""
            let page = Int(url.filter(\.isNumber)) ?? 1
            let next = "https://toc.example.com/p\(page + 1)"
            let json = #"{"list":[{"t":"第\#(page)章","u":"https://toc.example.com/c/\#(page)"}],"next":"\#(next)"}"#
            return (200, Data(json.utf8))
        }

        let result = try await WebBook.getChapterListResultAwait(bookSource: source(), book: book(), context: context())
        #expect(result.chapters.count == WebBook.maxTocPages)
        #expect(result.truncated)
        #expect(TocPaginationMockProtocol.requestCount == WebBook.maxTocPages)
    }
}
