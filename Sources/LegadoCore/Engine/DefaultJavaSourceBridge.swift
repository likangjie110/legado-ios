import Foundation
import CryptoKit

/// 书源 `java`/`source` 桥的默认实现（v1 核心子集）。
/// - `put`/`get`：内存持久数据（后续接 UserDefaults/数据库）
/// - `ajax`：URLSession + 信号量同步（等价 Android runBlocking 同步桥）
/// - 编码：base64 / MD5（CryptoKit）
public final class DefaultJavaSourceBridge: JavaSourceBridge {
    public let key: String
    private var storage: [String: String] = [:]
    private let lock = NSLock()

    /// 日志回调（默认打印）
    public var onLog: ((String) -> Void)?
    /// Toast 回调
    public var onToast: ((String) -> Void)?

    public init(key: String = "default-source") {
        self.key = key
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
        guard let u = URL(string: url) else { return "" }
        let semaphore = DispatchSemaphore(value: 0)
        var result = ""
        var task: URLSessionDataTask?
        task = URLSession.shared.dataTask(with: u) { data, _, _ in
            if let data {
                result = String(data: data, encoding: .utf8) ?? ""
            }
            semaphore.signal()
        }
        task?.resume()
        _ = semaphore.wait(timeout: .now() + 30)
        return result
    }

    public func log(_ message: String) {
        onLog?(message) ?? print("[Legado JS] \(message)")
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
}
