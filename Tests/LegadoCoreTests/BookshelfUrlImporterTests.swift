import Testing
@testable import LegadoCore

@Suite("BookshelfUrlImporter")
struct BookshelfUrlImporterTests {

    private func source(name: String, pattern: String?) -> BookSource {
        var s = BookSource()
        s.bookSourceName = name
        s.bookSourceUrl = "https://\(name).com"
        s.bookUrlPattern = pattern
        s.enabled = true
        return s
    }

    @Test("空 URL 报错")
    func emptyURL() {
        #expect(throws: BookshelfUrlImporter.ImportError.emptyURL) {
            try BookshelfUrlImporter.normalizeURL("   ")
        }
    }

    @Test("自动补 https")
    func addScheme() throws {
        let u = try BookshelfUrlImporter.normalizeURL("example.com/book/1")
        #expect(u == "https://example.com/book/1")
    }

    @Test("无效 URL 报错")
    func invalidURL() {
        #expect(throws: BookshelfUrlImporter.ImportError.invalidURL) {
            try BookshelfUrlImporter.normalizeURL("not a url :::")
        }
    }

    @Test("匹配 bookUrlPattern")
    func resolveSource() throws {
        let sources = [
            source(name: "A", pattern: "a\\.com/book"),
            source(name: "B", pattern: "b\\.com"),
        ]
        let s = try BookshelfUrlImporter.resolveSource(url: "https://a.com/book/99", sources: sources)
        #expect(s.bookSourceName == "A")
    }

    @Test("无匹配源报错")
    func noMatch() {
        let sources = [source(name: "A", pattern: "a\\.com")]
        #expect(throws: BookshelfUrlImporter.ImportError.noMatchingSource) {
            try BookshelfUrlImporter.resolveSource(url: "https://other.com/x", sources: sources)
        }
    }

    @Test("无 pattern 的源不参与匹配")
    func emptyPatternSkipped() {
        let sources = [source(name: "X", pattern: nil)]
        #expect(throws: BookshelfUrlImporter.ImportError.noMatchingSource) {
            try BookshelfUrlImporter.resolveSource(url: "https://x.com/book", sources: sources)
        }
    }
}
