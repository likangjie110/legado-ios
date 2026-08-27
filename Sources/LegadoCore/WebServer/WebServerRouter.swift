import Foundation

/// Web 请求
public struct WebRequest {
    public var method: String
    public var path: String
    public var query: [String: String]
    public var headers: [String: String]
    public var body: Data

    public init(method: String, path: String, query: [String: String] = [:],
                headers: [String: String] = [:], body: Data = Data()) {
        self.method = method
        self.path = path
        self.query = query
        self.headers = headers
        self.body = body
    }
}

/// Web 响应
public struct WebResponse {
    public var status: Int
    public var headers: [String: String]
    public var body: Data

    public init(status: Int = 200, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    public static func json(_ obj: Any, status: Int = 200) -> WebResponse {
        let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
        return WebResponse(status: status, headers: ["Content-Type": "application/json; charset=utf-8"], body: data)
    }

    public static func text(_ s: String, status: Int = 200, contentType: String = "text/plain; charset=utf-8") -> WebResponse {
        WebResponse(status: status, headers: ["Content-Type": contentType], body: Data(s.utf8))
    }

    public static func notFound() -> WebResponse {
        WebResponse(status: 404, body: Data("Not Found".utf8))
    }
}

/// Web 服务器路由（纯逻辑可测）：静态文件 + JSON API。
/// 对应 Android `HttpServer.kt`（NanoHTTPD 路由面）。
public final class WebServerRouter {

    /// API 处理：GET /getBookshelf、/getBookSources 等
    public struct ApiHandlers {
        public var getBookshelf: (() -> [Any])?
        public var getBookSources: (() -> [Any])?
        public var getBookSource: ((String) -> [String: Any])?
        public var saveBookSource: ((String) -> Bool)?
        public var saveBookSources: ((String) -> Bool)?
        public var deleteBookSources: (([String]) -> Bool)?
        public var getReadConfig: (() -> [String: Any])?
        public var saveReadConfig: ((String) -> Bool)?
        public var saveBookProgress: (([String: String]) -> Bool)?
        public var saveBook: ((String) -> Bool)?
        public var deleteBook: ((String) -> Bool)?
        public var getChapterList: ((String) -> [Any])?
        public var getBookContent: (([String: String]) -> String)?
        public var refreshToc: ((String) -> Bool)?
        public var addLocalBook: ((String) -> Bool)?
        public var getRssSources: (() -> [Any])?
        public var saveRssSources: ((String) -> Bool)?
        public var deleteRssSources: (([String]) -> Bool)?
        public var getReplaceRules: (() -> [Any])?
        public var saveReplaceRule: ((String) -> Bool)?
        public var deleteReplaceRule: (([String: String]) -> Bool)?
        public var testReplaceRule: (([String: String]) -> String)?
        /// 图片代理：/cover 与 /image（按 URL 拉取图片字节）
        public var imageProxy: ((String) -> Data?)?

        public init() {}
    }

    private let api: ApiHandlers
    /// 静态资源根目录（Bundle 内 web/）
    private let staticRoot: URL?

    public init(api: ApiHandlers = ApiHandlers(), staticRoot: URL? = nil) {
        self.api = api
        self.staticRoot = staticRoot ?? Bundle.module.url(forResource: "web", withExtension: nil)
    }

    public func handle(_ request: WebRequest) -> WebResponse {
        let path = request.path == "/" ? "/index.html" : request.path
        // 静态文件优先
        if !path.hasPrefix("/api/") && !path.hasPrefix("/get") {
            if let resp = serveStatic(path) { return resp }
        }
        // API 路由
        switch (request.method, path) {
        case ("GET", "/getBookshelf"):
            return WebResponse.json(api.getBookshelf?() ?? [])
        case ("GET", "/getBookSources"):
            return WebResponse.json(api.getBookSources?() ?? [])
        case ("GET", "/getBookSource"):
            return WebResponse.json(api.getBookSource?(request.query["url"] ?? "") ?? [:])
        case ("POST", "/saveBookSource"):
            let body = String(data: request.body, encoding: .utf8) ?? ""
            return WebResponse.json(["success": api.saveBookSource?(body) ?? false])
        case ("POST", "/saveBookSources"):
            let body = String(data: request.body, encoding: .utf8) ?? ""
            return WebResponse.json(["success": api.saveBookSources?(body) ?? false])
        case ("POST", "/deleteBookSources"):
            let body = String(data: request.body, encoding: .utf8) ?? ""
            return WebResponse.json(["success": api.deleteBookSources?(Self.jsonStringArray(body)) ?? false])
        case ("GET", "/getReadConfig"):
            return WebResponse.json(api.getReadConfig?() ?? [:])
        case ("POST", "/saveReadConfig"):
            let body = String(data: request.body, encoding: .utf8) ?? ""
            return WebResponse.json(["success": api.saveReadConfig?(body) ?? false])
        case ("POST", "/saveBookProgress"):
            let body = String(data: request.body, encoding: .utf8) ?? ""
            return WebResponse.json(["success": api.saveBookProgress?(Self.jsonDict(body)) ?? false])
        case ("POST", "/saveBook"):
            let body = String(data: request.body, encoding: .utf8) ?? ""
            return WebResponse.json(["success": api.saveBook?(body) ?? false])
        case ("POST", "/deleteBook"):
            return WebResponse.json(["success": api.deleteBook?(request.query["bookUrl"] ?? "") ?? false])
        case ("GET", "/getChapterList"):
            let bookUrl = request.query["bookUrl"] ?? request.query["url"] ?? ""
            return WebResponse.json(api.getChapterList?(bookUrl) ?? [])
        case ("GET", "/getBookContent"):
            let bookUrl = request.query["bookUrl"] ?? ""
            let chapterIndex = request.query["chapterIndex"] ?? "0"
            return WebResponse.text(api.getBookContent?(["bookUrl": bookUrl, "chapterIndex": chapterIndex]) ?? "")
        case ("GET", "/refreshToc"):
            return WebResponse.json(["success": api.refreshToc?(request.query["bookUrl"] ?? "") ?? false])
        case ("POST", "/addLocalBook"):
            let body = String(data: request.body, encoding: .utf8) ?? ""
            return WebResponse.json(["success": api.addLocalBook?(body.trimmingCharacters(in: .whitespacesAndNewlines)) ?? false])
        case ("GET", "/getRssSources"):
            return WebResponse.json(api.getRssSources?() ?? [])
        case ("POST", "/saveRssSources"):
            let body = String(data: request.body, encoding: .utf8) ?? ""
            return WebResponse.json(["success": api.saveRssSources?(body) ?? false])
        case ("POST", "/deleteRssSources"):
            let body = String(data: request.body, encoding: .utf8) ?? ""
            return WebResponse.json(["success": api.deleteRssSources?(Self.jsonStringArray(body)) ?? false])
        case ("GET", "/getReplaceRules"):
            return WebResponse.json(api.getReplaceRules?() ?? [])
        case ("POST", "/saveReplaceRule"):
            let body = String(data: request.body, encoding: .utf8) ?? ""
            return WebResponse.json(["success": api.saveReplaceRule?(body) ?? false])
        case ("POST", "/deleteReplaceRule"):
            let body = String(data: request.body, encoding: .utf8) ?? ""
            return WebResponse.json(["success": api.deleteReplaceRule?(Self.jsonDict(body)) ?? false])
        case ("POST", "/testReplaceRule"):
            let body = String(data: request.body, encoding: .utf8) ?? ""
            return WebResponse.text(api.testReplaceRule?(Self.jsonDict(body)) ?? "")
        case ("GET", "/cover"), ("GET", "/image"):
            let url = request.query["url"] ?? request.query["src"] ?? ""
            guard !url.isEmpty else { return WebResponse(status: 404, body: Data()) }
            guard Self.isAllowedImageProxyURL(url) else {
                // SSRF/file:// 等非白名单地址拒绝（400）
                return WebResponse(status: 400, body: Data("Forbidden URL".utf8))
            }
            if let data = api.imageProxy?(url), !data.isEmpty {
                return WebResponse(status: 200, headers: ["Content-Type": "image/jpeg", "Cache-Control": "public, max-age=86400"],
                                   body: data)
            }
            return WebResponse(status: 404, body: Data())
        default:
            return WebResponse.notFound()
        }
    }

    /// POST body → [String: String]（宽容：对象值字符串化）
    static func jsonDict(_ body: String) -> [String: String] {
        guard let data = body.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var dict: [String: String] = [:]
        for (k, v) in obj { dict[k] = "\(v)" }
        return dict
    }

    /// POST body → [String]（删除接口）
    static func jsonStringArray(_ body: String) -> [String] {
        guard let data = body.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [String] else { return [] }
        return arr
    }

    // MARK: - 图片代理白名单

    /// `/image`、`/cover` 代理 URL 白名单（防 SSRF / file:// 本地文件读取）。
    ///
    /// - 仅允许 `http`/`https`；
    /// - 拒绝带 userinfo（`user:pass@`）的 URL；
    /// - 拒绝回环/本机/内网/链路本地/组播/未指定地址的**字面 IP** 与 `localhost`；
    /// - 域名（非字面 IP）暂不解析 DNS（命中内网的域名经用户自定义 hosts 属 S5 特性，风险可接受并在注释标注）。
    public static func isAllowedImageProxyURL(_ urlString: String) -> Bool {
        guard let url = URL(string: urlString), let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else {
            return false
        }
        guard scheme == "http" || scheme == "https" else { return false }
        guard url.user == nil, url.password == nil else { return false }
        if host == "localhost" { return false }
        // IPv6：::1（回环）、fc00::/7（ULA）、fe80::/10（链路本地）。
        // Foundation 的 URL.host 对 IPv6 可能带方括号也可能不带，统一剥离后判断。
        let ipv6 = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if ipv6.contains(":") {
            if ipv6 == "::1" { return false }
            if ipv6.hasPrefix("fc") || ipv6.hasPrefix("fd") { return false }
            if ipv6.hasPrefix("fe8") || ipv6.hasPrefix("fe9") || ipv6.hasPrefix("fea") || ipv6.hasPrefix("feb") { return false }
            return true
        }
        // IPv4 字面量：内网/回环/链路本地/未指定/组播/保留网段
        let octets = host.split(separator: ".").compactMap { Int($0) }
        if octets.count == 4, octets.allSatisfy({ (0...255).contains($0) }) {
            let a = octets[0]
            if a == 0 { return false }                       // 0.0.0.0/8
            if a == 10 { return false }                      // 10/8
            if a == 127 { return false }                     // 127/8 回环
            if a == 169, octets[1] == 254 { return false }   // 169.254/16 链路本地
            if a == 172, (16...31).contains(octets[1]) { return false } // 172.16/12
            if a == 192, octets[1] == 168 { return false }   // 192.168/16
            if a >= 224 { return false }                     // 224/4 组播 + 240/4 保留
        }
        return true
    }

    // MARK: - 静态文件

    private func serveStatic(_ path: String) -> WebResponse? {
        guard let root = staticRoot else { return nil }
        // 防目录穿越：标准化后再校验真实前缀（`..` 分量在 standardized 后已归并）
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let fileURL = root.appendingPathComponent(clean).standardizedFileURL
        let rootURL = root.standardizedFileURL
        guard fileURL.path.hasPrefix(rootURL.path + "/") else { return nil }
        guard !clean.split(separator: "/").contains("..") else { return nil }
        guard let data = try? Data(contentsOf: fileURL) else {
            return nil
        }
        var headers: [String: String] = ["Content-Type": contentType(for: fileURL.pathExtension)]
        if path == "/index.html" { headers["Cache-Control"] = "no-cache" }
        return WebResponse(status: 200, headers: headers, body: data)
    }

    private func contentType(for ext: String) -> String {
        switch ext.lowercased() {
        case "html": return "text/html; charset=utf-8"
        case "js": return "application/javascript"
        case "css": return "text/css"
        case "json": return "application/json"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "svg": return "image/svg+xml"
        case "ico": return "image/x-icon"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "ttf": return "font/ttf"
        default: return "application/octet-stream"
        }
    }
}
