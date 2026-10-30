import Foundation

/// 通用的规则切分处理（忠实移植 Android `RuleAnalyzer.kt`）。
///
/// 解决 jsonPath 自带的 "&&"/"||" 与阅读规则冲突，以及规则正则或字符串中包含
/// "&&"、"||"、"%%"、"@" 导致的冲突——通过平衡嵌套扫描筛选器 `[...]`/`(...)` 实现。
public final class RuleAnalyzer {
    /// 转义字符
    private static let esc: Character = "\\"

    /// 解析诊断错误（书源规则来自外部输入，不得触发进程崩溃）。
    public enum RuleAnalyzerError: Error, Equatable {
        /// 筛选器 `[...]` / `(...)` 未闭合。`offset` 为检测到不平衡时的扫描位置。
        case unbalanced(offset: Int, opener: Character)
    }

    private var queue: String
    private var pos = 0
    private var start = 0
    private var startX = 0
    private var rule: [String] = []
    private var step = 0
    /// 当前分割字符串
    public private(set) var elementsType = ""
    /// 解析错误（首个；nil 表示规则平衡）。解析保持容错：出错时把剩余文本作为末段规则返回。
    public private(set) var parseError: RuleAnalyzerError?

    public init(data: String, code: Bool = false) {
        self.queue = data
        self.chompBalanced = code ? RuleAnalyzer.chompCodeBalanced : RuleAnalyzer.chompRuleBalanced
    }

    /// 修剪当前规则之前的 "@" 或空白符
    public func trim() {
        let chars = Array(queue)
        if pos < chars.count && (chars[pos] == "@" || chars[pos] < "!") {
            pos += 1
            while pos < chars.count && (chars[pos] == "@" || chars[pos] < "!") { pos += 1 }
            start = pos
            startX = pos
        }
    }

    /// 将 pos 重置为 0，方便复用
    public func reSetPos() {
        pos = 0
        startX = 0
    }

    // MARK: - 私有扫描原语

    /// 从剩余字串中拉出一个字符串，直到但不包括匹配序列（区分大小写）
    private func consumeTo(_ seq: String) -> Bool {
        start = pos
        let from = queue.index(queue.startIndex, offsetBy: pos)
        if let range = queue.range(of: seq, options: [], range: from..<queue.endIndex) {
            pos = queue.distance(from: queue.startIndex, to: range.lowerBound)
            return true
        }
        return false
    }

    /// 从剩余字串中拉出一个字符串，直到但不包括匹配序列（匹配参数列表中一项即为匹配）
    private func consumeToAny(_ seq: [String]) -> Bool {
        var p = pos
        let chars = Array(queue)
        while p < chars.count {
            for s in seq {
                if p + s.count <= chars.count && String(chars[p..<(p + s.count)]) == s {
                    step = s.count
                    pos = p
                    return true
                }
            }
            p += 1
        }
        return false
    }

    /// 查找下一个筛选器起始符 `[` 或 `(`，返回位置（字符索引）
    private func findToAny(_ seq: Set<Character>) -> Int {
        var p = pos
        let chars = Array(queue)
        while p < chars.count {
            if seq.contains(chars[p]) { return p }
            p += 1
        }
        return -1
    }

    /// 拉出一个非内嵌代码平衡组（存在转义文本）——用于 JSON/JS 场景
    private static func chompCodeBalanced(_ queue: String, from pos: inout Int, open: Character, close: Character) -> Bool {
        let chars = Array(queue)
        var p = pos
        var depth = 0
        var otherDepth = 0
        var inSingleQuote = false
        var inDoubleQuote = false
        repeat {
            if p == chars.count { break }
            let c = chars[p]; p += 1
            if c != esc {
                if c == "'" && !inDoubleQuote { inSingleQuote.toggle() }
                else if c == "\"" && !inSingleQuote { inDoubleQuote.toggle() }
                if inSingleQuote || inDoubleQuote { continue }
                if c == "[" { depth += 1 }
                else if c == "]" { depth -= 1 }
                else if depth == 0 {
                    if c == open { otherDepth += 1 }
                    else if c == close { otherDepth -= 1 }
                }
            } else {
                p += 1
            }
        } while depth > 0 || otherDepth > 0
        if depth > 0 || otherDepth > 0 { return false }
        pos = p
        return true
    }

    /// 拉出一个规则平衡组（引号内转义字符无效）——用于 XPath/JSoup 场景
    private static func chompRuleBalanced(_ queue: String, from pos: inout Int, open: Character, close: Character) -> Bool {
        let chars = Array(queue)
        var p = pos
        var depth = 0
        var inSingleQuote = false
        var inDoubleQuote = false
        repeat {
            if p == chars.count { break }
            let c = chars[p]; p += 1
            if c == "'" && !inDoubleQuote { inSingleQuote.toggle() }
            else if c == "\"" && !inSingleQuote { inDoubleQuote.toggle() }
            if inSingleQuote || inDoubleQuote { continue }
            else if c == "\\" {
                p += 1
                continue
            }
            if c == open { depth += 1 }
            else if c == close { depth -= 1 }
        } while depth > 0
        if depth > 0 { return false }
        pos = p
        return true
    }

    /// 平衡组函数（code=true 用 chompCodeBalanced）
    private let chompBalanced: (String, inout Int, Character, Character) -> Bool

    // MARK: - 规则切分

    /// 首段匹配（elementsType 为空）
    @discardableResult
    public func splitRule(_ splits: [String]) -> [String] {
        if splits.count == 1 {
            elementsType = splits[0]
            if !consumeTo(elementsType) {
                rule.append(String(queue.suffix(queue.count - startX)))
                return rule
            } else {
                step = elementsType.count
                return splitRuleNext()
            }
        } else if !consumeToAny(splits) {
            rule.append(String(queue.suffix(queue.count - startX)))
            return rule
        }

        let end = pos
        pos = start

        while true {
            let st = findToAny(["[", "("])

            if st == -1 {
                rule = [String(queue[queue.index(queue.startIndex, offsetBy: startX)..<queue.index(queue.startIndex, offsetBy: end)])]
                elementsType = String(queue[queue.index(queue.startIndex, offsetBy: end)..<queue.index(queue.startIndex, offsetBy: end + step)])
                pos = end + step
                while consumeTo(elementsType) {
                    rule.append(String(queue[queue.index(queue.startIndex, offsetBy: start)..<queue.index(queue.startIndex, offsetBy: pos)]))
                    pos += step
                }
                rule.append(String(queue.suffix(queue.count - pos)))
                return rule
            }

            if st > end {
                rule = [String(queue[queue.index(queue.startIndex, offsetBy: startX)..<queue.index(queue.startIndex, offsetBy: end)])]
                elementsType = String(queue[queue.index(queue.startIndex, offsetBy: end)..<queue.index(queue.startIndex, offsetBy: end + step)])
                pos = end + step
                while consumeTo(elementsType) && pos < st {
                    rule.append(String(queue[queue.index(queue.startIndex, offsetBy: start)..<queue.index(queue.startIndex, offsetBy: pos)]))
                    pos += step
                }
                if pos > st {
                    startX = start
                    return splitRule(splits)
                } else {
                    rule.append(String(queue.suffix(queue.count - pos)))
                    return rule
                }
            }

            pos = st
            let opener = queue[queue.index(queue.startIndex, offsetBy: pos)]
            let next: Character = opener == "[" ? "]" : ")"
            if !chompBalanced(queue, &pos, opener, next) {
                if parseError == nil { parseError = .unbalanced(offset: pos, opener: opener) }
                rule.append(String(queue.suffix(queue.count - startX)))
                return rule
            }
            if end <= pos { break }
        }

        start = pos
        return splitRule(splits)
    }

    /// 二段匹配（elementsType 非空，直接按 elementsType 查找）
    @discardableResult
    private func splitRuleNext() -> [String] {
        let end = pos
        pos = start

        while true {
            let st = findToAny(["[", "("])

            if st == -1 {
                rule.append(String(queue[queue.index(queue.startIndex, offsetBy: startX)..<queue.index(queue.startIndex, offsetBy: end)]))
                pos = end + step
                while consumeTo(elementsType) {
                    rule.append(String(queue[queue.index(queue.startIndex, offsetBy: start)..<queue.index(queue.startIndex, offsetBy: pos)]))
                    pos += step
                }
                rule.append(String(queue.suffix(queue.count - pos)))
                return rule
            }

            if st > end {
                rule.append(String(queue[queue.index(queue.startIndex, offsetBy: startX)..<queue.index(queue.startIndex, offsetBy: end)]))
                pos = end + step
                while consumeTo(elementsType) && pos < st {
                    rule.append(String(queue[queue.index(queue.startIndex, offsetBy: start)..<queue.index(queue.startIndex, offsetBy: pos)]))
                    pos += step
                }
                if pos > st {
                    startX = start
                    return splitRuleNext()
                } else {
                    rule.append(String(queue.suffix(queue.count - pos)))
                    return rule
                }
            }

            pos = st
            let opener = queue[queue.index(queue.startIndex, offsetBy: pos)]
            let next: Character = opener == "[" ? "]" : ")"
            if !chompBalanced(queue, &pos, opener, next) {
                if parseError == nil { parseError = .unbalanced(offset: pos, opener: opener) }
                rule.append(String(queue.suffix(queue.count - startX)))
                return rule
            }
            if end <= pos { break }
        }

        start = pos
        if !consumeTo(elementsType) {
            rule.append(String(queue.suffix(queue.count - startX)))
            return rule
        } else {
            return splitRuleNext()
        }
    }

    // MARK: - 内嵌规则替换

    /// 替换内嵌规则（平衡嵌套形式，如 `{$.a.b}`）
    /// - Parameters:
    ///   - inner: 起始标志，如 `{$`
    ///   - startStep: 不属于规则部分的前置字符长度
    ///   - endStep: 不属于规则部分的后置字符长度
    ///   - fr: 解析内嵌规则内容，返回替换字符串；返回空则跳过
    public func innerRule(inner: String, startStep: Int = 1, endStep: Int = 1, fr: (String) -> String?) -> String {
        var st = ""
        let chars = Array(queue)
        while consumeTo(inner) {
            let posPre = pos
            if chompBalanced(queue, &pos, "{", "}") {
                let from = posPre + startStep
                let to = pos - endStep
                if to > from {
                    let innerContent = String(chars[from..<to])
                    if let frv = fr(innerContent), !frv.isEmpty {
                        st += String(chars[startX..<posPre]) + frv
                        startX = pos
                        continue
                    }
                }
            }
            pos += inner.count
        }
        if startX == 0 { return "" }
        st += String(chars.suffix(chars.count - startX))
        return st
    }

    /// 替换内嵌规则（开始/结束标志形式，如 `{{...}}`）
    public func innerRule(startStr: String, endStr: String, fr: (String) -> String?) -> String {
        var st = ""
        let chars = Array(queue)
        while consumeTo(startStr) {
            pos += startStr.count
            let posPre = pos
            if consumeTo(endStr) {
                let innerContent = String(chars[posPre..<pos])
                if let frv = fr(innerContent) {
                    st += String(chars[startX..<(posPre - startStr.count)]) + frv
                }
                pos += endStr.count
                startX = pos
            }
        }
        if startX == 0 { return queue }
        st += String(chars.suffix(chars.count - startX))
        return st
    }
}
