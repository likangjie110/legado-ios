import Testing
import Foundation
@testable import LegadoCore

// MARK: - Mock URLProtocol（词典查询）

final class DictQueryMockProtocol: URLProtocol {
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

/// 词典规则查询（DictQuery）。串行：共享静态 mock handler，并行会互相覆盖。
@Suite(.serialized)
struct DictQueryTests {

    private func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DictQueryMockProtocol.self]
        return URLSession(configuration: config)
    }

    private func rule(_ name: String, urlRule: String, showRule: String) -> DictRule {
        var r = DictRule()
        r.name = name
        r.urlRule = urlRule
        r.showRule = showRule
        r.enabled = true
        return r
    }

    @Test func queryExtractsShowRule() async {
        DictQueryMockProtocol.handler = { _ in
            let json = #"{"data":{"definition":"名词：示例释义"}}"#
            return (200, Data(json.utf8))
        }
        let rules = [rule("示例词典", urlRule: "https://dict.example.com/lookup?w={{key}}", showRule: "$.data.definition")]
        let results = await DictQuery.query(word: "示例", rules: rules, client: HttpClient(session: session()))
        #expect(results.count == 1)
        #expect(results[0].ruleName == "示例词典")
        #expect(results[0].content == "名词：示例释义")
        #expect(results[0].error == nil)
    }

    @Test func multipleRulesParallel() async {
        DictQueryMockProtocol.handler = { req in
            let word = req.url?.host == "a.example.com" ? "甲" : "乙"
            let json = #"{"w":"\#(word)"}"#
            return (200, Data(json.utf8))
        }
        let rules = [
            rule("词典A", urlRule: "https://a.example.com/lookup?w={{key}}", showRule: "$.w"),
            rule("词典B", urlRule: "https://b.example.com/lookup?w={{key}}", showRule: "$.w")
        ]
        let results = await DictQuery.query(word: "词", rules: rules, client: HttpClient(session: session()))
        #expect(results.count == 2)
        #expect(results[0].ruleName == "词典A")
        #expect(results[0].content == "甲")
        #expect(results[1].ruleName == "词典B")
        #expect(results[1].content == "乙")
    }

    @Test func emptyWordOrRulesReturnsEmpty() async {
        let rules = [rule("词典", urlRule: "https://a.example.com/lookup?w={{key}}", showRule: "$.w")]
        #expect(await DictQuery.query(word: "", rules: rules, client: HttpClient(session: session())).isEmpty)
        #expect(await DictQuery.query(word: "词", rules: [], client: HttpClient(session: session())).isEmpty)
    }

    @Test func networkFailureReturnsError() async {
        DictQueryMockProtocol.handler = { _ in nil } // 模拟网络失败
        let rules = [rule("坏词典", urlRule: "https://bad.example.com/lookup?w={{key}}", showRule: "$.data")]
        let results = await DictQuery.query(word: "词", rules: rules, client: HttpClient(session: session()))
        #expect(results.count == 1)
        #expect(results[0].error != nil)
    }
}
