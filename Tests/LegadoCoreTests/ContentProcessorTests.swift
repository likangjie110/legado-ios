import Testing
import Foundation
@testable import LegadoCore

/// 替换净化应用器（ContentProcessor）+ 每书开关（Book.useReplaceRule）
struct ContentProcessorTests {

    private func rule(_ pattern: String, _ replacement: String, isRegex: Bool = true,
                      scopeTitle: Bool = false, scopeContent: Bool = true,
                      scope: String? = nil, excludeScope: String? = nil, enabled: Bool = true) -> ReplaceRule {
        var r = ReplaceRule()
        r.pattern = pattern
        r.replacement = replacement
        r.isRegex = isRegex
        r.scopeTitle = scopeTitle
        r.scopeContent = scopeContent
        r.scope = scope
        r.excludeScope = excludeScope
        r.isEnabled = enabled
        return r
    }

    @Test func plainReplace() {
        let rules = [rule("广告", "", isRegex: false)]
        #expect(ContentProcessor.apply("这是一个广告区域", rules: rules, isTitle: false) == "这是一个区域")
    }

    @Test func regexReplaceWithTemplate() {
        let rules = [rule("\\d+", "N")]
        #expect(ContentProcessor.apply("第123章 内容456", rules: rules, isTitle: false) == "第N章 内容N")
    }

    @Test func disabledRuleSkipped() {
        let rules = [rule("a", "b", enabled: false)]
        #expect(ContentProcessor.apply("abc", rules: rules, isTitle: false) == "abc")
    }

    @Test func scopeTitleContentFilter() {
        let titleOnly = rule("x", "y", scopeTitle: true, scopeContent: false)
        let contentOnly = rule("x", "z", scopeTitle: false, scopeContent: true)
        // 标题：只应用 scopeTitle 规则
        #expect(ContentProcessor.apply("xx", rules: [titleOnly, contentOnly], isTitle: true) == "yy")
        // 正文：只应用 scopeContent 规则
        #expect(ContentProcessor.apply("xx", rules: [titleOnly, contentOnly], isTitle: false) == "zz")
    }

    @Test func bookScopeAndExcludeFilter() {
        var book = Book(bookUrl: "https://a/book", origin: "https://a", name: "测试书")
        let scoped = rule("x", "y", scope: "别的书;https://a")
        let scopedMismatch = rule("x", "y", scope: "别的书")
        let excluded = rule("x", "y", excludeScope: "测试书")
        #expect(ContentProcessor.apply("xx", rules: [scoped], isTitle: false, book: book) == "yy")
        #expect(ContentProcessor.apply("xx", rules: [scopedMismatch], isTitle: false, book: book) == "xx")
        #expect(ContentProcessor.apply("xx", rules: [excluded], isTitle: false, book: book) == "xx")
    }

    @Test func invalidRegexKeepsOriginal() {
        let rules = [rule("(unclosed", "y")]
        #expect(ContentProcessor.apply("abc", rules: rules, isTitle: false) == "abc")
    }

    @Test func bookUseReplaceRuleRoundTrip() {
        var book = Book()
        #expect(book.useReplaceRule == true) // 默认开启
        book.setUseReplaceRule(false)
        #expect(book.useReplaceRule == false)
        // 保留 readConfig 其它键
        book.readConfig = #"{"fontSize":18}"#
        book.setUseReplaceRule(true)
        #expect(book.useReplaceRule == true)
        let json = book.readConfig.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        #expect(json?["fontSize"] as? Int == 18)
        #expect(json?["useReplaceRule"] as? Bool == true)
    }
}
