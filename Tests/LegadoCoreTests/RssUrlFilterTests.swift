import Foundation
import Testing
@testable import LegadoCore

@Suite("RssUrlFilter")
struct RssUrlFilterTests {

    private func url(_ s: String) -> URL? { URL(string: s) }

    @Test("黑名单命中拦截")
    func blocklistHit() {
        let cfg = RssUrlFilter.Config(allowlist: [], blocklist: ["ads.example.com"])
        #expect(RssUrlFilter.shouldAllow(url: url("https://ads.example.com/banner.png"), config: cfg) == false)
        // 子域命中
        #expect(RssUrlFilter.shouldAllow(url: url("https://cdn.ads.example.com/x"), config: cfg) == false)
        // 无关域名放行
        #expect(RssUrlFilter.shouldAllow(url: url("https://article.example.com/1"), config: cfg) == true)
    }

    @Test("通配符黑名单")
    func wildcardBlocklist() {
        let cfg = RssUrlFilter.Config(allowlist: [], blocklist: ["*.tracker.com"])
        #expect(RssUrlFilter.shouldAllow(url: url("https://a.tracker.com/p"), config: cfg) == false)
        #expect(RssUrlFilter.shouldAllow(url: url("https://tracker.com/p"), config: cfg) == false)
        #expect(RssUrlFilter.shouldAllow(url: url("https://safe.com/p"), config: cfg) == true)
    }

    @Test("完整 URL 前缀黑名单")
    func fullUrlBlocklist() {
        let cfg = RssUrlFilter.Config(allowlist: [], blocklist: ["https://cdn.example.com/img/"])
        #expect(RssUrlFilter.shouldAllow(url: url("https://cdn.example.com/img/a.jpg"), config: cfg) == false)
        #expect(RssUrlFilter.shouldAllow(url: url("https://cdn.example.com/js/a.js"), config: cfg) == true)
    }

    @Test("白名单非空时仅放行命中")
    func allowlistGate() {
        let cfg = RssUrlFilter.Config(allowlist: ["article.example.com"], blocklist: [])
        #expect(RssUrlFilter.shouldAllow(url: url("https://article.example.com/1"), config: cfg) == true)
        #expect(RssUrlFilter.shouldAllow(url: url("https://other.com/1"), config: cfg) == false)
    }

    @Test("白名单为空默认放行")
    func emptyAllowlistPasses() {
        let cfg = RssUrlFilter.Config(allowlist: [], blocklist: [])
        #expect(RssUrlFilter.shouldAllow(url: url("https://anything.com/a"), config: cfg) == true)
    }

    @Test("nil URL 拦截")
    func nilUrl() {
        let cfg = RssUrlFilter.Config(allowlist: [], blocklist: [])
        #expect(RssUrlFilter.shouldAllow(url: nil, config: cfg) == false)
    }

    @Test("黑白名单同时配置：黑名单优先")
    func blocklistWins() {
        let cfg = RssUrlFilter.Config(allowlist: ["ads.example.com"], blocklist: ["ads.example.com"])
        #expect(RssUrlFilter.shouldAllow(url: url("https://ads.example.com/x"), config: cfg) == false)
    }

    @Test("多行文本解析与序列化")
    func parseSerialize() {
        let cfg = RssUrlFilter.Config.parse(
            allowlistText: "a.com\n\nb.com\n",
            blocklistText: "  \nads.com"
        )
        #expect(cfg.allowlist == ["a.com", "b.com"])
        #expect(cfg.blocklist == ["ads.com"])
        #expect(cfg.allowlistText() == "a.com\nb.com")
    }

    @Test("通配符规则不再匹配完整 URL query 中的域名（P1-a）")
    func wildcardNotMatchQuerySubstring() {
        // 黑名单 *.tracker.com：URL 是 safe.com，query 含 tracker.com → 不应拦截
        let cfg = RssUrlFilter.Config(allowlist: [], blocklist: ["*.tracker.com"])
        #expect(RssUrlFilter.shouldAllow(url: url("https://safe.com/?p=a.tracker.com"), config: cfg) == true)
        // 对照：真正的 tracker 子域仍被拦截
        #expect(RssUrlFilter.shouldAllow(url: url("https://a.tracker.com/p"), config: cfg) == false)
    }

    @Test("白名单不被 query 中包含的域名绕过（P1-a）")
    func allowlistNotBypassedByQuery() {
        // 白名单 foo.example.com：URL 是 evil.com，query 含 foo.example.com → 不放行
        let cfg = RssUrlFilter.Config(allowlist: ["foo.example.com"], blocklist: [])
        #expect(RssUrlFilter.shouldAllow(url: url("https://evil.com/redirect?target=foo.example.com"), config: cfg) == false)
        // 对照：真正的 foo.example.com 子域放行
        #expect(RssUrlFilter.shouldAllow(url: url("https://foo.example.com/post"), config: cfg) == true)
    }
}
