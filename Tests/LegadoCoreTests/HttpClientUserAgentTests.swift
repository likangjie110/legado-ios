import Foundation
import Testing
@testable import LegadoCore

/// 捕获请求的 User-Agent（每套件独立协议类，串行执行避免静态污染）。
final class UserAgentMockProtocol: URLProtocol {
    static var lastRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lastRequest = request
        let resp = HTTPURLResponse(
            url: request.url ?? URL(string: "https://ua.mock")!,
            statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("{}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite("HttpClientUserAgent", .serialized)
struct HttpClientUserAgentTests {
    private func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [UserAgentMockProtocol.self]
        return URLSession(configuration: config)
    }

    @Test("userAgentProvider 注入到请求头")
    func providerInjected() async throws {
        UserAgentMockProtocol.lastRequest = nil
        let client = HttpClient(session: makeSession())
        client.userAgentProvider = { "Legado/1.0" }
        _ = try await client.request(url: "https://ua.example.com/x")
        #expect(UserAgentMockProtocol.lastRequest?.value(forHTTPHeaderField: "User-Agent") == "Legado/1.0")
    }

    @Test("调用方显式 UA 优先")
    func callerHeaderWins() async throws {
        UserAgentMockProtocol.lastRequest = nil
        let client = HttpClient(session: makeSession())
        client.userAgentProvider = { "Legado/1.0" }
        _ = try await client.request(url: "https://ua.example.com/x", headers: ["User-Agent": "custom"])
        #expect(UserAgentMockProtocol.lastRequest?.value(forHTTPHeaderField: "User-Agent") == "custom")
    }

    @Test("provider 为空不注入")
    func emptyProviderNoInject() async throws {
        UserAgentMockProtocol.lastRequest = nil
        let client = HttpClient(session: makeSession())
        client.userAgentProvider = { nil }
        _ = try await client.request(url: "https://ua.example.com/x")
        #expect(UserAgentMockProtocol.lastRequest?.value(forHTTPHeaderField: "User-Agent") == nil)
    }
}
