import Testing
import Foundation
@testable import LegadoCore

// MARK: - XPathAnalyzer

struct XPathAnalyzerTests {
    private let html = """
    <html><body>
    <div id="list">
      <div class="item"><a href="https://x.com/1">书一</a></div>
      <div class="item"><a href="https://x.com/2">书二</a></div>
    </div>
    </body></html>
    """

    @Test func xpathTextList() {
        let analyzer = XPathAnalyzer(doc: html)
        let list = analyzer.getStringList("//div[@class='item']//a")
        #expect(list == ["书一", "书二"])
    }

    @Test func xpathTrailingAttrSyntax() {
        // JsoupXpath 尾部 @attr 语法 → libxml2 /@attr
        let analyzer = XPathAnalyzer(doc: html)
        let urls = analyzer.getStringList("//div[@class='item']//a@href")
        #expect(urls == ["https://x.com/1", "https://x.com/2"])
    }

    @Test func xpathStandardAttrSyntax() {
        let analyzer = XPathAnalyzer(doc: html)
        let urls = analyzer.getStringList("//div[@class='item']//a/@href")
        #expect(urls == ["https://x.com/1", "https://x.com/2"])
    }

    @Test func xpathGetStringJoin() {
        let analyzer = XPathAnalyzer(doc: html)
        let joined = analyzer.getString("//div[@class='item']//a")
        #expect(joined == "书一\n书二")
    }

    @Test func xpathFragmentWrap() {
        // td 片段自动补 tr/table
        let analyzer = XPathAnalyzer(doc: "<td>内容</td>")
        let text = analyzer.getString("//td")
        #expect(text == "内容")
    }

    @Test func analyzeRuleXPathIntegration() {
        let rule = AnalyzeRule()
        rule.setContent(html)
        let titles = rule.getStringList("//div[@class='item']//a@href")
        #expect(titles == ["https://x.com/1", "https://x.com/2"])
        let text = rule.getString("//div[@class='item']//a")
        #expect(text == "书一\n书二")
    }
}
