import Testing
import Foundation
@testable import LegadoCore

/// WebDAV 传输安全（P1）：备份/同步独立 TLS 策略，默认拒绝明文 HTTP，Basic 凭证不随明文发送。
@Suite(.serialized)
struct WebDavSecurityTests {
    @Test func listUsesPROPFINDWithDepthAndAuthorization() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [WebDavSecurityMockProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        WebDavSecurityMockProtocol.lastRequest = nil
        let client = WebDavClient(
            config: WebDavConfig(baseURL: "https://dav.example.com", username: "u", password: "p"),
            client: HttpClient(session: session, tlsPolicy: .standard))
        _ = try await client.list("backup/")
        #expect(WebDavSecurityMockProtocol.lastRequest?.httpMethod == "PROPFIND")
        #expect(WebDavSecurityMockProtocol.lastRequest?.value(forHTTPHeaderField: "Depth") == "1")
        #expect(WebDavSecurityMockProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization") == "Basic dTpw")
    }
    @Test func httpsBaseURLIsAccepted() {
        #expect(WebDavClient.validateBaseURL("https://dav.example.com/remote.php", allowInsecureHTTP: false) == nil)
    }

    @Test func httpBaseURLIsRejectedByDefault() {
        #expect(WebDavClient.validateBaseURL("http://dav.example.com", allowInsecureHTTP: false) == .insecureTransport)
    }

    @Test func httpBaseURLRequiresExplicitOptIn() {
        #expect(WebDavClient.validateBaseURL("http://dav.example.com", allowInsecureHTTP: true) == nil)
    }

    @Test func nonHTTPBaseURLIsRejected() {
        #expect(WebDavClient.validateBaseURL("ftp://dav.example.com", allowInsecureHTTP: true) == .invalidURL)
        #expect(WebDavClient.validateBaseURL("", allowInsecureHTTP: true) == .invalidURL)
    }

    @Test func insecureRequestFailsBeforeNetwork() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [WebDavSecurityMockProtocol.self]
        WebDavSecurityMockProtocol.requestCount = 0
        let client = WebDavClient(
            config: WebDavConfig(baseURL: "http://dav.example.com", username: "u", password: "p"),
            client: HttpClient(session: URLSession(configuration: config))
        )
        await #expect(throws: WebDavClient.WebDavError.insecureTransport) {
            try await client.put("backup.json", data: Data("x".utf8))
        }
        #expect(WebDavSecurityMockProtocol.requestCount == 0, "不安全地址必须在发请求前被拒绝")
    }

    @Test func defaultClientUsesStandardTLSPolicy() {
        let client = WebDavClient(config: WebDavConfig(baseURL: "https://dav.example.com", username: "u", password: "p"))
        #expect(client.tlsPolicy == .standard, "WebDAV 默认不得复用书源的 trustAll 客户端")
    }

    @Test func httpClientPolicyIsExplicit() {
        #expect(HttpClient(tlsPolicy: .standard).tlsPolicy == .standard)
        #expect(HttpClient(tlsPolicy: .trustAll).tlsPolicy == .trustAll)
    }
}

final class WebDavSecurityMockProtocol: URLProtocol {
    static var requestCount = 0
    static var lastRequest: URLRequest?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requestCount += 1
        Self.lastRequest = request
        let response = HTTPURLResponse(url: request.url!, statusCode: 207, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("<multistatus/>".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
