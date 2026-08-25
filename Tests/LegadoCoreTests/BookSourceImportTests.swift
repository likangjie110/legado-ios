import Testing
import Foundation
@testable import LegadoCore

// MARK: - Mock URLProtocol（网络导入用，独立于 P4P5Tests 的 mock）

final class NetworkImportMockProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data)?)?
    static var requests: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests.append(request)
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

private func makeNetworkMockSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [NetworkImportMockProtocol.self]
    return URLSession(configuration: config)
}

// MARK: - 书源网络导入 / 二维码导入
// 共享静态 URLProtocol handler，必须串行执行，避免并行测试互相污染
@Suite(.serialized)
struct BookSourceNetworkImportTests {
    private let json2 = #"""
    [
      {"bookSourceUrl":"https://a.com/catalog.json","bookSourceName":"源A","enabled":true},
      {"bookSourceUrl":"https://b.com/c.json","bookSourceName":"源B","enabled":true}
    ]
    """#

    @Test func importFromNetworkSuccess() async throws {
        NetworkImportMockProtocol.handler = { _ in (200, Data(self.json2.utf8)) }
        NetworkImportMockProtocol.requests = []
        let client = HttpClient(session: makeNetworkMockSession())
        let repo = BookSourceRepository(db: try AppDatabase.inMemory().dbQueue)

        let result = try await BookSourceImporter.importFromNetwork(
            url: "https://mirror.example/shuyuan", client: client, repo: repo)

        #expect(result.newCount == 2)
        #expect(result.updatedCount == 0)
        #expect(result.totalCount == 2)
        #expect(try repo.allSources().count == 2)
    }

    @Test func importExistingUpdates() async throws {
        NetworkImportMockProtocol.handler = { _ in (200, Data(self.json2.utf8)) }
        let client = HttpClient(session: makeNetworkMockSession())
        let repo = BookSourceRepository(db: try AppDatabase.inMemory().dbQueue)
        var first = BookSource()
        first.bookSourceUrl = "https://a.com/catalog.json"
        first.bookSourceName = "旧名"
        try repo.saveSource(first)

        let result = try await BookSourceImporter.importFromNetwork(
            url: "https://mirror.example/shuyuan", client: client, repo: repo)

        #expect(result.newCount == 1)
        #expect(result.updatedCount == 1)
        // 不重复插入
        #expect(try repo.allSources().count == 2)
        // 覆盖更新生效
        #expect(try repo.getSource("https://a.com/catalog.json")?.bookSourceName == "源A")
    }

    @Test func gbkEncodedResponseDecoded() async throws {
        guard let gbk = TextDecoder.encodingForIANA("GBK") else {
            Issue.record("GBK 编码不可用")
            return
        }
        let json = #"[{"bookSourceUrl":"https://g.com/c.json","bookSourceName":"我的书源"}]"#
        guard let data = json.data(using: gbk) else {
            Issue.record("GBK 编码失败")
            return
        }
        NetworkImportMockProtocol.handler = { _ in (200, data) }
        let client = HttpClient(session: makeNetworkMockSession())
        let repo = BookSourceRepository(db: try AppDatabase.inMemory().dbQueue)

        let result = try await BookSourceImporter.importFromNetwork(
            url: "https://mirror.example/shuyuan", client: client, repo: repo)

        #expect(result.newCount == 1)
        #expect(try repo.getSource("https://g.com/c.json")?.bookSourceName == "我的书源")
    }

    @Test func non2xxThrows() async throws {
        NetworkImportMockProtocol.handler = { _ in (500, Data("boom".utf8)) }
        let client = HttpClient(session: makeNetworkMockSession())
        let repo = BookSourceRepository(db: try AppDatabase.inMemory().dbQueue)

        await #expect(throws: BookSourceImportError.badStatus(500)) {
            try await BookSourceImporter.importFromNetwork(
                url: "https://mirror.example/shuyuan", client: client, repo: repo)
        }
    }

    @Test func networkFailureThrows() async throws {
        NetworkImportMockProtocol.handler = nil // → cannotConnectToHost
        let client = HttpClient(session: makeNetworkMockSession())
        let repo = BookSourceRepository(db: try AppDatabase.inMemory().dbQueue)

        await #expect(throws: BookSourceImportError.self) {
            try await BookSourceImporter.importFromNetwork(
                url: "https://mirror.example/shuyuan", client: client, repo: repo)
        }
    }

    @Test func nonJsonBodyThrows() async throws {
        NetworkImportMockProtocol.handler = { _ in (200, Data("hello world".utf8)) }
        let client = HttpClient(session: makeNetworkMockSession())
        let repo = BookSourceRepository(db: try AppDatabase.inMemory().dbQueue)

        await #expect(throws: BookSourceImportError.noValidSources) {
            try await BookSourceImporter.importFromNetwork(
                url: "https://mirror.example/shuyuan", client: client, repo: repo)
        }
    }

    @Test func emptyJSONThrows() throws {
        let repo = BookSourceRepository(db: try AppDatabase.inMemory().dbQueue)
        #expect(throws: BookSourceImportError.noValidSources) {
            try BookSourceImporter.importFromJSON("not json", repo: repo)
        }
    }

    @Test func invalidSchemeRejected() async throws {
        await #expect(throws: BookSourceImportError.invalidURL("ftp://x/shuyuan")) {
            _ = try await BookSourceImporter.fetchText(
                url: "ftp://x/shuyuan", client: HttpClient(session: makeNetworkMockSession()))
        }
    }

    @Test func scannedURLRoutesToNetwork() async throws {
        NetworkImportMockProtocol.handler = { _ in (200, Data(self.json2.utf8)) }
        NetworkImportMockProtocol.requests = []
        let client = HttpClient(session: makeNetworkMockSession())
        let repo = BookSourceRepository(db: try AppDatabase.inMemory().dbQueue)

        let result = try await BookSourceImporter.importScanned(
            "  https://mirror.example/shuyuan  ", client: client, repo: repo)

        #expect(result.totalCount == 2)
        #expect(NetworkImportMockProtocol.requests.count == 1)
    }

    @Test func scannedJSONImportsDirectly() async throws {
        // 若路由误走网络，会命中此 handler（内容非 JSON → noValidSources）
        NetworkImportMockProtocol.handler = { _ in (200, Data("should not be called".utf8)) }
        NetworkImportMockProtocol.requests = []
        let client = HttpClient(session: makeNetworkMockSession())
        let repo = BookSourceRepository(db: try AppDatabase.inMemory().dbQueue)

        let single = #"{"bookSourceUrl":"https://c.com/c.json","bookSourceName":"源C"}"#
        let result = try await BookSourceImporter.importScanned(single, client: client, repo: repo)

        #expect(result.totalCount == 1)
        #expect(NetworkImportMockProtocol.requests.isEmpty)
    }
}

// MARK: - 任务5：coverRule 字段 roundtrip（导入/导出兼容）
struct BookSourceCoverRuleTests {
    @Test func importParsesCoverRule() {
        let json = #"[{"bookSourceUrl":"https://s.com/s.json","bookSourceName":"源S","coverRule":"ruleCover","coverUrl":"https://x/cover.jpg"}]"#
        let parsed = BookSourceImporter.parse(json)
        #expect(parsed.count == 1)
        #expect(parsed[0].coverRule == "ruleCover")
    }

    @Test func exportRoundtripPreservesCoverRule() {
        var s = BookSource()
        s.bookSourceUrl = "https://s.com/s.json"
        s.bookSourceName = "源S"
        s.coverRule = "{{cover}}"

        let exported = BookSourceImporter.export([s])
        let reParsed = BookSourceImporter.parse(exported)
        #expect(reParsed.count == 1)
        #expect(reParsed[0].coverRule == "{{cover}}")
    }

    @Test func legacySourceWithoutCoverRuleDecodesNil() {
        // 旧数据无 coverRule 字段：解码为 nil（roundtrip 兼容）
        let json = #"[{"bookSourceUrl":"https://o.com/o.json","bookSourceName":"源O"}]"#
        let parsed = BookSourceImporter.parse(json)
        #expect(parsed[0].coverRule == nil)
    }
}
