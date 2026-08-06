import Foundation

/// 书源级 bridge 注册表（会话内持久，等价 Android BaseSource 的持久 put/get）。
///
/// Android 中 `source.put(key, value)` 落库，跨请求存活（如搜索时 java.put('bookId')，
/// 取目录时 java.get('bookId')）。v1 用会话级内存注册表，按书源 URL 复用同一 bridge。
public enum SourceBridgeRegistry {
    private static var bridges: [String: DefaultJavaSourceBridge] = [:]
    private static let lock = NSLock()

    public static func bridge(for sourceUrl: String, client: HttpClient) -> DefaultJavaSourceBridge {
        lock.lock()
        defer { lock.unlock() }
        if let b = bridges[sourceUrl] {
            b.client = client
            return b
        }
        let b = DefaultJavaSourceBridge(key: sourceUrl, client: client)
        bridges[sourceUrl] = b
        return b
    }

    /// 测试/清理用
    public static func reset() {
        lock.lock()
        bridges.removeAll()
        lock.unlock()
    }
}
