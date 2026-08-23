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

    public let port: UInt16
    public private(set) var isRunning = false
    /// 实际绑定端口（port 传 0 时由系统分配）
    public private(set) var boundPort: UInt16 = 0

    public init(
        port: UInt16 = 8080,
        router: WebServerRouter,
        bookSourceProvider: (() -> [BookSource])? = nil,
        rssSourceProvider: (() -> [RssSource])? = nil,
        searchProvider: ((String) -> [SearchBook])? = nil
    ) {
        self.port = port
        self.router = router
        self.searchProvider = searchProvider
        self.bookSourceProvider = bookSourceProvider
        self.rssSourceProvider = rssSourceProvider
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
            if request.method == "GET", request.path.hasPrefix("/searchBook"), isWebSocketUpgrade(request) {
                self.handleWebSocket(conn, request)
            } else {
                let response = self.router.handle(request)
                self.sendResponse(response, to: conn)
            }
        }
    }

    // MARK: - HTTP 读取

    private func readRequest(_ conn: NWConnection, buffer: Data, completion: @escaping (WebRequest) -> Void) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, _ in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            if let request = self.parseHTTP(buf) {
                completion(request)
            } else if !isComplete {
                self.readRequest(conn, buffer: buf, completion: completion)
            }
        }
    }

    /// 解析 HTTP/1.1 请求（含 Content-Length body）
    func parseHTTP(_ data: Data) -> WebRequest? {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let headerData = data[data.startIndex..<headerEnd.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else { return nil }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let method = String(parts[0])
        let target = String(parts[1])
        // path + query
        let targetParts = target.split(separator: "?", maxSplits: 1)
        let path = String(targetParts[0])
        var query: [String: String] = [:]
        if targetParts.count > 1 {
            for pair in String(targetParts[1]).components(separatedBy: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                let k = String(kv[0]).removingPercentEncoding ?? String(kv[0])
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
            if key == "content-length" { contentLength = Int(value) ?? 0 }
        }
        // body
        let bodyStart = headerEnd.upperBound
        guard data.count >= bodyStart + contentLength else { return nil }
        let body = Data(data[data.startIndex.advanced(by: bodyStart - data.startIndex)..<data.startIndex.advanced(by: bodyStart - data.startIndex + contentLength)])
        return WebRequest(method: method, path: path, query: query, headers: headers, body: body)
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
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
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
