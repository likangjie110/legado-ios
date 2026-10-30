import Testing
import Foundation
@testable import LegadoCore

/// 全文搜索摘要截取（P1：命中靠近章节末尾时旧实现索引越界）。
struct SearchSnippetTests {

    @Test func hitNearChapterEndDoesNotCrash() {
        let content = String(repeating: "字", count: 50) + "关键词" + String(repeating: "尾", count: 5)
        let snippet = FullTextSearchSnippet.make(content: content, keyword: "关键词")
        let s = try? #require(snippet)
        #expect(s?.contains("关键词") == true)
        #expect(s?.hasSuffix(String(repeating: "尾", count: 5)) == true)
    }

    @Test func hitAtBeginningStartsAtZero() throws {
        let content = "关键词" + String(repeating: "后", count: 100)
        let snippet = try #require(FullTextSearchSnippet.make(content: content, keyword: "关键词"))
        #expect(snippet.hasPrefix("关键词"))
        #expect(snippet.count <= "关键词".count + 60)
    }

    @Test func hitAtVeryEndClampsToContentEnd() throws {
        let content = String(repeating: "前", count: 100) + "尾词"
        let snippet = try #require(FullTextSearchSnippet.make(content: content, keyword: "尾词"))
        #expect(snippet.hasSuffix("尾词"))
        #expect(snippet.count <= 30 + "尾词".count)
    }

    @Test func snippetIsBoundedAroundHit() throws {
        let content = String(repeating: "甲", count: 200) + "命中" + String(repeating: "乙", count: 200)
        let snippet = try #require(FullTextSearchSnippet.make(content: content, keyword: "命中"))
        #expect(snippet.contains("命中"))
        #expect(snippet.count <= 30 + "命中".count + 60)
        #expect(snippet.hasPrefix(String(repeating: "甲", count: 30)))
    }

    @Test func caseInsensitiveMatch() throws {
        let content = "Chapter ABC content"
        let snippet = try #require(FullTextSearchSnippet.make(content: content, keyword: "abc"))
        #expect(snippet.contains("ABC"))
    }

    @Test func emptyKeywordReturnsNil() {
        #expect(FullTextSearchSnippet.make(content: "abc", keyword: "") == nil)
    }

    @Test func noMatchReturnsNil() {
        #expect(FullTextSearchSnippet.make(content: "abc", keyword: "zzz") == nil)
    }

    @Test func shortContentReturnsWholeText() throws {
        let snippet = try #require(FullTextSearchSnippet.make(content: "短内容命中", keyword: "内容"))
        #expect(snippet == "短内容命中")
    }
}
