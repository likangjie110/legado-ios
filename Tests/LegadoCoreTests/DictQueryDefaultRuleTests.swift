import Testing
import Foundation
@testable import LegadoCore

// MARK: - Mock URLProtocol（默认词典规则解析验证）

final class DictQueryDefaultMockProtocol: URLProtocol {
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

/// 验证内置默认词典规则（有道 jsonapi）的 JSONPath 解析路径。
/// 串行：独立静态 mock handler，且与其它 suite 隔离，避免并发互相覆盖。
@Suite(.serialized)
struct DictQueryDefaultRuleTests {

    private func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DictQueryDefaultMockProtocol.self]
        return URLSession(configuration: config)
    }

    @Test("默认词典规则解析到释义文本")
    func defaultRuleExtractsDefinition() async {
        DictQueryDefaultMockProtocol.handler = { _ in
            let json = #"{"ec":{"word":{"trs":[{"tr":[{"l":{"i":["释义文本"]}}]}]}}}"#
            return (200, Data(json.utf8))
        }
        let rule = DefaultData.defaultDictRules[0]
        var dictRule = DictRule()
        dictRule.name = rule.name
        dictRule.urlRule = rule.urlRule
        dictRule.showRule = rule.showRule
        dictRule.enabled = true
        let results = await DictQuery.query(word: "词", rules: [dictRule], client: HttpClient(session: session()))
        #expect(results.count == 1)
        #expect(results[0].ruleName == "有道词典")
        #expect(results[0].content == "释义文本")
        #expect(results[0].error == nil)
    }
}
