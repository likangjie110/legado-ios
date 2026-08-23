import Foundation

/// 正文/标题替换净化（移植 Android `ContentProcessor.kt` v1 子集）。
///
/// 支持：
/// - 正则/普通替换（按 `ReplaceRule.isRegex`）
/// - 作用范围过滤：`scopeTitle` / `scopeContent`、`scope`（「书名;书源URL」白名单）、`excludeScope`（黑名单）
/// - 未启用规则跳过
public enum ContentProcessor {

    /// 应用替换规则到文本。
    /// - Parameters:
    ///   - text: 待处理文本（正文或标题）
    ///   - rules: 替换规则（内部跳过未启用、作用域不匹配的）
    ///   - isTitle: 是否为标题（决定按 `scopeTitle` 还是 `scopeContent` 过滤）
    ///   - book: 当前书籍（用于 scope/excludeScope 匹配；nil 时不作范围过滤）
    public static func apply(_ text: String, rules: [ReplaceRule], isTitle: Bool, book: Book? = nil) -> String {
        var result = text
        for rule in rules {
            guard rule.isEnabled else { continue }
            if isTitle && !rule.scopeTitle { continue }
            if !isTitle && !rule.scopeContent { continue }
            if let book, !matchesScope(rule, book: book) { continue }
            result = apply(rule, to: result)
        }
        return result
    }

    /// 单条规则替换（正则模板非法/编译失败时原样返回）。
    private static func apply(_ rule: ReplaceRule, to text: String) -> String {
        guard !rule.pattern.isEmpty else { return text }
        if rule.isRegex {
            guard let regex = try? NSRegularExpression(pattern: rule.pattern, options: [.caseInsensitive]) else {
                return text
            }
            let range = NSRange(text.startIndex..., in: text)
            return (try? regex.stringByReplacingMatches(in: text, range: range, withTemplate: rule.replacement)) ?? text
        }
        return text.replacingOccurrences(of: rule.pattern, with: rule.replacement)
    }

    /// scope 为分号分隔的「书名/书源URL」白名单；excludeScope 为黑名单。
    /// 与 Android 一致：exclude 优先于 include。
    private static func matchesScope(_ rule: ReplaceRule, book: Book) -> Bool {
        if let exclude = rule.excludeScope, !exclude.isEmpty {
            let parts = scopeParts(exclude)
            if parts.contains(book.name) || parts.contains(book.origin) { return false }
        }
        if let scope = rule.scope, !scope.isEmpty {
            let parts = scopeParts(scope)
            if !parts.isEmpty && !(parts.contains(book.name) || parts.contains(book.origin)) { return false }
        }
        return true
    }

    private static func scopeParts(_ raw: String) -> [String] {
        raw.components(separatedBy: ";").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
    }
}
