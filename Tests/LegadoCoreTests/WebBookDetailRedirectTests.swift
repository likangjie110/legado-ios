import Foundation
import Testing
@testable import LegadoCore

struct WebBookDetailRedirectTests {
    final class ResponseProtocol: URLProtocol {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let response = HTTPURLResponse(url: URL(string: "https://new.example/changed/book.html")!,
                statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(#"{"toc":"toc.html","cover":"cover.jpg"}"#.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    @Test func relativeDetailLinksUseFinalResponseURL() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ResponseProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var source = BookSource(bookSourceUrl: "https://old.example", bookSourceName: "redirect")
        source.ruleBookInfo = #"{"tocUrl":"$.toc","coverUrl":"$.cover"}"#
        let book = Book(bookUrl: "https://old.example/original/book", name: "书")
        let result = try await WebBook.getBookInfoAwait(bookSource: source, book: book,
            context: .init(client: HttpClient(session: session)))
        #expect(result.tocUrl == "https://new.example/changed/toc.html")
        #expect(result.coverUrl == "https://new.example/changed/cover.jpg")
        #expect(result.bookUrl == book.bookUrl)
    }
}
