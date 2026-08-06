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
        public var saveBookSource: ((String) -> Bool)?
        public var getReadConfig: (() -> [String: Any])?
        public var saveBookProgress: (([String: String]) -> Bool)?
        public var getChapterList: ((String) -> [Any])?
        public var getBookContent: (([String: String]) -> String)?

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
        case ("POST", "/saveBookSource"):
            let body = String(data: request.body, encoding: .utf8) ?? ""
            return WebResponse.json(["success": api.saveBookSource?(body) ?? false])
        case ("GET", "/getReadConfig"):
            return WebResponse.json(api.getReadConfig?() ?? [:])
        case ("POST", "/saveBookProgress"):
            let body = String(data: request.body, encoding: .utf8) ?? ""
            var dict: [String: String] = [:]
            if let data = body.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                for (k, v) in obj { dict[k] = "\(v)" }
            }
            return WebResponse.json(["success": api.saveBookProgress?(dict) ?? false])
        case ("GET", "/getChapterList"):
            let bookUrl = request.query["bookUrl"] ?? request.query["url"] ?? ""
            return WebResponse.json(api.getChapterList?(bookUrl) ?? [])
        case ("GET", "/getBookContent"):
            let bookUrl = request.query["bookUrl"] ?? ""
            let chapterIndex = request.query["chapterIndex"] ?? "0"
            return WebResponse.text(api.getBookContent?(["bookUrl": bookUrl, "chapterIndex": chapterIndex]) ?? "")
        default:
            return WebResponse.notFound()
        }
    }

    // MARK: - 静态文件

    private func serveStatic(_ path: String) -> WebResponse? {
        guard let root = staticRoot else { return nil }
        // 防目录穿越
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let fileURL = root.appendingPathComponent(clean)
        guard fileURL.path.hasPrefix(root.path) else { return nil }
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
