import Testing
import Foundation
@testable import LegadoCore

/// 书源 URL 匹配（WebBook.matchSource，bookUrlPattern）
struct WebBookMatchSourceTests {

    private func source(_ url: String, name: String, pattern: String?) -> BookSource {
        var s = BookSource()
        s.bookSourceUrl = url
        s.bookSourceName = name
        s.bookUrlPattern = pattern
        return s
    }

    @Test func matchesByRegexPattern() {
        let sources = [
            source("https://a.com", name: "A", pattern: #"a\.com"#),
            source("https://b.com", name: "B", pattern: #"b\.com"#)
        ]
        #expect(WebBook.matchSource(url: "https://a.com/book/1", sources: sources)?.bookSourceName == "A")
        #expect(WebBook.matchSource(url: "https://b.com/x/y", sources: sources)?.bookSourceName == "B")
        #expect(WebBook.matchSource(url: "https://other.com/1", sources: sources) == nil)
    }

    @Test func pipeSeparatedPatterns() {
        let s = source("https://c.com", name: "C", pattern: #"c\.com|d\.com"#)
        #expect(WebBook.matchSource(url: "https://d.com/book", sources: [s]) != nil)
        #expect(WebBook.matchSource(url: "https://e.com/book", sources: [s]) == nil)
    }

    @Test func noPatternDoesNotMatch() {
        let s = source("https://a.com", name: "A", pattern: nil)
        #expect(WebBook.matchSource(url: "https://a.com/book", sources: [s]) == nil)
    }

    @Test func prefersFirstMatch() {
        let sources = [
            source("https://a.com", name: "A", pattern: #"a\.com"#),
            source("https://a.com", name: "A2", pattern: #"a\.com"#)
        ]
        #expect(WebBook.matchSource(url: "https://a.com/book", sources: sources)?.bookSourceName == "A")
    }
}
