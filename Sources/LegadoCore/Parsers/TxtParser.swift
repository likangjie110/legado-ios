import Foundation

/// 本地 TXT 章节范围（start/end 为 UTF-16 单元偏移，与 NSString/NSRange 一致；end 不包含在范围内）
public struct TxtChapterRange: Equatable {
    public var title: String
    public var start: Int
    public var end: Int
}

/// 本地 TXT 解析（移植 Android `TextFile.kt` 的 getTocRule + analyze）。
///
/// - 规则选择：对启用的 TxtTocRule（按 serialNumber 排序）正则匹配评分，
///   取章节数最多且 `csNum >= numE*3` 的规则（>70 章提前停）
/// - `replacement` 字段是 JS 标题格式化器（绑定 result/index/prevTitle/prevLength）
public enum TxtParser {

    /// 解析文本为章节列表（无规则命中时整文件单章）
    public static func parse(
        text: String,
        rules: [TxtTocRule],
        engine: (any JSScriptExecutor)? = nil
    ) -> [TxtChapterRange] {
        guard let rule = selectBestRule(text: text, rules: rules) else {
            return [TxtChapterRange(title: "全文", start: 0, end: text.utf16.count)]
        }
        return buildChapters(text: text, rule: rule, engine: engine)
    }

    // MARK: - 规则选择（getTocRule）

    private static func selectBestRule(text: String, rules: [TxtTocRule]) -> TxtTocRule? {
        let enabled = rules.filter { $0.enable }.sorted { $0.serialNumber < $1.serialNumber }
        var maxNum = -1
        var best: TxtTocRule?
        let overRuleCount = 2
        for rule in enabled {
            guard let regex = try? NSRegularExpression(pattern: rule.rule, options: [.anchorsMatchLines]) else {
                continue
            }
            let ns = text as NSString
            let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            var start = 0
            var csNum = 0
            var numE = 0
            for m in matches {
                let contentLength = m.range.location - start
                if start == 0 || contentLength > 1000 {
                    csNum += 1
                    start = m.range.location + m.range.length
                } else if contentLength < 100 {
                    numE += 1 // 不足 100 字一般被识别为卷（错误识别）
                }
            }
            if csNum >= numE * 3 && csNum > maxNum + overRuleCount {
                maxNum = csNum
                best = rule
                if maxNum > 70 { break } // 基本匹配且靠前，不考虑后面规则
            }
        }
        return best
    }

    // MARK: - 章节构建（analyze）

    /// Android 语义：每章内容 = 本章标题后 → 下一标题前；标题前内容归"前言"章节
    private static func buildChapters(
        text: String,
        rule: TxtTocRule,
        engine: (any JSScriptExecutor)?
    ) -> [TxtChapterRange] {
        guard let regex = try? NSRegularExpression(pattern: rule.rule, options: [.anchorsMatchLines]) else {
            return [TxtChapterRange(title: "全文", start: 0, end: text.utf16.count)]
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else {
            return [TxtChapterRange(title: "全文", start: 0, end: ns.length)]
        }
        var chapters: [TxtChapterRange] = []
        // 前言（第一个标题前的内容）
        let first = matches[0]
        if first.range.location > 0 {
            let pre = (ns.substring(with: NSRange(location: 0, length: first.range.location)))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !pre.isEmpty {
                chapters.append(TxtChapterRange(title: "前言", start: 0, end: first.range.location))
            }
        }
        // 各章节：标题后 → 下一标题前
        for (i, m) in matches.enumerated() {
            let raw = ns.substring(with: m.range)
            let title = formatTitle(raw, js: rule.replacement, index: i + 1,
                                    prevTitle: chapters.last?.title, prevLength: m.range.location,
                                    engine: engine)
            let start = m.range.location + m.range.length
            let end = i + 1 < matches.count ? matches[i + 1].range.location : ns.length
            chapters.append(TxtChapterRange(title: title, start: start, end: end))
        }
        return chapters
    }

    // MARK: - 标题格式化（replacement 字段为 JS）

    private static func formatTitle(
        _ raw: String,
        js: String?,
        index: Int,
        prevTitle: String?,
        prevLength: Int,
        engine: (any JSScriptExecutor)?
    ) -> String {
        guard let js, !js.isEmpty else { return raw }
        guard let engine else { return raw }
        let bindings: [String: Any] = [
            "result": raw,
            "index": index,
            "prevTitle": prevTitle ?? "",
            "prevLength": prevLength,
        ]
        if let v = engine.evaluate(js, bindings: bindings) {
            let s = "\(v)"
            if !s.isEmpty { return s }
        }
        return raw
    }
}
