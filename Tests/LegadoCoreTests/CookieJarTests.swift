import Foundation
import Testing
@testable import LegadoCore

/// Cookie Jar 序列化 / 域过滤单测（`swift test`，macOS）。
struct CookieJarTests {

    // MARK: - 序列化 / 反序列化

    @Test func serializeDict() {
        let jar = CookieJar.serialize(["session": "abc123", "uid": "42"])
        // 顺序不保证，只校验键值对都在
        let entries = CookieJar.parse(jar)
        #expect(entries["session"] == "abc123")
        #expect(entries["uid"] == "42")
    }

    @Test func serializeSkipsEmptyName() {
        let jar = CookieJar.serialize(["": "x", "ok": "y"])
        #expect(!jar.contains("=x"))
        #expect(jar == "ok=y")
    }

    @Test func parseBasic() {
        let jar = CookieJar.parse("session=abc123; uid=42")
        #expect(jar == ["session": "abc123", "uid": "42"])
    }

    @Test func parseHonorsSpaces() {
        let jar = CookieJar.parse(" session = abc123 ; uid = 42 ")
        #expect(jar == ["session": "abc123", "uid": "42"])
    }

    @Test func parseValueWithoutEquals() {
        let jar = CookieJar.parse("flag; session=abc")
        #expect(jar["flag"] == "")
        #expect(jar["session"] == "abc")
    }

    @Test func parseEmpty() {
        #expect(CookieJar.parse("").isEmpty)
        #expect(CookieJar.parse("   ").isEmpty)
    }

    @Test func roundTrip() {
        let original = ["a": "1", "b": "2", "c": "3"]
        let jar = CookieJar.serialize(original)
        #expect(CookieJar.parse(jar) == original)
    }

    @Test func mergeOverrides() {
        let merged = CookieJar.merge("a=1; b=2", "b=9; c=3")
        #expect(CookieJar.parse(merged) == ["a": "1", "b": "9", "c": "3"])
    }

    // MARK: - 域过滤（HTTPCookie）

    /// 造一个 cookie 的小工具（仅用于测试；domain 为空表示 host-only）。
    private func cookie(name: String, value: String, domain: String?) -> HTTPCookie {
        HTTPCookie(properties: [
            .name: name,
            .value: value,
            .domain: domain ?? "",
            .path: "/"
        ])!
    }

    @Test func filterByExactHost() {
        let c1 = cookie(name: "sid", value: "1", domain: "www.example.com")
        let c2 = cookie(name: "other", value: "2", domain: "www.other.com")
        let jar = CookieJar.serialize(httpCookies: [c1, c2], domain: "www.example.com")
        let parsed = CookieJar.parse(jar)
        #expect(parsed["sid"] == "1")
        #expect(parsed["other"] == nil)
    }

    @Test func filterParentDomain() {
        // cookie 域是父域（.example.com），目标为子域
        let c1 = cookie(name: "sid", value: "1", domain: ".example.com")
        let jar = CookieJar.serialize(httpCookies: [c1], domain: "www.example.com")
        #expect(CookieJar.parse(jar)["sid"] == "1")
    }

    @Test func filterSubdomain() {
        // 目标为父域，cookie 域为子域
        let c1 = cookie(name: "sid", value: "1", domain: "sub.example.com")
        let jar = CookieJar.serialize(httpCookies: [c1], domain: "example.com")
        #expect(CookieJar.parse(jar)["sid"] == "1")
    }

    @Test func filterEmptyTargetDomainReturnsNothing() {
        // 目标域为空 → 不匹配任何 cookie
        let c1 = cookie(name: "sid", value: "1", domain: "www.example.com")
        let jar = CookieJar.serialize(httpCookies: [c1], domain: "")
        #expect(jar.isEmpty)
    }

    @Test func filterIgnoresDifferentDomain() {
        let c1 = cookie(name: "sid", value: "1", domain: "example.com")
        let jar = CookieJar.serialize(httpCookies: [c1], domain: "completely-other.net")
        #expect(jar.isEmpty)
    }

    @Test func filterUsesOriginUrlHost() {
        // 用 originURL 生成的 cookie，其 domain 取自 URL host
        guard let c = HTTPCookie(properties: [
            .name: "sid", .value: "1", .path: "/",
            .originURL: URL(string: "https://www.example.com/login")!
        ]) else {
            Issue.record("无法创建 originURL cookie")
            return
        }
        let jar = CookieJar.serialize(httpCookies: [c], domain: "www.example.com")
        #expect(CookieJar.parse(jar)["sid"] == "1")
    }

    @Test func filterRetainsBothDomains() {
        // loginUrl 域与书源域不同：两个域的 cookie 都要保留，无关域丢弃
        let c1 = cookie(name: "sid", value: "1", domain: "login.example.com")
        let c2 = cookie(name: "uid", value: "2", domain: "www.book.com")
        let c3 = cookie(name: "other", value: "3", domain: "unrelated.net")
        let jar = CookieJar.serialize(httpCookies: [c1, c2, c3],
                                      domains: ["login.example.com", "www.book.com"])
        let parsed = CookieJar.parse(jar)
        #expect(parsed["sid"] == "1")
        #expect(parsed["uid"] == "2")
        #expect(parsed["other"] == nil)
    }

    @Test func hostInDomains() {
        // document.cookie 兜底：仅当页面域在允许集合内才合并
        #expect(CookieJar.hostInDomains("login.example.com",
                                       domains: ["login.example.com", "www.book.com"]))
        #expect(CookieJar.hostInDomains("sub.login.example.com", domains: ["login.example.com"]))
        #expect(!CookieJar.hostInDomains("unrelated.net", domains: ["login.example.com"]))
        #expect(!CookieJar.hostInDomains("", domains: ["login.example.com"]))
        #expect(!CookieJar.hostInDomains("login.example.com", domains: []))
    }
}
