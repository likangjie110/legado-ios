import Foundation

/// 正则解析器（忠实移植 Android `AnalyzeByRegex.kt`）。
///
/// 规则串以 `&&` 切分为多段正则，逐段串行应用：非末段把所有完整匹配拼接后
/// 交给下一段；末段返回所有捕获组（组 0 = 完整匹配）。
public enum RegexAnalyzer {

    /// 单个元素：`getElement` 语义
    /// - Returns: 末段正则的匹配组列表（[0]=完整匹配）；任意一段无匹配返回 nil
    public static func getElement(res: String, regs: [String], index: Int = 0) -> [String]? {
        guard regs.indices.contains(index), !regs[index].isEmpty else { return nil }
        var vIndex = index
        guard let matcher = match(res, regex: regs[vIndex]) else { return nil }
        // 判断索引的规则是最后一个规则
        if vIndex + 1 == regs.count {
            return matcher.map { $0 }
        } else {
            let result = matcher.joined()
            vIndex += 1
            return getElement(res: result, regs: regs, index: vIndex)
        }
    }

    /// 元素列表：`getElements` 语义
    /// - Returns: 每个匹配的组列表；末段无匹配返回空数组
    public static func getElements(res: String, regs: [String], index: Int = 0) -> [[String]] {
        // 空规则（如模板展开为空）不得访问 regs[0]；空正则会产生海量空匹配，同样视为无规则
        guard regs.indices.contains(index), !regs[index].isEmpty else { return [] }
        var vIndex = index
        guard let matches = matchAll(res, regex: regs[vIndex]), !matches.isEmpty else { return [] }
        // 判断索引的规则是最后一个规则
        if vIndex + 1 == regs.count {
            return matches
        } else {
            let result = matches.map { $0[0] }.joined()
            vIndex += 1
            return getElements(res: result, regs: regs, index: vIndex)
        }
    }

    // MARK: - 私有

    /// 返回首个匹配的所有组（组 0 = 完整匹配）
    private static func match(_ res: String, regex: String) -> [String]? {
        guard let nsRegex = try? NSRegularExpression(pattern: regex) else { return nil }
        let ns = res as NSString
        guard let first = nsRegex.firstMatch(in: res, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return (0..<first.numberOfRanges).map { i in
            let r = first.range(at: i)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
    }

    /// 返回所有匹配的组列表
    private static func matchAll(_ res: String, regex: String) -> [[String]]? {
        guard let nsRegex = try? NSRegularExpression(pattern: regex) else { return nil }
        let ns = res as NSString
        let matches = nsRegex.matches(in: res, range: NSRange(location: 0, length: ns.length))
        return matches.map { m in
            (0..<m.numberOfRanges).map { i in
                let r = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
        }
    }
}
