import Foundation
import CryptoKit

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

    /// 日志回调（默认打印）
    public var onLog: ((String) -> Void)?
    /// Toast 回调
    public var onToast: ((String) -> Void)?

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
        let semaphore = DispatchSemaphore(value: 0)
        var result = ""
        Task {
            do {
                let res = try await client.request(url: url)
                result = res.body
            } catch {
                result = ""
            }
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 30)
        return result
    }

    public func connect(_ url: String, _ headers: String?) -> StrResponse {
        let headerMap = parseHeaders(headers)
        let semaphore = DispatchSemaphore(value: 0)
        var result = StrResponse(url: url, body: "", code: 0)
        Task {
            do {
                result = try await client.request(url: url, headers: headerMap)
            } catch {
                result = StrResponse(url: url, body: "", code: -7)
            }
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 30)
        return result
    }

    public func fetchScript(_ path: String) -> String {
        if path.hasPrefix("http://") || path.hasPrefix("https://") {
            return ajax(path)
        }
        // 本地脚本：按资源路径尝试
        if let url = Bundle.module.url(forResource: path, withExtension: nil),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            return text
        }
        return ""
    }

    public func log(_ message: String) {
        if let onLog {
            onLog(message)
        } else {
            print("[Legado JS] \(message)")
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
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        var result: [String: String] = [:]
        for (k, v) in obj {
            result[k] = "\(v)"
        }
        return result
    }
}
