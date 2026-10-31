import Foundation
import Testing
import os

@testable import LegadoCore

/// 动态性能预算：只拦截数量级回归，不做精确基准。
///
/// - 每项先预热一次（排除 CoreText 字体、OpenCC 字典、SwiftSoup 缓存等首次建立的成本），
///   再取 3 次运行的**中位数**，阈值取当前开发机 Debug 构建实测值的 5–10 倍，
///   给 CI 机器差异与并行测试留足余量，避免 flaky。
/// - 计时使用 `ContinuousClock`（单调时钟），不受系统时间调整影响。
/// - 实测值通过 `Logger` 与 Swift Testing 附件输出：`swift test --filter PerformanceBudget`
///   会打印 `⎙ Attached '<label> <ms> ms.txt'`，附件名即实测毫秒数；
///   需要完整日志时用 `log stream --predicate 'category == "PerformanceBudget"'`。
///   基线与阈值推导记录在 `docs/quality-gates.md` 的「Baselines and limits」一节。
///
/// 2026-11-01 本机 Debug 实测（多次中位数）：分页约 150 ms / 1 000 轮规则求值约 190–200 ms / 8.5 万字符繁简转换约 7–9 ms；
/// 对应预算为 2 000 ms、2 000 ms、100 ms，约等于基线的 10 倍。
@Suite("PerformanceBudget")
struct PerformanceBudgetTests {

    private static let logger = Logger(subsystem: "com.legado.core.tests", category: "PerformanceBudget")

    /// 预热一次后取 3 次测量的中位数，降低单次抖动的影响。
    private static func medianDuration(_ body: () -> Void) -> Duration {
        body()
        let clock = ContinuousClock()
        var samples: [Duration] = []
        for _ in 0..<3 {
            samples.append(clock.measure(body))
        }
        return samples.sorted()[1]
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1_000_000_000_000_000
    }

    /// 用结构化日志 + 测试附件输出实测值（`print` 被 T-gate 视为非结构化日志，测试同样遵守）。
    private static func report(_ label: String, milliseconds: Double, detail: String) {
        let name = "\(label) \(String(format: "%.1f", milliseconds)) ms"
        Self.logger.notice("\(name, privacy: .public) — \(detail, privacy: .public)")
        Attachment.record("\(name) — \(detail)", named: name)
    }

    @Test("分页：约 12 万字符的纯文本")
    func paginationBudget() {
        let paragraph = "山色空蒙雨亦奇，水光潋滟晴方好。行到水穷处，坐看云起时。\n"
        let text = String(repeating: paragraph, count: 4_000)
        let settings = ReaderPageSettings()
        var pageCount = 0
        let elapsed = Self.medianDuration {
            pageCount = PageLayoutEngine.paginate(text: text, settings: settings).count
        }
        let measured = Self.milliseconds(elapsed)
        Self.report("pagination", milliseconds: measured, detail: "\(text.count) chars -> \(pageCount) pages")
        #expect(pageCount > 0)
        #expect(elapsed < .milliseconds(2_000), "pagination took \(measured) ms, budget 2 000 ms")
    }

    @Test("规则解析：1 000 轮 HTML 规则求值（每轮 3 条规则）")
    func analyzeRuleBudget() {
        let item = "<li><a href='/book/1'>书名一</a><span class='author'>作者甲</span></li>"
        let html = "<div id='list'><ul>" + String(repeating: item, count: 20) + "</ul></div>"
        let rule = AnalyzeRule()
        rule.setContent(html, baseUrl: "https://example.com/index")
        var observed = 0
        let elapsed = Self.medianDuration {
            var total = 0
            for _ in 0..<1_000 {
                total += (rule.getStringList("tag.li@text") ?? []).count
                total += rule.getString("tag.a@href", isUrl: true).count
                total += rule.getString("tag.li@text##书名##标题").count
            }
            observed = total
        }
        let measured = Self.milliseconds(elapsed)
        Self.report("analyzeRule", milliseconds: measured, detail: "1 000 rounds x 3 rules, observed \(observed)")
        #expect(observed > 0)
        #expect(elapsed < .milliseconds(2_000), "rule evaluation took \(measured) ms, budget 2 000 ms")
    }

    @Test("繁简转换：8.5 万字符")
    func chineseConverterBudget() {
        ChineseConverter.preload()
        let text = String(repeating: "中国书法与简体中文的繁简转换测试。", count: 5_000)
        var converted = ""
        let elapsed = Self.medianDuration {
            converted = ChineseConverter.convert(text, mode: .simplifiedToTraditional)
        }
        let measured = Self.milliseconds(elapsed)
        Self.report("chineseConverter", milliseconds: measured, detail: "\(text.count) chars s2t")
        #expect(converted.count == text.count)
        #expect(elapsed < .milliseconds(100), "conversion took \(measured) ms, budget 100 ms")
    }
}
