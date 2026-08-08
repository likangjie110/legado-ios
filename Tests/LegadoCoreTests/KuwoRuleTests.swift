import Testing
import Foundation
@testable import LegadoCore

// MARK: - Mock URLProtocol（kuwo 全链路：search / chapters / detail 按 path 路由）

final class KuwoMockProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data)?)?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let (code, data) = Self.handler?(request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let resp = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil,
                                   headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// 回归：规则字符串含 `{{$.book_id}}` 内嵌 jsonPath（kuwo 书源模式）时，
/// bookUrl/chapterUrl/tocUrl 必须产出真实 URL，而不是回退到 baseUrl（搜索 URL）。
/// 原缺陷：getString 字典快捷分支在 makeUpRule 替换后误判 isPlainKey → 返回空
/// → bookUrl 变搜索 URL → 章节 URL 全部相同 → TOC ForEach 重复 ID 崩溃。
@Suite(.serialized)
struct KuwoRuleRegressionTests {

    private func kuwoSource() -> BookSource {
        var s = BookSource()
        s.bookSourceUrl = "http://appi.kuwo.cn"
        s.bookSourceName = "酷我小说"
        s.searchUrl = "/novels/api/book/search?keyword={{key}}&pi={{page}}&ps=30"
        s.ruleSearch = #"""
        {"author":"$.author_name","bookList":"$.data","bookUrl":"/novels/api/book/{{$.book_id}}",
         "coverUrl":"$.cover_url","intro":"$.intro","kind":"{{$.category_name}},{{$.status}}@js:result.replace(/30/,\"连载\").replace(/50/,\"完结\")",
         "name":"$.title","wordCount":"$.all_words"}
        """#
        s.ruleBookInfo = #"""
        {"author":"$.author_name","coverUrl":"$.cover_url","init":"$.data","intro":"$.intro",
         "lastChapter":"$.new_chapter_name","name":"$.title",
         "tocUrl":"/novels/api/book/{{$.book_id}}/chapters?paging=0","wordCount":"$.all_words"}
        """#
        s.ruleToc = #"""
        {"chapterList":"$.data","chapterName":"$.chapter_title##正文卷.|正文.|VIP卷.|默认卷.|卷_|VIP章节.|免费章节.|章节目录.|最新章节.|[\\(（【].*?[求更票谢乐发订合补加架字修Kk].*?[】）\\)]",
         "chapterUrl":"/novels/api/book/{{$.book_id}}/chapters/{{$.chapter_id}}",
         "updateTime":"{{$.volume_name}}•{{$.original_words}}字"}
        """#
        return s
    }

    private func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [KuwoMockProtocol.self]
        return URLSession(configuration: config)
    }

    @Test func kuwoSearchProducesDetailUrl() async throws {
        let searchJSON = #"{"data":[{"book_id":1001,"title":"完美世界","author_name":"辰东","intro":"简介","cover_url":"http://x/cover.jpg","category_name":"玄幻","status":30,"all_words":"300万"}]}"#
        KuwoMockProtocol.handler = { _ in (200, Data(searchJSON.utf8)) }
        let context = WebBook.Context(client: HttpClient(session: session()))

        let books = try await WebBook.searchBookAwait(bookSource: kuwoSource(), key: "完美世界", context: context)

        #expect(books.count == 1)
        guard let first = books.first else { return }
        #expect(first.name == "完美世界")
        // 关键：bookUrl 必须是详情 URL，而不是回退到搜索 URL
        #expect(first.bookUrl == "http://appi.kuwo.cn/novels/api/book/1001")
    }

    @Test func kuwoBookInfoAppliesTocUrl() async throws {
        let detailJSON = #"{"data":{"book_id":1001,"title":"完美世界","author_name":"辰东","intro":"简介"}}"#
        KuwoMockProtocol.handler = { _ in (200, Data(detailJSON.utf8)) }
        let context = WebBook.Context(client: HttpClient(session: session()))
        var book = Book()
        book.bookUrl = "http://appi.kuwo.cn/novels/api/book/1001"
        book.tocUrl = book.bookUrl

        let info = try await WebBook.getBookInfoAwait(bookSource: kuwoSource(), book: book, context: context)

        // ruleBookInfo.tocUrl 应用：目录应指向 chapters API，而不是详情页
        #expect(info.tocUrl == "http://appi.kuwo.cn/novels/api/book/1001/chapters?paging=0")
    }

    @Test func kuwoTocProducesDistinctChapterUrls() async throws {
        let tocJSON = #"{"data":[{"book_id":1001,"chapter_id":501,"chapter_title":"第一章 起始"},{"book_id":1001,"chapter_id":502,"chapter_title":"第二章 石村"}]}"#
        KuwoMockProtocol.handler = { _ in (200, Data(tocJSON.utf8)) }
        let context = WebBook.Context(client: HttpClient(session: session()))
        var book = Book()
        book.bookUrl = "http://appi.kuwo.cn/novels/api/book/1001"
        book.tocUrl = "http://appi.kuwo.cn/novels/api/book/1001/chapters?paging=0"

        let chapters = try await WebBook.getChapterListAwait(bookSource: kuwoSource(), book: book, context: context)

        #expect(chapters.count == 2)
        if chapters.count == 2 {
            #expect(chapters[0].url == "http://appi.kuwo.cn/novels/api/book/1001/chapters/501")
            #expect(chapters[1].url == "http://appi.kuwo.cn/novels/api/book/1001/chapters/502")
            #expect(chapters[0].title == "第一章 起始")
            #expect(chapters[1].title == "第二章 石村")
            // 章节 URL 必须互不相同（原缺陷：全部等于 baseUrl → ForEach 重复 ID）
            #expect(Set(chapters.map(\.url)).count == 2)
        }
    }

    @Test func plainKeyWithRegexStillWorks() throws {
        // 纯键 + ## 正则的规则（dict 快捷分支）不受影响且应应用正则
        let dict: [String: Any] = ["title": "完美世界（连载中）"]
        let bridge = DefaultJavaSourceBridge()
        let engine = LegadoScriptEngine(bridge: bridge)
        let rule = AnalyzeRule(variables: [:], source: bridge, engine: engine)
        rule.setContent(dict, baseUrl: "http://appi.kuwo.cn/")
        #expect(rule.getString("title##（.*）") == "完美世界")
    }
}
