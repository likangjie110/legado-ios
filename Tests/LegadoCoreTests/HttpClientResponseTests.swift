import Testing
import Foundation
@testable import LegadoCore

/// HttpClient 响应语义：重定向后必须保留**最终** URL（书源相对链接以它为 base），
/// 并携带响应头供诊断/规则使用。
@Suite(.serialized)
struct HttpClientResponseTests {

    final class RedirectProtocol: URLProtocol {
        static var requestURLs: [String] = []
        static var redirect = true
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let url = request.url!
            Self.requestURLs.append(url.absoluteString)
            if Self.redirect && url.host == "start.example.com" {
                let target = URL(string: "https://final.example.com/book/1")!
                let response = HTTPURLResponse(
                    url: url, statusCode: 302, httpVersion: "HTTP/1.1",
                    headerFields: ["Location": target.absoluteString])!
                client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target),
                                    redirectResponse: response)
                return
            }
            let response = HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/html; charset=utf-8", "X-Trace": "abc123"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data("<html>ok</html>".utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    private func makeClient() -> HttpClient {
        RedirectProtocol.requestURLs = []
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RedirectProtocol.self]
        return HttpClient(session: URLSession(configuration: config))
    }

    @Test func responseCarriesFinalURLAfterRedirect() async throws {
        RedirectProtocol.redirect = true
        let client = makeClient()
        let res = try await client.request(url: "https://start.example.com/a")
        #expect(res.code == 200)
        #expect(res.body.contains("ok"))
        // 修复点：返回最终 URL，而不是请求 URL
        #expect(res.url == "https://final.example.com/book/1")
        #expect(RedirectProtocol.requestURLs.count == 2)
    }

    @Test func responseCarriesHeaders() async throws {
        RedirectProtocol.redirect = false
        let client = makeClient()
        let res = try await client.request(url: "https://direct.example.com/x")
        #expect(res.url == "https://direct.example.com/x")
        let trace = res.headers.first { $0.key.caseInsensitiveCompare("X-Trace") == .orderedSame }
        #expect(trace?.value == "abc123")
        let contentType = res.headers.first { $0.key.caseInsensitiveCompare("Content-Type") == .orderedSame }
        #expect(contentType?.value.contains("text/html") == true)
    }

    @Test func strResponseDefaultsRemainCompatible() {
        // 既有构造点（书源 bridge / 测试）不传 headers 仍可编译且为空
        let r = StrResponse(url: "https://x", body: "b", code: 200, callTime: 1)
        #expect(r.headers.isEmpty)
    }
}
