import Foundation
import Network

/// 局域网 Web 服务器（等价 Android NanoHTTPD + WebSocketServer）。
///
/// - HTTP/1.1：静态文件（内置 Vue3 web/ 前端）+ JSON API（走 WebServerRouter）
/// - WebSocket：`/searchBook?key=…` 搜索流式回包；`/bookSourceDebug`、`/rssSourceDebug` 源列表流式回包
public final class LegadoWebServer {
    private var listener: NWListener?
    private let router: WebServerRouter
    private let searchProvider: ((String) -> [SearchBook])?
    private let bookSourceProvider: (() -> [BookSource])?
    private let rssSourceProvider: (() -> [RssSource])?
    private let allowedOrigins: [String]

    public let port: UInt16
    /// 访问令牌：REST API 需 `Authorization: Bearer <token>` 或 `?token=`；WebSocket 需 `?token=`。
    /// 同一个服务器实例启动后不变（测试可注入固定值）。
    public let authToken: String
    public private(set) var isRunning = false
    /// 实际绑定端口（port 传 0 时由系统分配）
    public private(set) var boundPort: UInt16 = 0

    /// 默认允许的浏览器 Origin（WebSocket 握手校验；忽略端口，仅比对 scheme+host）
    public static let defaultAllowedOrigins = ["http://localhost", "http://127.0.0.1"]

    public init(
        port: UInt16 = 8080,
        router: WebServerRouter,
        authToken: String? = nil,
        allowedOrigins: [String] = LegadoWebServer.defaultAllowedOrigins,
        bookSourceProvider: (() -> [BookSource])? = nil,
        rssSourceProvider: (() -> [RssSource])? = nil,
        searchProvider: ((String) -> [SearchBook])? = nil
    ) {
        self.port = port
        self.router = router
        self.authToken = authToken ?? UUID().uuidString
        self.allowedOrigins = allowedOrigins
        self.searchProvider = searchProvider
        self.bookSourceProvider = bookSourceProvider
        self.rssSourceProvider = rssSourceProvider
    }

    // MARK: - 鉴权（可测纯逻辑）

    /// 静态资源路径免令牌（Web 前端壳本身不含敏感数据）。
    /// 判定：根路径 `/index.html`、`/assets/` 前缀、或已知静态扩展名。
    static func isStaticPath(_ path: String) -> Bool {
        let p = path == "/" ? "/index.html" : path
        if p == "/index.html" { return true }
        if p.hasPrefix("/assets/") { return true }
        let ext = (p as NSString).pathExtension.lowercased()
        if ext.isEmpty { return false }
        return ["html", "js", "css", "png", "jpg", "jpeg", "gif", "svg", "ico", "webmanifest", "map"].contains(ext)
    }

    /// 请求是否携带有效令牌（header `Authorization: Bearer` 或 query `token`）。
    func isAuthorized(_ request: WebRequest) -> Bool {
        // parseHTTP 会小写化 header key；外部构造的请求可能保留原大小写，两个都查
        let auth = request.headers["authorization"] ?? request.headers["Authorization"]
        if let auth {
            if auth.hasPrefix("Bearer ") && String(auth.dropFirst(7)) == authToken { return true }
        }
        if let token = request.query["token"], token == authToken { return true }
        return false
    }

    /// WS 握手 Origin 是否允许：无 Origin 头视为不允许（浏览器握手必带 Origin）。
    /// 允许规则 = 允许列表最前匹配（`scheme://host`，忽略端口与路径）。
    func isAllowedOrigin(_ origin: String?) -> Bool {
        guard let origin, let url = URL(string: origin), let host = url.host, let scheme = url.scheme else {
            return false
        }
        let candidate = "\(scheme.lowercased())://\(host.lowercased())"
        return allowedOrigins.contains { $0.lowercased() == candidate }
    }

    public func start() throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw ServerError.invalidPort
        }
        let listener = try NWListener(using: params, on: nwPort)
        listener.newConnectionHandler = { [weak self] conn in
            self?.handleConnection(conn)
        }
        listener.stateUpdateHandler = { [weak self] state in
            if case .ready = state {
                if let p = listener.port?.rawValue {
                    self?.boundPort = p
                }
                print("[Legado Web] 服务器已启动，端口 \(listener.port?.rawValue ?? 0)")
            }
        }
        listener.start(queue: .global())
        self.listener = listener
        isRunning = true
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
    }

    public enum ServerError: Error {
        case invalidPort
    }

    // MARK: - 连接处理

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: .global())
        readRequest(conn, buffer: Data()) { [weak self] request in
            guard let self else { return }
            if isWebSocketPath(request.path), request.method == "GET", isWebSocketUpgrade(request) {
                // WS 握手同样要求令牌 + Origin 白名单（浏览器无法为 WS 设 header，令牌走 query）
                guard self.isAuthorized(request) else {
                    self.sendResponse(WebResponse(status: 401, body: Data("Unauthorized".utf8)), to: conn)
                    return
                }
                guard self.isAllowedOrigin(request.headers["origin"]) else {
                    self.sendResponse(WebResponse(status: 403, body: Data("Forbidden Origin".utf8)), to: conn)
                    return
                }
                self.handleWebSocket(conn, request)
            } else if Self.isStaticPath(request.path) {
                let response = self.router.handle(request)
                self.sendResponse(response, to: conn)
            } else {
                // API：非静态路径一律要求令牌
                guard self.isAuthorized(request) else {
                    self.sendResponse(WebResponse(status: 401, body: Data("Unauthorized".utf8)), to: conn)
                    return
                }
                let response = self.router.handle(request)
                self.sendResponse(response, to: conn)
            }
        }
    }

    private func isWebSocketPath(_ path: String) -> Bool {
        path.hasPrefix("/searchBook") || path == "/bookSourceDebug" || path == "/rssSourceDebug"
    }

    // MARK: - HTTP 读取

    /// 请求头上限（超过即拒绝，避免慢速大包占用内存）。
    public static let maxHeaderBytes = 64 * 1024
    /// 请求体上限（超过即拒绝）。
    public static let maxBodyBytes = 4 * 1024 * 1024

    /// HTTP 请求解析结果：区分「数据未收全」与「请求非法」，非法请求不再无限等待。
    public enum HTTPRequestParseResult: CustomStringConvertible {
        case request(WebRequest)
        case needMoreData
        case invalid(String)

        public var description: String {
            switch self {
            case .request(let r): return "request(\(r.method) \(r.path))"
            case .needMoreData: return "needMoreData"
            case .invalid(let reason): return "invalid(\(reason))"
            }
        }
    }

    private func readRequest(_ conn: NWConnection, buffer: Data, completion: @escaping (WebRequest) -> Void) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, _ in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            if buf.count > Self.maxHeaderBytes + Self.maxBodyBytes {
                self.sendResponse(WebResponse(status: 413, body: Data("Payload Too Large".utf8)), to: conn)
                return
            }
            switch self.parseHTTPRequest(buf) {
            case .request(let request):
                completion(request)
            case .invalid(let reason):
                self.sendResponse(WebResponse(status: 400, body: Data("Bad Request: \(reason)".utf8)), to: conn)
            case .needMoreData:
                if !isComplete {
                    self.readRequest(conn, buffer: buf, completion: completion)
                } else {
                    self.sendResponse(WebResponse(status: 400, body: Data("Bad Request".utf8)), to: conn)
                }
            }
        }
    }

    /// 解析 HTTP/1.0、HTTP/1.1 的 origin-form 请求（含 Content-Length body）。
    /// 约束：header ≤ 64KB、body ≤ 4MB；负数/非数字/超出上限的 Content-Length 一律判为非法请求。
    func parseHTTPRequest(_ data: Data) -> HTTPRequestParseResult {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else {
            return data.count > Self.maxHeaderBytes ? .invalid("header too large") : .needMoreData
        }
        let headerLength = data.distance(from: data.startIndex, to: headerEnd.lowerBound)
        guard headerLength <= Self.maxHeaderBytes else { return .invalid("header too large") }
        let headerData = data[data.startIndex..<headerEnd.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            return .invalid("header is not UTF-8")
        }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first, !requestLine.isEmpty else {
            return .invalid("empty request line")
        }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return .invalid("malformed request line") }
        let method = String(parts[0])
        guard method.range(of: #"\A[!#$%&'*+\-.^_`|~0-9A-Za-z]+\z"#,
                           options: .regularExpression) != nil else {
            return .invalid("invalid method")
        }
        guard parts[2] == "HTTP/1.0" || parts[2] == "HTTP/1.1" else {
            return .invalid("invalid HTTP version")
        }
        let target = String(parts[1])
        // origin-form 必须以 / 开始；只接受 URI 字符与完整百分号转义，不含 fragment。
        guard target.range(of: #"\A/(?:[A-Za-z0-9._~!$&'()*+,;=:@/?-]|%[0-9A-Fa-f]{2})*\z"#,
                           options: .regularExpression) != nil else {
            return .invalid("invalid request target")
        }
        // path + query
        let targetParts = target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let path = String(targetParts[0])
        var query: [String: String] = [:]
        if targetParts.count > 1 {
            for pair in String(targetParts[1]).components(separatedBy: "&") where !pair.isEmpty {
                let kv = pair.split(separator: "=", maxSplits: 1)
                guard let first = kv.first else { continue }
                let k = String(first).removingPercentEncoding ?? String(first)
                let v = kv.count > 1 ? (String(kv[1]).removingPercentEncoding ?? String(kv[1])) : ""
                query[k] = v
            }
        }
        // headers
        var headers: [String: String] = [:]
        var contentLength = 0
        for line in lines.dropFirst() {
            let kv = line.split(separator: ":", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let key = String(kv[0]).trimmingCharacters(in: .whitespaces).lowercased()
            let value = String(kv[1]).trimmingCharacters(in: .whitespaces)
            headers[key] = value
            if key == "content-length" {
                guard let n = Int(value), n >= 0, n <= Self.maxBodyBytes else {
                    return .invalid("invalid content-length")
                }
                contentLength = n
            }
        }
        // body
        let bodyStart = headerEnd.upperBound
        let available = data.distance(from: bodyStart, to: data.endIndex)
        guard available >= contentLength else { return .needMoreData }
        let bodyEnd = data.index(bodyStart, offsetBy: contentLength)
        let body = data.subdata(in: bodyStart..<bodyEnd)
        return .request(WebRequest(method: method, path: path, query: query, headers: headers, body: body))
    }

    /// 兼容入口：仅返回可解析的完整请求（非法/未收全 → nil）。
    func parseHTTP(_ data: Data) -> WebRequest? {
        if case .request(let request) = parseHTTPRequest(data) { return request }
        return nil
    }

    // MARK: - 响应

    private func sendResponse(_ response: WebResponse, to conn: NWConnection) {
        var header = "HTTP/1.1 \(response.status) \(statusText(response.status))\r\n"
        for (k, v) in response.headers {
            header += "\(k): \(v)\r\n"
        }
        header += "Content-Length: \(response.body.count)\r\n"
        header += "Connection: close\r\n\r\n"
        var out = Data(header.utf8)
        out.append(response.body)
        conn.send(content: out, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func statusText(_ code: Int) -> String {
        switch code {
        case 200: return "OK"
        case 201: return "Created"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 413: return "Payload Too Large"
        default: return "OK"
        }
    }

    // MARK: - WebSocket

    private func isWebSocketUpgrade(_ request: WebRequest) -> Bool {
        (request.headers["upgrade"] ?? "").lowercased() == "websocket"
    }

    private func handleWebSocket(_ conn: NWConnection, _ request: WebRequest) {
        guard let clientKey = request.headers["sec-websocket-key"] else {
            sendResponse(.notFound(), to: conn)
            return
        }
        let accept = WebSocketFrame.acceptKey(for: clientKey)
        let header = "HTTP/1.1 101 Switching Protocols\r\n" +
            "Upgrade: websocket\r\nConnection: Upgrade\r\n" +
            "Sec-WebSocket-Accept: \(accept)\r\n\r\n"
        conn.send(content: Data(header.utf8), completion: .contentProcessed { [weak self] _ in
            switch request.path {
            case "/rssSourceDebug":
                self?.runRssSourceDebug(conn)
            case "/bookSourceDebug":
                self?.runBookSourceDebug(conn)
            default:
                self?.runSearch(conn, key: request.query["key"] ?? "")
            }
        })
    }

    private func runBookSourceDebug(_ conn: NWConnection) {
        let items = bookSourceProvider?() ?? []
        for s in items {
            let dict: [String: Any] = [
                "bookSourceUrl": s.bookSourceUrl,
                "bookSourceName": s.bookSourceName,
                "bookSourceGroup": s.bookSourceGroup ?? "",
                "enabled": s.enabled,
                "enabledExplore": s.enabledExplore,
                "lastUpdateTime": s.lastUpdateTime,
                "respondTime": s.respondTime,
            ]
            if let data = try? JSONSerialization.data(withJSONObject: dict) {
                conn.send(content: WebSocketFrame(opcode: 1, payload: data).encode(),
                          completion: .contentProcessed { _ in })
            }
        }
        conn.send(content: WebSocketFrame(opcode: 8, payload: Data()).encode(), completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func runRssSourceDebug(_ conn: NWConnection) {
        let items = rssSourceProvider?() ?? []
        for s in items {
            let dict: [String: Any] = [
                "sourceUrl": s.sourceUrl,
                "sourceName": s.sourceName,
                "sourceGroup": s.sourceGroup ?? "",
            ]
            if let data = try? JSONSerialization.data(withJSONObject: dict) {
                conn.send(content: WebSocketFrame(opcode: 1, payload: data).encode(),
                          completion: .contentProcessed { _ in })
            }
        }
        conn.send(content: WebSocketFrame(opcode: 8, payload: Data()).encode(), completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func runSearch(_ conn: NWConnection, key: String) {
        guard let searchProvider else {
            conn.cancel()
            return
        }
        let books = searchProvider(key)
        for book in books {
            let dict: [String: Any] = [
                "name": book.name,
                "author": book.author,
                "bookUrl": book.bookUrl,
                "coverUrl": book.coverUrl ?? "",
                "intro": book.intro ?? "",
                "latestChapterTitle": book.latestChapterTitle ?? "",
                "wordCount": book.wordCount ?? "",
                "origin": book.origin,
                "originName": book.originName,
            ]
            if let data = try? JSONSerialization.data(withJSONObject: dict) {
                conn.send(content: WebSocketFrame(opcode: 1, payload: data).encode(),
                          completion: .contentProcessed { _ in })
            }
        }
        // 结束帧 + 关闭
        conn.send(content: WebSocketFrame(opcode: 8, payload: Data()).encode(), completion: .contentProcessed { _ in
            conn.cancel()
        })
    }
}
