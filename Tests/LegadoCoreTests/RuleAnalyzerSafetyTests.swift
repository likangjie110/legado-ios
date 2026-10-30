import Testing
import Foundation
@testable import LegadoCore

/// 外部输入不可触发崩溃（P1）：不平衡规则、空内容。
struct RuleAnalyzerSafetyTests {

    @Test func unbalancedFilterReportsErrorInsteadOfCrashing() {
        let analyzer = RuleAnalyzer(data: "a[data-x=1&&b")
        let rules = analyzer.splitRule(["&&", "||", "%%"])
        #expect(!rules.isEmpty)
        #expect(analyzer.parseError != nil, "不平衡筛选器应记录可诊断错误")
    }

    @Test func unbalancedParenReportsError() {
        let analyzer = RuleAnalyzer(data: "div:has(p||span")
        let rules = analyzer.splitRule(["&&", "||", "%%"])
        #expect(!rules.isEmpty)
        #expect(analyzer.parseError != nil)
    }

    @Test func balancedRuleHasNoError() {
        let analyzer = RuleAnalyzer(data: "a[data-x='1&&2']&&b")
        _ = analyzer.splitRule(["&&", "||", "%%"])
        #expect(analyzer.parseError == nil)
    }

    @Test func setContentNilIsSafeAndReadsEmpty() {
        let rule = AnalyzeRule()
        rule.setContent(nil)
        #expect(rule.getString("$.a") == "")
        #expect(rule.getElements("div").isEmpty)
    }

    @Test func unbalancedRuleThroughJsoupAnalyzerDoesNotCrash() {
        let rule = AnalyzeRule()
        rule.setContent("<html><body><div class='x'>正文</div></body></html>")
        // 规则含未闭合的筛选器：不得崩溃；返回空/部分结果均可。
        _ = rule.getString("div[data-x=1&&span")
        _ = rule.getElements("div[data-x=1&&span")
    }

    @Test func templateRuleExpandingToEmptyDoesNotCrash() {
        // 无 JS 执行器时 {{...}} 展开为空规则：不得在正则分析器内越界
        let rule = AnalyzeRule()
        rule.setContent("<li>A</li>")
        #expect(rule.getElements("{{'<li>(.*?)</li>'}}").isEmpty)
        _ = rule.getString("{{'x'}}") // 只要求不崩溃（空规则保持原内容语义）
    }

    @Test func ruleLevelWebJsReportsUnsupportedDiagnostic() {
        let bridge = DefaultJavaSourceBridge()
        var logs: [String] = []
        bridge.onLog = { logs.append($0) }
        let rule = AnalyzeRule(source: bridge)
        rule.setContent("<html><body>正文</body></html>")

        _ = rule.getString("@webjs:document.body.innerText")

        #expect(logs.contains { $0.contains("@webjs") && $0.contains("不支持") },
                "规则级 @webjs 不支持时应产生可诊断日志，而不是静默返回空")
    }
}
