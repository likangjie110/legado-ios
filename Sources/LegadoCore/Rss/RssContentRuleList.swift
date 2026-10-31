import Foundation

/// RSS 正文 WebView 子资源黑白名单生成器（`WKContentRuleList` JSON）。
///
/// 导航级 `RssUrlFilter.shouldAllow` 只拦得到主框架 / 子框架导航；图片、脚本、样式等子资源
/// 不触发 `decidePolicyFor`，需要在加载早期用 `WKContentRuleList` 拦截。本类型把同一份
/// `RssUrlFilter.Config` 编译成 WebKit 规则列表 JSON，语义与导航级保持一致：
///
/// - 黑名单命中一律 block；
/// - 白名单非空时 block 所有未命中白名单的请求；
/// - 黑名单、白名单皆空时返回 `nil`，App 不注入规则列表（退化为仅导航级过滤）。
///
/// 规则顺序带语义：WebKit 按 JSON 顺序应用动作，`ignore-previous-rules` 会作废它之前的动作。
/// 因此生成顺序固定为：
/// 1. `.*` block 全部子资源类型（显式排除 `document`，避免误伤 `loadHTMLString` 的正文本身）；
/// 2. 每条白名单规则一条 `ignore-previous-rules`（命中即放行）；
/// 3. 每条黑名单规则一条 block，排在最后 —— 让「黑名单优先」在白名单放行之后依然生效。
///
/// `url-filter` 只接受 ASCII 与 JS 正则的严格子集（无交替、无断言），所以规则文本按字面量
/// 逐字符转义；含非 ASCII 字符的规则整条跳过（与导航级一致：这类规则在 `absoluteString`
/// 上同样匹配不到）。
public enum RssContentRuleList {

    /// 单条规则（字段名遵循 WKContentRuleList JSON 规范）。
    public struct Rule: Codable, Equatable {
        public struct Trigger: Codable, Equatable {
            public var urlFilter: String
            public var resourceType: [String]?

            public init(urlFilter: String, resourceType: [String]? = nil) {
                self.urlFilter = urlFilter
                self.resourceType = resourceType
            }

            enum CodingKeys: String, CodingKey {
                case urlFilter = "url-filter"
                case resourceType = "resource-type"
            }
        }

        public struct Action: Codable, Equatable {
            public var type: String

            public init(type: String) {
                self.type = type
            }
        }

        public var trigger: Trigger
        public var action: Action

        public init(trigger: Trigger, action: Action) {
            self.trigger = trigger
            self.action = action
        }
    }

    /// 需要过滤的资源类型：覆盖除 `document` 外的全部 WebKit 资源类型。
    /// 排除 `document` 是因为正文用 `loadHTMLString` 加载且没有真实 URL，一并 block 会让正文空白；
    /// 真正的文档导航仍由导航级 `decidePolicyFor` 拦截。
    public static let subresourceTypes = [
        "image", "style-sheet", "script", "font", "raw", "svg-document", "media", "popup",
    ]

    /// 匹配所有 URL（block 全量白名单模式的第一条规则）。
    static let allURLFilter = ".*"

    /// 生成规则数组；空配置返回 `[]`（表示无需注入）。
    public static func rules(config: RssUrlFilter.Config) -> [Rule] {
        let allowPatterns = patterns(for: config.allowlist)
        let blockPatterns = patterns(for: config.blocklist)
        var rules: [Rule] = []

        if !allowPatterns.isEmpty {
            rules.append(
                Rule(
                    trigger: Rule.Trigger(urlFilter: allURLFilter, resourceType: subresourceTypes),
                    action: Rule.Action(type: "block")
                ))
            for pattern in allowPatterns {
                rules.append(
                    Rule(
                        trigger: Rule.Trigger(urlFilter: pattern),
                        action: Rule.Action(type: "ignore-previous-rules")
                    ))
            }
        }
        for pattern in blockPatterns {
            rules.append(
                Rule(
                    trigger: Rule.Trigger(urlFilter: pattern, resourceType: subresourceTypes),
                    action: Rule.Action(type: "block")
                ))
        }
        return rules
    }

    /// 生成可直接交给 `WKContentRuleListStore` 的 JSON 字符串；空配置返回 `nil`（不注入）。
    public static func json(config: RssUrlFilter.Config) -> String? {
        let rules = rules(config: config)
        guard !rules.isEmpty else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(rules), let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        return text
    }

    /// 规则列表标识：内容指纹（FNV-1a 64 位，无进程随机种子），用作编译缓存键。
    /// 内容变化即得到新标识，避免 WebKit 命中旧缓存。
    public static func identifier(json: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in json.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return "rss-content-rule-list-" + String(hash, radix: 16)
    }

    /// 一组规则文本 → url-filter 正则（一条规则可能展开成 1~2 条锚定表达式）。
    static func patterns(for rules: [String]) -> [String] {
        rules.flatMap { patterns(forRule: $0) }
    }

    /// 单条规则翻译。规则是域名 / URL 前缀而不是正则，元字符必须按字面量转义。
    static func patterns(forRule raw: String) -> [String] {
        let rule = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rule.isEmpty, rule.unicodeScalars.allSatisfy({ $0.isASCII }) else { return [] }
        if rule.contains("://") {
            // 与导航级一致：完整 URL 前缀匹配（大小写不敏感由 WebKit 默认行为保证）
            return ["^" + escapedLiteral(rule)]
        }
        return hostPatterns(for: rule)
    }

    /// host 规则 → 锚定到 `://` 之后的正则。
    /// `[:/?#]` 对应「host 后面还有端口/路径/查询/片段」，`$` 对应「host 就是 URL 结尾」，
    /// 两者合起来等价于导航级的 host 精确/后缀比较，且不会误伤路径或 query 里的同名字符串。
    private static func hostPatterns(for rule: String) -> [String] {
        let isSuffixRule = rule.hasPrefix("*.")
        let host = isSuffixRule ? String(rule.dropFirst(2)) : rule
        guard isValidHostRule(host) else { return [] }
        let body = host.unicodeScalars.map { scalar -> String in
            scalar == "*" ? hostWildcard : escapedScalar(scalar)
        }.joined()
        // 裸域规则与 `*.` 前缀规则在导航级都放行子域；中段通配符规则按整 host 锚定。
        // 子域前缀只允许 host 字符（含 userinfo 的 `@`），避免 `.*` 跨过 `/`、`?` 把路径或 query 里的域名误判成子域。
        let subdomain = (isSuffixRule || !host.contains("*")) ? "([A-Za-z0-9._@-]*\\.)?" : ""
        return [
            "^https?://" + subdomain + body + "[:/?#]",
            "^https?://" + subdomain + body + "$",
        ]
    }

    /// host 通配符：只允许 host 字符，避免 `.*` 跨过 `/` 误伤路径。
    private static let hostWildcard = "[A-Za-z0-9._-]*"

    /// host 规则形状校验：导航级只在 host 上比较，含路径/端口/空白的规则永远不会命中，直接跳过。
    private static func isValidHostRule(_ host: String) -> Bool {
        guard !host.isEmpty, !host.hasPrefix(".") else { return false }
        return !host.contains { "/:#?@[] \t".contains($0) }
    }

    /// 字面量转义：规则里的 `.`、`+`、`*` 等元字符按普通字符匹配。
    static func escapedLiteral(_ literal: String) -> String {
        literal.unicodeScalars.map { escapedScalar($0) }.joined()
    }

    /// 单个字符的字面量转义。
    private static func escapedScalar(_ scalar: Unicode.Scalar) -> String {
        let text = String(Character(scalar))
        return regexMetacharacters.contains(scalar) ? "\\" + text : text
    }

    /// WKContentRuleList 支持的 JS 正则子集里需要转义的元字符。
    private static let regexMetacharacters: Set<Unicode.Scalar> = [
        ".", "+", "*", "?", "(", ")", "[", "]", "{", "}", "^", "$", "\\", "|",
    ]
}
