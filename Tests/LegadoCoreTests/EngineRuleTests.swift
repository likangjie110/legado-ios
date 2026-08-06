import Testing
import Foundation
@testable import LegadoCore

// MARK: - RuleAnalyzer（规则切分器）

struct RuleAnalyzerTests {
    @Test func splitSimpleByAndAnd() {
        let analyzer = RuleAnalyzer(data: "a&&b&&c")
        let parts = analyzer.splitRule(["&&"])
        #expect(parts == ["a", "b", "c"])
        #expect(analyzer.elementsType == "&&")
    }

    @Test func splitSkipsFilterConflict() {
        // JSONPath 筛选器里的 && 不应被切分（平衡嵌套）
        let rule = "$.a[?(@.x=='a&&b')]&&$.b"
        let analyzer = RuleAnalyzer(data: rule, code: true)
        let parts = analyzer.splitRule(["&&", "||"])
        #expect(parts == ["$.a[?(@.x=='a&&b')]", "$.b"])
        #expect(analyzer.elementsType == "&&")
    }

    @Test func splitByAt() {
        let analyzer = RuleAnalyzer(data: "class.item@text")
        analyzer.trim()
        let parts = analyzer.splitRule(["@"])
        #expect(parts == ["class.item", "text"])
    }

    @Test func splitTripleOps() {
        // 多分隔符时只取首个匹配的分隔符（对齐 Android 行为）
        let analyzer = RuleAnalyzer(data: "a&&b||c%%d")
        let parts = analyzer.splitRule(["&&", "||", "%%"])
        #expect(parts == ["a", "b||c%%d"])
        #expect(analyzer.elementsType == "&&")
    }

    @Test func innerRuleBalanced() {
        let analyzer = RuleAnalyzer(data: "前缀{$.a.b}后缀", code: true)
        let result = analyzer.innerRule(inner: "{$", startStep: 1, endStep: 1) { inner in
            inner == "$.a.b" ? "REPLACED" : nil
        }
        #expect(result == "前缀REPLACED后缀")
    }

    @Test func innerRuleStartEnd() {
        let analyzer = RuleAnalyzer(data: "x{{1+1}}y")
        let result = analyzer.innerRule(startStr: "{{", endStr: "}}") { inner in
            inner == "1+1" ? "2" : nil
        }
        #expect(result == "x2y")
    }
}

// MARK: - RegexAnalyzer

struct RegexAnalyzerTests {
    @Test func getElementSingleRegex() {
        let result = RegexAnalyzer.getElement(res: "abc123def456", regs: ["(\\d+)"])
        #expect(result == ["123", "123"]) // 组0=完整匹配，组1=捕获
    }

    @Test func getElementSequential() {
        // 非末段拼接完整匹配，交给下一段
        let result = RegexAnalyzer.getElement(res: "abc123def", regs: ["(\\d+)", "\\d(\\d)"])
        #expect(result == ["12", "2"])
    }

    @Test func getElementNotFound() {
        let result = RegexAnalyzer.getElement(res: "abc", regs: ["\\d+"])
        #expect(result == nil)
    }

    @Test func getElementsAll() {
        let result = RegexAnalyzer.getElements(res: "a1b2c3", regs: ["\\d"])
        #expect(result == [["1"], ["2"], ["3"]])
    }
}

// MARK: - JsonPath

struct JsonPathTests {
    private let sample = #"{"data":{"list":[{"title":"A","v":1},{"title":"B","v":2},{"title":"C","v":3}]}}"#

    @Test func childAndIndex() throws {
        let root = JsonPath.parse(sample)!
        #expect(try JsonPath.read(root, path: "$.data.list[1].title") as? String == "B")
        #expect(try JsonPath.read(root, path: "$.data.list[-1].title") as? String == "C")
    }

    @Test func wildcardMap() throws {
        let root = JsonPath.parse(sample)!
        let titles = try JsonPath.read(root, path: "$.data.list[*].title") as? [Any]
        #expect(titles?.map { "\($0)" } == ["A", "B", "C"])
    }

    @Test func recursiveDescent() throws {
        let root = JsonPath.parse(#"{"a":{"b":{"title":"深"}}}"#)!
        let titles = try JsonPath.read(root, path: "$..title") as? [Any]
        #expect(titles?.map { "\($0)" } == ["深"])
    }

    @Test func filterEquality() throws {
        let root = JsonPath.parse(sample)!
        let filtered = try JsonPath.read(root, path: "$.data.list[?(@.v == 2)]") as? [Any]
        #expect(filtered?.count == 1)
        let first = filtered?.first as? [String: Any]
        #expect(first?["title"] as? String == "B")
    }

    @Test func filterRegex() throws {
        let root = JsonPath.parse(#"{"list":[{"name":"abc"},{"name":"xyz"}]}"#)!
        let filtered = try JsonPath.read(root, path: "$.list[?(@.name =~ /^a/)]") as? [Any]
        #expect(filtered?.count == 1)
    }

    @Test func analyzerStringList() {
        let analyzer = JsonPathAnalyzer(jsonString: sample)!
        let list = analyzer.getStringList("$.data.list[*].title")
        #expect(list == ["A", "B", "C"])
    }

    @Test func analyzerStringSingle() {
        let analyzer = JsonPathAnalyzer(jsonString: sample)!
        #expect(analyzer.getString("$.data.list[0].title") == "A")
    }
}
