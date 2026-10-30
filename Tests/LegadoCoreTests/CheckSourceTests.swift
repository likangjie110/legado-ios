import Testing
import Foundation
@testable import LegadoCore

// MARK: - Mock URLProtocol（按 host 路由）

final class CheckSourceMockProtocol: URLProtocol {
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

/// 书源检测（CheckSource）+ 登录 Cookie 注入（WebBook.Context.cookieProvider）。
/// 串行：共享静态 mock handler，并行会互相覆盖。
@Suite(.serialized)
struct CheckSourceTests {

    private let searchJSON = #"""
    {"list":[{"name":"测试书","author":"作者","url":"https://d.example.com/book1","tocUrl":"https://t.example.com/toc"}]}
    """#
    private let tocJSON = #"""
    {"list":[{"name":"第一章","url":"https://c.example.com/ch1"}]}
    """#
    private let emptyList = #"{"list":[]}"#

    private func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CheckSourceMockProtocol.self]
        return URLSession(configuration: config)
    }

    private func context() -> WebBook.Context {
        WebBook.Context(client: HttpClient(session: session()))
    }

    private func makeSource() -> BookSource {
        var s = BookSource()
        s.bookSourceUrl = "https://src.example.com"
        s.bookSourceName = "测试源"
        s.searchUrl = "https://s.example.com/search"
        s.ruleSearch = #"{"bookList":"$.list","name":"$.name","author":"$.author","bookUrl":"$.url","tocUrl":"$.tocUrl"}"#
        s.ruleToc = #"{"chapterList":"$.list","chapterName":"$.name","chapterUrl":"$.url"}"#
        s.ruleContent = "$"
        return s
    }

    /// 全链路成功：搜索 → 目录 → 正文
    /// 注：SearchBook.toBook() 的 tocUrl 恒为 bookUrl（对齐 Android），故目录请求打向 bookUrl 域名
    @Test func checkAllPass() async {
        CheckSourceMockProtocol.handler = { req in
            guard let host = req.url?.host else { return nil }
            switch host {
            case "s.example.com": return (200, Data(searchJSON.utf8))
            case "d.example.com": return (200, Data(tocJSON.utf8)) // bookUrl 页即目录
            case "c.example.com": return (200, Data("正文内容".utf8))
            default: return nil
            }
        }
        let result = await CheckSource.check(source: makeSource(), context: context())
        #expect(result.success == true)
        #expect(result.message == "校验成功")
        #expect(result.invalidGroups.isEmpty)
        #expect(result.respondTime >= 0)
    }

    /// 搜索空结果 → 搜索失效，且不再深入详情
    @Test func emptySearchMarksInvalid() async {
        CheckSourceMockProtocol.handler = { req in
            req.url?.host == "s.example.com" ? (200, Data(emptyList.utf8)) : nil
        }
        let result = await CheckSource.check(source: makeSource(), context: context())
        #expect(result.success == false)
        #expect(result.invalidGroups.contains("搜索失效"))
    }

    /// 无搜索 URL → 搜索链接规则为空
    @Test func noSearchUrlMarksInvalid() async {
        var source = makeSource()
        source.searchUrl = nil
        let result = await CheckSource.check(source: source, context: context())
        #expect(result.invalidGroups.contains("搜索链接规则为空"))
    }

    /// 网络失败 → 网站失效
    @Test func networkFailureMarksInvalid() async {
        CheckSourceMockProtocol.handler = { _ in nil }
        let result = await CheckSource.check(source: makeSource(), context: context())
        #expect(result.success == false)
        #expect(result.invalidGroups.contains("网站失效"))
    }

    /// 发现空结果 → 发现失效（搜索链路正常）
    @Test func emptyExploreMarksInvalid() async {
        var source = makeSource()
        source.exploreUrl = "https://e.example.com/explore"
        CheckSourceMockProtocol.handler = { req in
            guard let host = req.url?.host else { return nil }
            switch host {
            case "s.example.com": return (200, Data(searchJSON.utf8))
            case "e.example.com": return (200, Data(emptyList.utf8))
            default: return nil
            }
        }
        let result = await CheckSource.check(source: source, context: context())
        #expect(result.invalidGroups.contains("发现失效"))
    }

    /// 关闭搜索校验后，无规则源也判成功（配置生效）
    @Test func configOffSkipsChecks() async {
        var source = makeSource()
        source.searchUrl = nil
        let config = CheckSourceConfig(checkSearch: false, checkDiscovery: false)
        let result = await CheckSource.check(source: source, config: config, context: context())
        #expect(result.success == true)
    }

    /// 登录 Cookie 经 cookieProvider 注入请求头
    @Test func cookieInjectedFromProvider() async {
        var captured: String?
        CheckSourceMockProtocol.handler = { req in
            captured = req.value(forHTTPHeaderField: "Cookie")
            return req.url?.host == "s.example.com" ? (200, Data(searchJSON.utf8)) : nil
        }
        let source = makeSource()
        var ctx = context()
        ctx.cookieProvider = { url in
            url == source.bookSourceUrl ? "session=abc" : nil
        }
        _ = try? await WebBook.searchBookAwait(bookSource: source, key: "我的", context: ctx)
        #expect(captured == "session=abc")
    }
}
