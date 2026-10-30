import Testing
import Foundation
@testable import LegadoCore

/// WebServer 安全修复（T1）：鉴权/Origin/图片代理白名单/目录穿越
struct WebServerSecurityTests {

    // MARK: - LegadoWebServer 纯逻辑

    @Test func staticPathClassification() {
        #expect(LegadoWebServer.isStaticPath("/"))
        #expect(LegadoWebServer.isStaticPath("/index.html"))
        #expect(LegadoWebServer.isStaticPath("/assets/app.js"))
        #expect(LegadoWebServer.isStaticPath("/favicon.ico"))
        #expect(!LegadoWebServer.isStaticPath("/getBookshelf"))
        #expect(!LegadoWebServer.isStaticPath("/api/books"))
        #expect(!LegadoWebServer.isStaticPath("/searchBook"))
    }

    @Test func authorization() {
        let server = LegadoWebServer(port: 0, router: WebServerRouter(), authToken: "secret-token")
        let okHeader = WebRequest(method: "GET", path: "/getBookshelf",
                                  headers: ["Authorization": "Bearer secret-token"])
        #expect(server.isAuthorized(okHeader))
        let okQuery = WebRequest(method: "GET", path: "/getBookshelf", query: ["token": "secret-token"])
        #expect(server.isAuthorized(okQuery))
        let bad = WebRequest(method: "GET", path: "/getBookshelf", headers: ["Authorization": "Bearer wrong"])
        #expect(!server.isAuthorized(bad))
        let none = WebRequest(method: "GET", path: "/getBookshelf")
        #expect(!server.isAuthorized(none))
    }

    @Test func originAllowlist() {
        let server = LegadoWebServer(port: 0, router: WebServerRouter(),
                                     allowedOrigins: ["http://localhost", "http://192.168.1.2"])
        #expect(server.isAllowedOrigin("http://localhost:8080"))
        #expect(server.isAllowedOrigin("http://192.168.1.2:8080"))
        #expect(!server.isAllowedOrigin("http://evil.com"))
        #expect(!server.isAllowedOrigin("https://localhost"))   // scheme 不匹配
        #expect(!server.isAllowedOrigin(nil))
        #expect(!server.isAllowedOrigin("not-a-url"))
    }

    // MARK: - 图片代理白名单

    @Test func imageProxyWhitelist() {
        #expect(WebServerRouter.isAllowedImageProxyURL("https://cdn.example.com/a.jpg"))
        #expect(WebServerRouter.isAllowedImageProxyURL("http://img.example.com/a.png"))
        #expect(!WebServerRouter.isAllowedImageProxyURL("file:///etc/hosts"))
        #expect(!WebServerRouter.isAllowedImageProxyURL("ftp://example.com/a"))
        #expect(!WebServerRouter.isAllowedImageProxyURL("http://localhost/a"))
        #expect(!WebServerRouter.isAllowedImageProxyURL("http://127.0.0.1/a"))
        #expect(!WebServerRouter.isAllowedImageProxyURL("http://10.0.0.2/a"))
        #expect(!WebServerRouter.isAllowedImageProxyURL("http://172.16.0.1/a"))
        #expect(!WebServerRouter.isAllowedImageProxyURL("http://172.31.255.255/a"))
        #expect(!WebServerRouter.isAllowedImageProxyURL("http://192.168.1.1/a"))
        #expect(!WebServerRouter.isAllowedImageProxyURL("http://169.254.169.254/latest/meta-data/"))
        #expect(!WebServerRouter.isAllowedImageProxyURL("http://0.0.0.0/a"))
        #expect(!WebServerRouter.isAllowedImageProxyURL("http://224.0.0.1/a"))
        #expect(!WebServerRouter.isAllowedImageProxyURL("http://[::1]/a"))
        #expect(!WebServerRouter.isAllowedImageProxyURL("http://user:pass@cdn.example.com/a"))
        #expect(!WebServerRouter.isAllowedImageProxyURL("http:///no-host"))
        // 合法公网域名（非字面 IP）通过
        #expect(WebServerRouter.isAllowedImageProxyURL("https://example.com/a.jpg"))
    }

    @Test func imageRouteRejectsDisallowed() {
        var api = WebServerRouter.ApiHandlers()
        var called = false
        api.imageProxy = { _ in
            called = true
            return Data([0xFF])
        }
        let r = WebServerRouter(api: api)
        let resp = r.handle(WebRequest(method: "GET", path: "/image", query: ["url": "file:///etc/hosts"]))
        #expect(resp.status == 400)
        #expect(!called)  // 未到达代理
        let resp2 = r.handle(WebRequest(method: "GET", path: "/cover", query: ["url": "http://192.168.1.1/x"]))
        #expect(resp2.status == 400)
        let ok = r.handle(WebRequest(method: "GET", path: "/image", query: ["url": "https://cdn.example.com/a.jpg"]))
        #expect(ok.status == 200)
        #expect(called)
    }

    // MARK: - 目录穿越

    @Test func staticTraversalBlocked() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("webserver-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try Data("secret".utf8).write(to: tmp.appendingPathComponent("inside.txt"))
        try Data("leak".utf8).write(to: tmp.deletingLastPathComponent().appendingPathComponent("leak-secret.txt"))

        let r = WebServerRouter(api: .init(), staticRoot: tmp)
        let ok = r.handle(WebRequest(method: "GET", path: "/inside.txt"))
        #expect(ok.status == 200)
        let trav = r.handle(WebRequest(method: "GET", path: "/../leak-secret.txt"))
        #expect(trav.status == 404)
        #expect(!String(data: trav.body, encoding: .utf8)!.contains("leak"))
    }
}

/// UpdateChecker：标准 TLS 会话 + 非 2xx 错误（URLProtocol 桩）
@Suite(.serialized)
struct UpdateCheckerStubTests {

    final class StubProtocol: URLProtocol {
        static var responseCode = 200
        static var body = Data(#"{"tag_name":"v0.6.0","html_url":"https://example.com"}"#.utf8)
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let resp = HTTPURLResponse(url: request.url!, statusCode: Self.responseCode,
                                       httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Self.body)
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    private func makeSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [StubProtocol.self]
        return URLSession(configuration: cfg)
    }

    @Test func decodesLatestRelease() async throws {
        StubProtocol.responseCode = 200
        StubProtocol.body = Data(#"{"tag_name":"v0.6.0","html_url":"https://example.com/x"}"#.utf8)
        let checker = UpdateChecker(session: makeSession())
        let info = try await checker.latestRelease()
        #expect(info.tagName == "v0.6.0")
    }

    @Test func non2xxThrows() async {
        StubProtocol.responseCode = 403
        let checker = UpdateChecker(session: makeSession())
        do {
            _ = try await checker.latestRelease()
            Issue.record("应抛出 http(403)")
        } catch let e as UpdateCheckError {
            #expect(e == .http(403))
        } catch {
            Issue.record("错误类型不符: \(error)")
        }
    }
}
