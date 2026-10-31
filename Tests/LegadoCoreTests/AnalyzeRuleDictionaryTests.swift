import Testing

@testable import LegadoCore

@Suite
struct AnalyzeRuleDictionaryTests {
    @Test func plainKeysListsAndJsonPathsReadDictionaryContent() {
        let rule = AnalyzeRule()
        rule.setContent(
            [
                "title": "书名",
                "authors": ["作者一", "作者二"],
                "book": ["title": "内层书名"],
            ] as [String: Any])

        #expect(rule.getString("title") == "书名")
        #expect(rule.getStringList("authors") == ["作者一", "作者二"])
        #expect(rule.getString("$.book.title") == "内层书名")
    }

    @Test func missingPlainKeyPreservesEmptyScalarAndNilListResults() {
        let rule = AnalyzeRule()
        rule.setContent(["title": "书名"] as [String: Any])

        #expect(rule.getString("missing") == "")
        #expect(rule.getStringList("missing") == nil)
    }

    @Test func nestedJsonTemplateResolvesBeforeDictionaryLookup() {
        let rule = AnalyzeRule()
        rule.setContent(["book": ["id": "book-42"]] as [String: Any])

        #expect(rule.getString("{{$.book.id}}") == "book-42")
    }
}
