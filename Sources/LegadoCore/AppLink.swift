import Foundation

/// 应用深链（legado://）的生成与解析。
///
/// Widget「最近阅读」需要把任意 bookUrl（通常自带 `?`/`&` 查询参数）作为
/// `legado://read?url=<bookUrl>` 的查询值传递。手工字符串拼接 + `urlQueryAllowed`
/// 不会转义 `&`/`=`，会让接收端只解析到第一个参数（含 `&` 的书籍 URL 被截断）；
/// 这里统一用 `URLComponents`/`URLQueryItem` 编解码，保证生成与解析对称。
public enum AppLink {
    /// Widget 最近阅读深链：`legado://read?url=<bookUrl>`
    public static func readBook(bookUrl: String) -> URL {
        var components = URLComponents()
        components.scheme = "legado"
        components.host = "read"
        components.queryItems = [URLQueryItem(name: "url", value: bookUrl)]
        // scheme/host 恒定合法；兜底保持与原实现一致的书架深链
        return components.url ?? URL(string: "legado://bookshelf")!
    }

    /// 读取深链查询参数（与 `readBook` 使用的编码规则对称）。
    public static func queryValue(_ name: String, in url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == name }?.value
    }
}
