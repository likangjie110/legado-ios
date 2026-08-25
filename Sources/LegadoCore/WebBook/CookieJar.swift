import Foundation

/// Cookie Jar 工具（纯逻辑，可在 macOS 单测）。
///
/// 负责登录 Cookie 的「序列化 / 反序列化 / 按域过滤」，输出 Android/legado 一致的
/// `"name=value; name2=value2"` 存储格式，供书源请求经 `cookieProvider` 注入 `Cookie` 请求头。
///
/// 为什么把「序列化 + 域过滤」抽成纯函数：`WKHTTPCookieStore` / `document.cookie` 抓取
/// 本身依赖 WebKit（仅 App/真机）；把可测的过滤与序列化逻辑放到 Core，便于 `swift test`
/// 覆盖，且与注入端（`WebBook.makeAnalyzeUrl` → `addHeader("Cookie", …)`）直接对齐。
public enum CookieJar {

    // MARK: - 序列化 / 反序列化

    /// `[String: String]` → `"name=value; name2=value2"`。
    /// 空值 cookie（只有名、无 `=`）也按 `name=` 序列化；空键会被跳过。
    public static func serialize(_ entries: [String: String]) -> String {
        entries
            .filter { !$0.key.isEmpty && !$0.key.contains(";") && !$0.key.contains("=") }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "; ")
    }

    /// `"name=value; name2=value2"` → `[String: String]`（宽容解析：
    /// 段内无 `=` 的视为空值；允许 `name = value` 留有空格）。
    public static func parse(_ string: String) -> [String: String] {
        var result: [String: String] = [:]
        guard !string.isEmpty else { return result }
        for part in string.components(separatedBy: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let eq = trimmed.firstIndex(of: "=") else {
                if !trimmed.isEmpty { result[trimmed] = "" }
                continue
            }
            let name = String(trimmed[..<eq]).trimmingCharacters(in: .whitespacesAndNewlines)
            let value = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { result[name] = value }
        }
        return result
    }

    // MARK: - 域过滤（WKHTTPCookieStore 抓取后，只保留书源相关域名的 Cookie）

    /// 从 `[HTTPCookie]` 中挑出属于指定域名（或与其为父子域关系）的 cookie，
    /// 并序列化为 `"name=value; name2=value2"`。
    public static func serialize(httpCookies: [HTTPCookie], domain: String) -> String {
        serialize(httpCookies: httpCookies, domains: [domain])
    }

    /// 多域版本：保留属于任意一个给定域（或其父子域）的 cookie。
    /// 用于登录页域（loginUrl host）与书源域（bookSourceUrl host）不同时，两个域的 cookie 都保留。
    public static func serialize(httpCookies: [HTTPCookie], domains: [String]) -> String {
        let filtered = filter(httpCookies: httpCookies, domains: domains)
        var entries: [String: String] = [:]
        for c in filtered where !c.name.isEmpty {
            entries[c.name] = c.value
        }
        return serialize(entries)
    }

    /// 域匹配：cookie 的 `domain` 为空（host-only 未带域）视为匹配；
    /// 否则要求 cookie 域与目标 host 相等，或互为父子域（去掉前导 `.` 后比较）。
    public static func filter(httpCookies: [HTTPCookie], domain: String) -> [HTTPCookie] {
        filter(httpCookies: httpCookies, domains: [domain])
    }

    /// 多域版本：cookie 域匹配任意一个给定域（或其父子域）即保留；目标域集合为空则全部丢弃。
    public static func filter(httpCookies: [HTTPCookie], domains: [String]) -> [HTTPCookie] {
        let targets = domains.map(normalize).filter { !$0.isEmpty }
        guard !targets.isEmpty else { return [] }
        return httpCookies.filter { cookie in
            let cDomain = cookie.domain
            guard !cDomain.isEmpty else { return true }
            let d = normalize(cDomain)
            return targets.contains { target in domainMatches(target: target, cookieDomain: d) }
        }
    }

    /// 判断 host 是否属于给定的域集合（等于或为其中某个域的父子域）。
    /// 用于「document.cookie 兜底」按与 httpCookieStore 相同的域集合约束。
    public static func hostInDomains(_ host: String, domains: [String]) -> Bool {
        let h = normalize(host)
        guard !h.isEmpty else { return false }
        let targets = domains.map(normalize).filter { !$0.isEmpty }
        return targets.contains { target in domainMatches(target: target, cookieDomain: h) }
    }

    /// 合并两个 jar（后者覆盖同名），返回串行化结果。
    public static func merge(_ base: String, _ extra: String) -> String {
        var entries = parse(base)
        for (k, v) in parse(extra) { entries[k] = v }
        return serialize(entries)
    }

    // MARK: - 私有

    /// 两个已 normalize（去掉前导 `.`、小写）的域是否相等或互为父子域。
    private static func domainMatches(target: String, cookieDomain: String) -> Bool {
        if target == cookieDomain { return true }
        // cookie 域是目标 host 的父域（如 target=www.example.com，cookie 域=example.com）
        if target.hasSuffix("." + cookieDomain) { return true }
        // 目标 host 是 cookie 域的父域（如 target=example.com，cookie 域=sub.example.com）
        if cookieDomain.hasSuffix("." + target) { return true }
        return false
    }

    /// 去掉首尾空白、小写化、去掉前导 `.`（cookie domain 常见 ` .example.com`）。
    private static func normalize(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while t.hasPrefix(".") { t.removeFirst() }
        return t
    }
}
