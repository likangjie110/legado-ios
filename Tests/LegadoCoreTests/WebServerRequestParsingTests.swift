import Testing
import Foundation
@testable import LegadoCore

/// HTTP 请求解析边界（P1）：负数/极大 Content-Length、空查询参数、超大请求。
struct WebServerRequestParsingTests {

    private func server() -> LegadoWebServer {
        LegadoWebServer(port: 0, router: WebServerRouter(), authToken: "t")
    }

    private func parse(_ text: String) -> LegadoWebServer.HTTPRequestParseResult {
        server().parseHTTPRequest(Data(text.utf8))
    }

    @Test func negativeContentLengthIsRejected() {
        let result = parse("GET /api HTTP/1.1\r\nContent-Length: -5\r\n\r\n")
        if case .invalid = result {} else {
            Issue.record("负数 Content-Length 应判为无效请求，实际 \(result)")
        }
    }

    @Test func hugeContentLengthIsRejectedWithoutOverflow() {
        let result = parse("GET /api HTTP/1.1\r\nContent-Length: 9223372036854775807\r\n\r\n")
        if case .invalid = result {} else {
            Issue.record("极大 Content-Length 应判为无效请求，实际 \(result)")
        }
    }

    @Test func nonNumericContentLengthIsRejected() {
        let result = parse("GET /api HTTP/1.1\r\nContent-Length: abc\r\n\r\n")
        if case .invalid = result {} else {
            Issue.record("非数字 Content-Length 应判为无效请求，实际 \(result)")
        }
    }

    @Test func emptyQueryPairsAreSkipped() {
        let result = parse("GET /api?a=1&&b=2& HTTP/1.1\r\nHost: x\r\n\r\n")
        guard case .request(let req) = result else {
            Issue.record("合法请求应解析成功，实际 \(result)")
            return
        }
        #expect(req.query["a"] == "1")
        #expect(req.query["b"] == "2")
        #expect(req.query.count == 2)
    }

    @Test func incompleteBodyNeedsMoreData() {
        let result = parse("POST /api HTTP/1.1\r\nContent-Length: 10\r\n\r\nabc")
        if case .needMoreData = result {} else {
            Issue.record("正文未完整应继续等待，实际 \(result)")
        }
    }

    @Test func bodyWithinLimitParses() {
        let result = parse("POST /api HTTP/1.1\r\nContent-Length: 3\r\n\r\nabc")
        guard case .request(let req) = result else {
            Issue.record("完整请求应解析成功，实际 \(result)")
            return
        }
        #expect(req.method == "POST")
        #expect(req.body == Data("abc".utf8))
    }

    @Test func headerWithoutTerminatorOverLimitIsRejected() {
        let body = "GET / HTTP/1.1\r\n" + String(repeating: "a", count: LegadoWebServer.maxHeaderBytes + 1)
        let result = parse(body)
        if case .invalid = result {} else {
            Issue.record("超长请求头应判为无效请求，实际 \(result)")
        }
    }

    @Test func malformedRequestLineIsRejected() {
        let result = parse("GARBAGE\r\n\r\n")
        if case .invalid = result {} else {
            Issue.record("畸形请求行应判为无效请求，实际 \(result)")
        }
    }

    @Test func queryOnlyTargetIsRejectedWithoutCrashing() {
        for target in ["?", "??"] {
            let result = parse("GET \(target) HTTP/1.1\r\n\r\n")
            if case .invalid = result {} else {
                Issue.record("没有路径的 target 应判为无效请求，实际 \(result)")
            }
        }
    }

    @Test(arguments: [
        "GET /api", "GET /api ", "GET /api HTTP/1.1 extra",
        " GET /api HTTP/1.1", "GET  /api HTTP/1.1", "GET /api  HTTP/1.1",
        "GET /api HTTP/1.1 ", "GET\t/api HTTP/1.1", "GET /api\tHTTP/1.1",
        "GET /api HTTP/1", "GET /api HTTP/1.x", "GET /api http/1.1",
        "GET /api HTTP/11.1", "GET /api HTTP/1.10", "GET /api HTTP/1.1\t",
        "GET /api HTTP/1.1\n", "GET /api HTTP/2.0",
    ])
    func malformedRequestLineSyntaxIsRejected(_ line: String) {
        let result = parse(line + "\r\n\r\n")
        if case .invalid = result {} else {
            Issue.record("请求行 \(line.debugDescription) 应判为无效请求，实际 \(result)")
        }
    }

    @Test(arguments: ["G@T", "G/T", "G(ET", "G:ET", "G?ET", "GE\u{7F}T", "GÉT", "GET\t", "GET\r", "GET\n"])
    func invalidMethodTokensAreRejected(_ method: String) {
        let result = parse("\(method) /api HTTP/1.1\r\n\r\n")
        if case .invalid = result {} else {
            Issue.record("非法 method \(method.debugDescription) 应判为无效请求，实际 \(result)")
        }
    }

    @Test(arguments: [
        "?x=1", "api", "example.com:80", "http://example.com/api", "*",
        "/api#fragment", "/api?x=1#fragment", "/api\tx", "/api\rx", "/api\nx",
        "/api\u{0}x", "/api\u{7F}x", "/api\u{A0}x", "/书架", "/api\\x",
        "/api%", "/api%2", "/api%ZZ", "/api?x=%GG",
    ])
    func invalidRequestTargetsAreRejected(_ target: String) {
        let result = parse("GET \(target) HTTP/1.1\r\n\r\n")
        if case .invalid = result {} else {
            Issue.record("非法 target \(target.debugDescription) 应判为无效请求，实际 \(result)")
        }
    }

    @Test(arguments: ["/", "/?", "/api?", "/api?&&&"])
    func originFormWithEmptyQueryParses(_ target: String) {
        let result = parse("GET \(target) HTTP/1.1\r\n\r\n")
        guard case .request(let request) = result else {
            Issue.record("合法 origin-form 应解析成功，实际 \(result)")
            return
        }
        #expect(request.path == (target.hasPrefix("/api") ? "/api" : "/"))
        #expect(request.query.isEmpty)
    }

    @Test(arguments: ["GET", "HEAD", "POST", "OPTIONS", "PATCH", "get", "M!#$%&'*+-.^_`|~09"])
    func validMethodTokensStillParse(_ method: String) {
        let result = parse("\(method) /api HTTP/1.1\r\n\r\n")
        guard case .request(let request) = result else {
            Issue.record("合法 method token 应解析成功，实际 \(result)")
            return
        }
        #expect(request.method == method)
    }

    @Test(arguments: ["HTTP/1.0", "HTTP/1.1"])
    func supportedVersionsAndEncodedTargetsStillParse(_ version: String) {
        let target = "/%E4%B9%A6%E6%9E%B6/a%2Fb?name=%E4%B9%A6&value=a%3Db%3Fc&empty=&flag&x=1&&y=2&"
        let result = parse("GET \(target) \(version)\r\nHost: x\r\n\r\n")
        guard case .request(let request) = result else {
            Issue.record("合法编码 target 应解析成功，实际 \(result)")
            return
        }
        #expect(request.path == "/%E4%B9%A6%E6%9E%B6/a%2Fb")
        #expect(request.query == ["name": "书", "value": "a=b?c", "empty": "", "flag": "", "x": "1", "y": "2"])
        #expect(request.headers["host"] == "x")
    }

    @Test func parseHTTPConvenienceReturnsNilForInvalidRequestLine() {
        #expect(server().parseHTTP(Data("GET /api\r\n\r\n".utf8)) == nil)
    }

    @Test func contentLengthAboveBodyLimitIsRejected() {
        let limit = LegadoWebServer.maxBodyBytes
        let result = parse("POST /api HTTP/1.1\r\nContent-Length: \(limit + 1)\r\n\r\n")
        if case .invalid = result {} else {
            Issue.record("超过正文上限应判为无效请求，实际 \(result)")
        }
    }

    @Test func parseHTTPConvenienceStillReturnsRequest() {
        let req = server().parseHTTP(Data("GET /api?x=1 HTTP/1.1\r\n\r\n".utf8))
        #expect(req?.path == "/api")
        #expect(req?.query["x"] == "1")
    }
}
