import CryptoKit
import Foundation

/// 书源 `java`/`source` 桥的默认实现（v1 核心子集）。
/// - `put`/`get`：内存持久数据（后续接 UserDefaults/数据库）
/// - `ajax`/`connect`：URLSession + 信号量同步（等价 Android runBlocking 同步桥）
/// - 编码：base64 / MD5（CryptoKit）
public final class DefaultJavaSourceBridge: JavaSourceBridge {
    public let key: String
    private var storage: [String: String] = [:]
    private let lock = NSLock()
    /// 网络客户端（可按调用方会话更新，如测试注入 mock）
    public var client: HttpClient

    /// 日志回调（未设置时写入 Core 的结构化系统日志）
    public var onLog: ((String) -> Void)?
    /// Toast 回调
    public var onToast: ((String) -> Void)?

    /// 书源级默认请求头（source.header）：`java.ajax` 直接使用，`java.connect` 中显式 headers 优先。
    public var defaultHeaders: [String: String] {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storageHeaders
        }
        set {
            lock.lock()
            storageHeaders = newValue
            lock.unlock()
        }
    }
    private var storageHeaders: [String: String] = [:]

    /// 当前求值预算截止时间（由引擎在每次求值前设置；nil 表示无引擎预算）
    private var evaluationDeadline: Date?

    public func beginEvaluation(deadline: Date) {
        lock.lock()
        evaluationDeadline = deadline
        lock.unlock()
    }

    public func endEvaluation() {
        lock.lock()
        evaluationDeadline = nil
        lock.unlock()
    }

    /// 同步网络等待预算：默认 30s，但不得超过引擎求值预算（统一超时口径）
    private func waitBudget(defaultTimeout: TimeInterval = 30) -> TimeInterval {
        if let scope = ScriptExecutionScope.current {
            return min(defaultTimeout, scope.remaining)
        }
        lock.lock()
        let deadline = evaluationDeadline
        lock.unlock()
        guard let deadline else { return defaultTimeout }
        return min(defaultTimeout, max(deadline.timeIntervalSinceNow, 0))
    }

    public init(key: String = "default-source", client: HttpClient = HttpClient()) {
        self.key = key
        self.client = client
    }

    // MARK: - JavaSourceBridge

    public func put(_ key: String, _ value: String) -> String {
        lock.lock()
        storage[key] = value
        lock.unlock()
        return value
    }

    public func get(_ key: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        return storage[key] ?? ""
    }

    public func ajax(_ url: String) -> String {
        request(url, headers: defaultHeaders).body
    }

    public func connect(_ url: String, _ headers: String?) -> StrResponse {
        var headerMap = defaultHeaders
        for (k, v) in parseHeaders(headers) { headerMap[k] = v }  // 显式 headers 覆盖书源默认
        return request(url, headers: headerMap)
    }

    /// 响应交接与等待超时互斥；超时后取消 Task，禁止后台响应写入已返回的局部变量。
    private func request(_ url: String, headers: [String: String]) -> StrResponse {
        let scope = ScriptExecutionScope.current
        let budget = waitBudget()
        let failure = StrResponse(url: url, body: "", code: -7)
        guard budget > 0, scope?.isActive != false else { return failure }
        let waitDeadline = min(scope?.deadline ?? .distantFuture, .now() + budget)
        let semaphore = DispatchSemaphore(value: 0)
        let result = ResponseResult()
        let client = self.client
        let task = Task {
            defer { semaphore.signal() }
            guard !Task.isCancelled, scope?.isActive != false else { return }
            do {
                let response = try await client.request(url: url, headers: headers, timeout: budget)
                guard !Task.isCancelled, scope?.isActive != false else { return }
                result.store(response)
            } catch {
                // 统一返回 failure；取消和迟到响应不再触及结果。
            }
        }
        defer { task.cancel() }
        guard semaphore.wait(timeout: waitDeadline) == .success, scope?.isActive != false else { return failure }
        return result.value ?? failure
    }

    private final class ResponseResult {
        private let lock = NSLock()
        private var response: StrResponse?
        func store(_ value: StrResponse) {
            lock.lock()
            response = value
            lock.unlock()
        }
        var value: StrResponse? {
            lock.lock()
            defer { lock.unlock() }
            return response
        }
    }

    public func fetchScript(_ path: String) -> String {
        if path.hasPrefix("http://") || path.hasPrefix("https://") {
            return ajax(path)
        }
        // 本地脚本：按资源路径尝试
        if let url = Bundle.module.url(forResource: path, withExtension: nil),
            let text = try? String(contentsOf: url, encoding: .utf8)
        {
            return text
        }
        return ""
    }

    public func log(_ message: String) {
        if let onLog {
            onLog(message)
        } else {
            CoreLogger.source.debug("\(message, privacy: .private)")
        }
    }

    public func toast(_ message: String) {
        onToast?(message)
    }

    public func base64Encode(_ str: String) -> String {
        Data(str.utf8).base64EncodedString()
    }

    public func base64Decode(_ str: String) -> String {
        guard let data = Data(base64Encoded: str) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    public func md5Encode(_ str: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(str.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public func randomUUID() -> String {
        UUID().uuidString
    }

    public func getCookie(_ tag: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storage["cookie_\(tag)"] ?? ""
    }

    /// 供 JS 设置 cookie（等价 Android CookieStore 行为）
    public func setCookie(_ tag: String, _ value: String) {
        lock.lock()
        storage["cookie_\(tag)"] = value
        lock.unlock()
    }

    public func getLoginInfo() -> String {
        lock.lock()
        defer { lock.unlock() }
        return storage["loginInfo"] ?? ""
    }

    public func putLoginInfo(_ info: String) {
        lock.lock()
        storage["loginInfo"] = info
        lock.unlock()
    }

    public func getLoginHeader() -> String {
        lock.lock()
        defer { lock.unlock() }
        return storage["loginHeader"] ?? ""
    }

    public func putLoginHeader(_ header: String) {
        lock.lock()
        storage["loginHeader"] = header
        lock.unlock()
    }

    // MARK: - 私有

    /// headers JSON 字符串 → [String: String]
    private func parseHeaders(_ headers: String?) -> [String: String] {
        guard let headers, !headers.isEmpty,
            let data = headers.data(using: .utf8),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return [:]
        }
        var result: [String: String] = [:]
        for (k, v) in obj {
            result[k] = "\(v)"
        }
        return result
    }
}
