import Foundation
import Testing
@testable import LegadoCore

/// 捕获 GitHub Releases 响应（每套件独立协议类，串行执行避免静态污染）。
final class ReleaseMockProtocol: URLProtocol {
    static var statusCode: Int = 200
    static var body: Data = Data()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url ?? URL(string: "https://api.github.com/repos/likangjie110/legado-ios-release/releases/latest")!
        let resp = HTTPURLResponse(url: url, statusCode: Self.statusCode, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite("UpdateChecker", .serialized)
struct UpdateCheckerTests {
    private func makeClient() -> HttpClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ReleaseMockProtocol.self]
        return HttpClient(session: URLSession(configuration: config))
    }

    // MARK: - compareVersions 纯函数（步骤 1/2/3）

    @Test("compareVersions 版本比较")
    func compareVersions() {
        #expect(UpdateChecker.compareVersions("1.0", "v1.0.0") == .orderedSame)
        #expect(UpdateChecker.compareVersions("1.0.1", "1.0") == .orderedDescending)
        #expect(UpdateChecker.compareVersions("1.0.0", "1.0.1") == .orderedAscending)
        #expect(UpdateChecker.compareVersions("2.0", "10.0") == .orderedAscending)
        #expect(UpdateChecker.compareVersions("1.0.0-beta1", "1.0.0") == .orderedAscending) // 非数字段按 0 处理
    }

    // MARK: - latestRelease 网络层（URLProtocol mock，步骤 4）

    @Test("latestRelease 成功解码")
    func latestReleaseSuccess() async throws {
        ReleaseMockProtocol.statusCode = 200
        ReleaseMockProtocol.body = Data(#"{"tag_name":"v1.1.0","html_url":"https://github.com/likangjie110/legado-ios-release/releases/tag/v1.1.0","name":"v1.1.0","body":"fixes"}"#.utf8)
        let checker = UpdateChecker(httpClient: makeClient())
        let info = try await checker.latestRelease()
        #expect(info.tagName == "v1.1.0")
        #expect(info.htmlUrl == "https://github.com/likangjie110/legado-ios-release/releases/tag/v1.1.0")
        #expect(info.name == "v1.1.0")
        #expect(info.body == "fixes")
    }

    @Test("latestRelease 403 限流抛错")
    func latestReleaseRateLimit() async throws {
        ReleaseMockProtocol.statusCode = 403
        ReleaseMockProtocol.body = Data(#"{"message":"API rate limit exceeded"}"#.utf8)
        let checker = UpdateChecker(httpClient: makeClient())
        await #expect(throws: UpdateCheckError.http(403)) {
            _ = try await checker.latestRelease()
        }
    }
}
