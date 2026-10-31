import Foundation
import Testing

@testable import LegadoCore

/// RSS 正文子资源黑白名单 → WKContentRuleList JSON（RssContentRuleList）
@Suite("RssContentRuleList")
struct RssContentRuleListTests {

    /// 按 WebKit 文档语义模拟规则列表：顺序应用动作，`ignore-previous-rules` 作废它之前的动作。
    private func isAllowed(_ url: String, rules: [RssContentRuleList.Rule]) -> Bool {
        var applied: [String] = []
        for rule in rules where matches(rule, url) {
            if rule.action.type == "ignore-previous-rules" {
                applied.removeAll()
            } else {
                applied.append(rule.action.type)
            }
        }
        return !applied.contains("block")
    }

    /// 单个 trigger 是否命中 URL（url-filter 未锚定时按子串匹配，与 WebKit 一致）。
    private func matches(_ rule: RssContentRuleList.Rule, _ url: String) -> Bool {
        guard
            let regex = try? NSRegularExpression(
                pattern: rule.trigger.urlFilter,
                options: [.caseInsensitive]
            )
        else { return false }
        let range = NSRange(location: 0, length: (url as NSString).length)
        return regex.firstMatch(in: url, range: range) != nil
    }

    private func patterns(_ rule: String) -> [String] {
        RssContentRuleList.patterns(forRule: rule)
    }

    @Test("黑名单：域名及其子域被 block")
    func blocklistBlocksHostAndSubdomains() {
        let config = RssUrlFilter.Config(allowlist: [], blocklist: ["ads.example.com"])
        let rules = RssContentRuleList.rules(config: config)

        #expect(rules.count == 2)
        #expect(rules.allSatisfy { $0.action.type == "block" })
        #expect(rules.allSatisfy { $0.trigger.resourceType == RssContentRuleList.subresourceTypes })
        #expect(isAllowed("https://ads.example.com/banner.png", rules: rules) == false)
        #expect(isAllowed("https://cdn.ads.example.com/x.png", rules: rules) == false)
        #expect(isAllowed("https://article.example.com/1.png", rules: rules) == true)
        // 路径/query 里出现同名字符串不应误伤（锚定在 :// 之后）
        #expect(isAllowed("https://safe.com/?u=ads.example.com", rules: rules) == true)
        #expect(isAllowed("https://evilexample.com/x.png", rules: rules) == true)
    }

    @Test("黑名单：通配符规则覆盖裸域与子域")
    func wildcardBlocklist() {
        let rules = RssContentRuleList.rules(
            config: RssUrlFilter.Config(allowlist: [], blocklist: ["*.tracker.com"])
        )
        #expect(isAllowed("https://tracker.com/a.js", rules: rules) == false)
        #expect(isAllowed("https://a.tracker.com/a.js", rules: rules) == false)
        #expect(isAllowed("https://safe.com/a.js", rules: rules) == true)
        #expect(isAllowed("https://safe.com/?p=a.tracker.com", rules: rules) == true)
    }

    @Test("黑名单：完整 URL 前缀匹配")
    func urlPrefixBlocklist() {
        let rules = RssContentRuleList.rules(
            config: RssUrlFilter.Config(allowlist: [], blocklist: ["https://cdn.example.com/img/"])
        )
        #expect(isAllowed("https://cdn.example.com/img/a.jpg", rules: rules) == false)
        #expect(isAllowed("https://cdn.example.com/js/a.js", rules: rules) == true)
    }

    @Test("白名单：非命中项全部 block，命中项放行")
    func allowlistBlocksEverythingElse() {
        let rules = RssContentRuleList.rules(
            config: RssUrlFilter.Config(allowlist: ["img.example.com"], blocklist: [])
        )
        // 首条：block 全量，且只针对子资源类型（不能误伤 loadHTMLString 的正文文档）
        #expect(rules.first?.trigger.urlFilter == ".*")
        #expect(rules.first?.action.type == "block")
        #expect(rules.first?.trigger.resourceType == RssContentRuleList.subresourceTypes)
        #expect(rules.first?.trigger.resourceType?.contains("document") == false)
        // 其后：白名单命中项放行
        #expect(rules.dropFirst().allSatisfy { $0.action.type == "ignore-previous-rules" })

        #expect(isAllowed("https://img.example.com/a.png", rules: rules) == true)
        #expect(isAllowed("https://cdn.img.example.com/a.png", rules: rules) == true)
        #expect(isAllowed("https://other.com/a.png", rules: rules) == false)
    }

    @Test("黑白名单同时配置：黑名单优先")
    func blocklistWins() {
        let rules = RssContentRuleList.rules(
            config: RssUrlFilter.Config(allowlist: ["img.example.com"], blocklist: ["ads.img.example.com"])
        )
        // 黑名单规则排在白名单放行规则之后，交集仍被 block
        #expect(rules.last?.action.type == "block")
        #expect(isAllowed("https://ads.img.example.com/a.png", rules: rules) == false)
        #expect(isAllowed("https://img.example.com/a.png", rules: rules) == true)
        #expect(isAllowed("https://other.com/a.png", rules: rules) == false)
    }

    @Test("空配置不注入规则列表")
    func emptyConfigProducesNoRules() {
        let empty = RssUrlFilter.Config(allowlist: [], blocklist: [])
        #expect(RssContentRuleList.rules(config: empty).isEmpty)
        #expect(RssContentRuleList.json(config: empty) == nil)

        let blank = RssUrlFilter.Config(allowlist: ["  "], blocklist: ["\n"])
        #expect(RssContentRuleList.rules(config: blank).isEmpty)
        #expect(RssContentRuleList.json(config: blank) == nil)
    }

    @Test("规则按字面量转义，不作正则解释")
    func escapingKeepsRulesLiteral() {
        #expect(
            patterns("https://cdn.example.com/a+b?(x)/c*d")
                == ["^https://cdn\\.example\\.com/a\\+b\\?\\(x\\)/c\\*d"]
        )
        #expect(
            patterns("my.site+ads.com")
                == [
                    "^https?://([A-Za-z0-9._@-]*\\.)?my\\.site\\+ads\\.com[:/?#]",
                    "^https?://([A-Za-z0-9._@-]*\\.)?my\\.site\\+ads\\.com$",
                ]
        )
        // 转义后匹配字面量域名，而不是「任意字符」的通配
        let rules = RssContentRuleList.rules(
            config: RssUrlFilter.Config(allowlist: [], blocklist: ["my.site+ads.com"])
        )
        #expect(isAllowed("https://my.site+ads.com/a.png", rules: rules) == false)
        #expect(isAllowed("https://myXsite+ads.com/a.png", rules: rules) == true)
    }

    @Test("无法表达的规则跳过（与导航级一致的「永不命中」）")
    func inexpressibleRulesSkipped() {
        #expect(patterns("https://例子.com/图").isEmpty)  // 非 ASCII：URL 会被百分号编码
        #expect(patterns("example.com/path").isEmpty)  // 无 scheme 却带路径：host 永不等于它
        #expect(patterns("example.com:8080").isEmpty)  // 带端口：host 不含端口
        #expect(patterns("   ").isEmpty)
        #expect(patterns("").isEmpty)

        let config = RssUrlFilter.Config(allowlist: ["https://例子.com/图"], blocklist: [])
        #expect(RssContentRuleList.rules(config: config).isEmpty)
    }

    @Test("JSON 结构可被 WKContentRuleList 规范解码")
    func jsonRoundTrip() throws {
        let config = RssUrlFilter.Config(allowlist: ["img.example.com"], blocklist: ["ads.example.com"])
        let json = try #require(RssContentRuleList.json(config: config))
        let data = try #require(json.data(using: .utf8))

        let decoded = try JSONDecoder().decode([RssContentRuleList.Rule].self, from: data)
        #expect(decoded == RssContentRuleList.rules(config: config))
        #expect(try JSONSerialization.jsonObject(with: data) is [Any])
        // 规范字段名：url-filter / resource-type / ignore-previous-rules
        #expect(json.contains("\"url-filter\""))
        #expect(json.contains("\"resource-type\""))
        #expect(json.contains("ignore-previous-rules"))
        #expect(json.unicodeScalars.allSatisfy { $0.isASCII })
    }

    @Test("规则列表标识随内容变化")
    func identifierTracksContent() {
        let first = RssContentRuleList.identifier(json: "[{\"a\":1}]")
        #expect(first == RssContentRuleList.identifier(json: "[{\"a\":1}]"))
        #expect(first != RssContentRuleList.identifier(json: "[{\"a\":2}]"))
        #expect(first.hasPrefix("rss-content-rule-list-"))
    }
}
