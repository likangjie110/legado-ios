import Testing
import Foundation
import SwiftSoup
@testable import LegadoCore

// MARK: - JsoupAnalyzer

struct JsoupAnalyzerTests {
    private let html = """
    <div class="list">
      <div class="item"><h2>A</h2></div>
      <div class="item"><h2>B</h2></div>
      <div class="item"><h2>C</h2></div>
    </div>
    """

    @Test func classTextList() {
        let analyzer = JsoupAnalyzer(doc: html)
        let list = analyzer.getStringList(ruleStr: "class.item@text")
        #expect(list == ["A", "B", "C"])
    }

    @Test func indexSelect() {
        let analyzer = JsoupAnalyzer(doc: html)
        #expect(analyzer.getStringList(ruleStr: "class.item.0@text") == ["A"])
        #expect(analyzer.getStringList(ruleStr: "class.item[-1]@text") == ["C"])
    }

    @Test func indexExclude() {
        let analyzer = JsoupAnalyzer(doc: html)
        #expect(analyzer.getStringList(ruleStr: "class.item!1@text") == ["A", "C"])
    }

    @Test func cssSelector() {
        let analyzer = JsoupAnalyzer(doc: html)
        let list = analyzer.getStringList(ruleStr: "@CSS:.item@text")
        #expect(list == ["A", "B", "C"])
    }

    @Test func getStringSingle() {
        let analyzer = JsoupAnalyzer(doc: "<div>hello</div><div>world</div>")
        #expect(analyzer.getString("tag.div.0@text") == "hello")
    }

    @Test func attrExtraction() {
        let analyzer = JsoupAnalyzer(doc: #"<a href="https://x.com/1">1</a><a href="https://x.com/2">2</a>"#)
        let urls = analyzer.getStringList(ruleStr: "tag.a@href")
        #expect(urls == ["https://x.com/1", "https://x.com/2"])
    }
}

// MARK: - AnalyzeRule 端到端

struct AnalyzeRuleTests {
    @Test func jsonBookList() {
        let json = #"{"data":{"list":[{"title":"斗破","author":"天蚕"},{"title":"凡人","author":"忘语"}]}}"#
        let rule = AnalyzeRule()
        rule.setContent(json)
        let titles = rule.getStringList("$.data.list[*].title")
        #expect(titles == ["斗破", "凡人"])
        #expect(rule.getString("$.data.list[0].author") == "天蚕")
    }

    @Test func htmlRuleWithReplace() {
        let html = "<div class='c'>Hello World!</div>"
        let rule = AnalyzeRule()
        rule.setContent(html)
        // class.c@text 取文本，##World##Swift## 正则替换
        #expect(rule.getString("class.c@text##World##Swift") == "Hello Swift!")
    }

    @Test func cssRule() {
        let html = "<ul><li>一</li><li>二</li></ul>"
        let rule = AnalyzeRule()
        rule.setContent(html)
        let list = rule.getStringList("@CSS:li@text")
        #expect(list == ["一", "二"])
    }

    @Test func getElementsJson() {
        let json = #"{"list":[{"name":"a"},{"name":"b"}]}"#
        let rule = AnalyzeRule()
        rule.setContent(json)
        let elements = rule.getElements("$.list[*]")
        #expect(elements.count == 2)
    }

    @Test func putAndGetVariable() {
        let rule = AnalyzeRule()
        rule.setContent("<div>1</div>")
        _ = rule.put("key1", "value1")
        #expect(rule.get("key1") == "value1")
    }

    @Test func getUrlAbsolute() {
        let rule = AnalyzeRule()
        rule.setContent("<a href='/book/1'>x</a>", baseUrl: "https://site.com/index")
        let url = rule.getString("tag.a@href", isUrl: true)
        #expect(url == "https://site.com/book/1")
    }
}

// MARK: - JavaScriptCore 引擎 + java 桥

struct ScriptEngineTests {
    @Test func putGetRoundTrip() throws {
        let bridge = DefaultJavaSourceBridge(key: "test")
        let engine = LegadoScriptEngine(bridge: bridge)
        let result = engine.evaluate("java.put('k','v'); java.get('k')", bindings: [:])
        #expect("\(result ?? "")" == "v")
    }

    @Test func base64AndMd5() throws {
        let bridge = DefaultJavaSourceBridge(key: "test")
        let engine = LegadoScriptEngine(bridge: bridge)
        let b64 = engine.evaluate("java.base64Encode('abc')", bindings: [:])
        #expect("\(b64 ?? "")" == "YWJj")
        let md5 = engine.evaluate("java.md5Encode('abc')", bindings: [:])
        #expect("\(md5 ?? "")" == "900150983cd24fb0d6963f7d28e17f72")
    }

    @Test func bindingsInjection() throws {
        let bridge = DefaultJavaSourceBridge(key: "test")
        let engine = LegadoScriptEngine(bridge: bridge)
        let result = engine.evaluate("result.title", bindings: ["result": ["title": "书A"]])
        #expect("\(result ?? "")" == "书A")
    }

    @Test func jsArithmetic() throws {
        let bridge = DefaultJavaSourceBridge(key: "test")
        let engine = LegadoScriptEngine(bridge: bridge)
        let result = engine.evaluate("1+2*3", bindings: [:])
        #expect((result as? Double) == 7.0)
    }

    @Test func analyzeRuleWithJs() throws {
        // 规则内 @js: 调用 java 桥
        let json = #"{"id":"book123"}"#
        let bridge = DefaultJavaSourceBridge(key: "src")
        let engine = LegadoScriptEngine(bridge: bridge)
        let rule = AnalyzeRule(source: bridge, engine: engine)
        rule.setContent(json)
        // $.id@js:java.put('bookId', result);'https://x.com/'+result
        let url = rule.getString("$.id@js:java.put('bookId', result); 'https://x.com/' + result", isUrl: true)
        #expect(url == "https://x.com/book123")
        #expect(bridge.get("bookId") == "book123")
    }

    @Test func realBookSourceSearchFlow() throws {
        // 用 legado-E 内置书源「消消乐听书」的 ruleSearch 结构做端到端冒烟
        let json = #"""
        {"content":{"content":[
          {"id":"b1","title":"斗破苍穹","author":"天蚕土豆","desc":"简介一","cover":"{\"storeFilePath\":\"c1.jpg\"}","newestChapter":"第1章"},
          {"id":"b2","title":"凡人修仙传","author":"忘语","desc":"简介二","cover":"{\"storeFilePath\":\"c2.jpg\"}","newestChapter":"第1章"}
        ]}}
        """#
        let bridge = DefaultJavaSourceBridge(key: "xiaoxiaole")
        let engine = LegadoScriptEngine(bridge: bridge)
        let rule = AnalyzeRule(source: bridge, engine: engine)
        rule.setContent(json)

        // ruleSearch.bookList = "$.content.content"
        let items = rule.getElements("$.content.content")
        #expect(items.count == 2)

        // 逐条设置内容，按 ruleSearch 各字段求值
        rule.setContent(items[0])
        #expect(rule.getString("$.title") == "斗破苍穹")
        #expect(rule.getString("$.author") == "天蚕土豆")
        #expect(rule.getString("$.newestChapter") == "第1章")

        // ruleSearch.bookUrl = $.id@js:java.put('bookId', result);'https://x/book?bookId='+result
        let bookUrl = rule.getString("$.id@js:java.put('bookId', result); 'https://x/book?bookId=' + result")
        #expect(bookUrl == "https://x/book?bookId=b1")
        #expect(bridge.get("bookId") == "b1")

        // ruleSearch.coverUrl = $.cover@js:var cover = JSON.parse(result);'https://x/pic?f='+cover.storeFilePath
        let coverUrl = rule.getString("$.cover@js:var cover = JSON.parse(result); 'https://x/pic?f=' + cover.storeFilePath")
        #expect(coverUrl == "https://x/pic?f=c1.jpg")
    }
}
