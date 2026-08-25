import Foundation

/// RSS 正文 WebView URL 黑白名单过滤（4.5）。
///
/// 规则（每条一行，支持三种形式）：
/// - `example.com`：精确匹配该 host，或匹配其任意子域（`foo.example.com`）。
/// - `*.example.com`：匹配 host 后缀（含裸域名 `example.com` 与其子域）。
/// - `https://example.com/path`：含 `://`，按完整 URL 前缀匹配（忽略大小写）。
///
/// 决策：黑名单命中一律拦截；白名单非空时，仅在白名单命中才放行；白名单为空则默认放行。
public enum RssUrlFilter {

    /// 黑白名单配置（可持久化到 UserDefaults，用换行分隔存储）。
    public struct Config: Equatable {
        public var allowlist: [String]
        public var blocklist: [String]

        public init(allowlist: [String] = [], blocklist: [String] = []) {
            self.allowlist = allowlist
            self.blocklist = blocklist
        }

        /// 从 UserDefaults 风格的多行字符串解析（空串 / 空行忽略）。
        public static func parse(allowlistText: String, blocklistText: String) -> Config {
            Config(
                allowlist: parseLines(allowlistText),
                blocklist: parseLines(blocklistText)
            )
        }

        /// 序列化为多行字符串。
        public func allowlistText() -> String { linesText(allowlist) }
        public func blocklistText() -> String { linesText(blocklist) }

        private static func parseLines(_ s: String) -> [String] {
            s.split(separator: "\n")
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }

        private func linesText(_ arr: [String]) -> String {
            arr.joined(separator: "\n")
        }
    }

    /// 判定是否放行某个 `WKWebView` 导航目标 URL。
    public static func shouldAllow(url: URL?, config: Config) -> Bool {
        guard let url else { return false }
        let host = url.host ?? ""
        let full = url.absoluteString
        // 1) 黑名单命中：一律拦截（含自身域名/文案等）。
        if matches(host: host, full: full, rules: config.blocklist) { return false }
        // 2) 白名单非空：仅放行白名单命中项；白名单为空：默认放行。
        if config.allowlist.isEmpty { return true }
        return matches(host: host, full: full, rules: config.allowlist)
    }

    /// 单条规则是否命中 URL。
    static func matches(host: String, full: String, rules: [String]) -> Bool {
        for raw in rules {
            let rule = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if rule.isEmpty { continue }
            if rule.contains("://") {
                // 完整 URL 前缀匹配
                if full.lowercased().hasPrefix(rule.lowercased()) { return true }
            } else if rule.contains("*") {
                // 通配符：匹配 host（含裸域）+ 完整 URL
                if wildcardMatch(rule: rule, host: host, full: full) { return true }
            } else {
                // 裸 host：精确或子域后缀
                let h = host.lowercased()
                let r = rule.lowercased()
                    .replacingOccurrences(of: "https://", with: "")
                    .replacingOccurrences(of: "http://", with: "")
                if !r.isEmpty, (h == r || h.hasSuffix("." + r)) { return true }
            }
        }
        return false
    }

    /// 通配符规则匹配：`*.example.com` 匹配 host 及任意子域（含裸域名 `example.com`），
    /// 并同时尝试对完整 URL 做通配匹配。
    private static func wildcardMatch(rule: String, host: String, full: String) -> Bool {
        let pattern = NSRegularExpression.escapedPattern(for: rule)
            .replacingOccurrences(of: "\\*", with: ".*")
        let hostLower = host.lowercased()
        // 1) host 完全匹配（含子域）：`*.example.com` 亦命中 `example.com`
        if let regex = try? NSRegularExpression(pattern: "^(\(pattern))$", options: [.caseInsensitive]) {
            if regex.firstMatch(in: hostLower, options: [], range: NSRange(location: 0, length: (hostLower as NSString).length)) != nil {
                return true
            }
        }
        // 2) `*.example.com` 的裸域后缀匹配
        if let suffix = suffixIfStar(rule) {
            if hostLower == suffix || hostLower.hasSuffix("." + suffix) { return true }
        }
        // 3) 完整 URL 通配匹配
        if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            if regex.firstMatch(in: full, options: [], range: NSRange(location: 0, length: (full as NSString).length)) != nil {
                return true
            }
        }
        return false
    }

    /// 若规则以 `*.` 开头，返回去掉 `*.` 后的裸域（用于匹配主域名）。
    private static func suffixIfStar(_ rule: String) -> String? {
        guard rule.hasPrefix("*.") else { return nil }
        return String(rule.dropFirst(2))
    }
}
