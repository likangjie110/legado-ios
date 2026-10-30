import Testing
import Foundation
@testable import LegadoCore

// MARK: - Mock

final class RemoteImportMockProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data)?)?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let (code, data) = Self.handler?(request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let resp = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil,
                                   headerFields: ["Content-Type": "application/octet-stream"])!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// 远程导入：URL → TXT/EPUB → 本地书
@Suite(.serialized)
struct RemoteBookImporterTests {

    private let txt = """
    第一章 起点
    夜已深，漆黑一片。
    第二章 石村
    群山万壑间，洪荒猛兽横行。
    """

    @Test func fetchAndImportTxt() async throws {
        RemoteImportMockProtocol.handler = { _ in (200, Data(self.txt.utf8)) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RemoteImportMockProtocol.self]
        let client = HttpClient(session: URLSession(configuration: config))

        let imported = try await RemoteBookImporter.fetchAndImport(
            url: "https://example.com/book.txt", client: client)

        #expect(!imported.book.name.isEmpty)
        #expect(imported.chapters.count >= 1)
        #expect(!imported.contents.isEmpty)
        #expect(imported.book.origin == "loc_book")
    }

    @Test func badStatusThrows() async throws {
        RemoteImportMockProtocol.handler = { _ in (404, Data("nope".utf8)) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RemoteImportMockProtocol.self]
        let client = HttpClient(session: URLSession(configuration: config))

        await #expect(throws: BookSourceImportError.badStatus(404)) {
            _ = try await RemoteBookImporter.fetchAndImport(
                url: "https://example.com/book.txt", client: client)
        }
    }

    @Test func networkFailureThrows() async throws {
        RemoteImportMockProtocol.handler = nil
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RemoteImportMockProtocol.self]
        let client = HttpClient(session: URLSession(configuration: config))

        await #expect(throws: BookSourceImportError.self) {
            _ = try await RemoteBookImporter.fetchAndImport(
                url: "https://example.com/book.txt", client: client)
        }
    }
}
