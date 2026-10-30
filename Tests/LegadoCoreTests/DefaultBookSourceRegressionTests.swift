import Testing
import Foundation
@testable import LegadoCore

/// 内置真实书源回归：使用随包发布的 defaultBookSources.json（真实站点规则），
/// 仅把网络响应用 mock 固定，验证规则可解析、搜索/目录链路可用。
final class DefaultSourceMockProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data)?)?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let (code, data) = Self.handler?(request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://kaixin7days.com")!,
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
struct DefaultBookSourceRegressionTests {
    private func bundledSources() throws -> [BookSource] {
        let url = try #require(Bundle.module.url(forResource: "defaultBookSources", withExtension: "json"),
                               "内置 defaultBookSources.json 未打包")
        let data = try Data(contentsOf: url)
        let json = try #require(String(data: data, encoding: .utf8))
        return BookSourceImporter.parse(json)
    }

    private func context() -> WebBook.Context {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DefaultSourceMockProtocol.self]
        return WebBook.Context(client: HttpClient(session: URLSession(configuration: config)))
    }

    @Test func shippedSourcesParseWithUsableRules() throws {
        let sources = try bundledSources()
        #expect(!sources.isEmpty)
        for source in sources {
            #expect(!source.bookSourceUrl.isEmpty)
            if let header = source.header, !header.isEmpty {
                let data = try #require(header.data(using: .utf8))
                #expect((try? JSONSerialization.jsonObject(with: data)) is [String: Any],
                        "\(source.bookSourceName) header 应为 JSON 对象")
            }
            if let rule = source.ruleSearch, !rule.isEmpty {
                #expect(source.getSearchRule() != nil, "\(source.bookSourceName) 搜索规则应可解码")
            }
            if let rule = source.ruleToc, !rule.isEmpty {
                #expect(source.getTocRule() != nil, "\(source.bookSourceName) 目录规则应可解码")
            }
        }
    }

    @Test func shippedAudioSourceSearchAndTocEndToEnd() async throws {
        // 不调用全局 SourceBridgeRegistry.reset()：会清掉并行套件的 bridge 状态。
        // 该源 URL 唯一，bridge 仅在本测试内使用。
        let source = try #require(try bundledSources().first)
        let searchJSON = #"""
        {"statusCode":200,"content":{"content":[
          {"id":"book-1","title":"真实源书名","author":"真实源作者","desc":"简介","newestChapter":"第一章",
           "cover":"{\"storeFilePath\":\"cover/1.jpg\"}"}
        ]}}
        """#
        let tocJSON = #"""
        {"statusCode":200,"content":{"content":[
          {"id":"chapter-1","chapterTitle":"第一章 测试"}
        ]}}
        """#
        DefaultSourceMockProtocol.handler = { req in
            let url = req.url?.absoluteString ?? ""
            if url.contains("getAllChapterByBookId") {
                return (200, Data(tocJSON.utf8))
            }
            return (200, Data(searchJSON.utf8))
        }

        let books = try await WebBook.searchBookAwait(bookSource: source, key: "测试", context: context())
        let searchBook = try #require(books.first)
        #expect(searchBook.name == "真实源书名")
        #expect(searchBook.author == "真实源作者")
        #expect(searchBook.bookUrl.contains("getAllChapterByBookId"))

        var book = Book(bookUrl: searchBook.bookUrl, name: searchBook.name)
        book.tocUrl = searchBook.tocUrl.isEmpty ? searchBook.bookUrl : searchBook.tocUrl
        let chapters = try await WebBook.getChapterListAwait(
            bookSource: source, book: book, context: context())
        let chapter = try #require(chapters.first)
        #expect(chapters.count == 1)
        #expect(chapter.title == "第一章 测试")
        #expect(chapter.index == 0)
        #expect(chapter.url.contains("chapterId=chapter-1"))
    }
}
