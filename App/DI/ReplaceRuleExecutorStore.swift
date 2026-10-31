import Foundation
import LegadoCore

/// 按书源缓存替换规则 JS 执行器，并隔离超时重建状态。
///
/// `AppContainer` 只负责把它接到 `ContentProcessor` 的超时回调；缓存锁、书源 key
/// 和重建上限都留在这个 Module 内，避免依赖容器承载执行器生命周期的实现细节。
final class ReplaceRuleExecutorStore {
    private let client: HttpClient
    private let lock = NSLock()
    private var executors: [String: any JSScriptExecutor] = [:]
    private var discardCount: [String: Int] = [:]
    private static let maxRebuilds = 3

    init(client: HttpClient) {
        self.client = client
    }

    func executor(sourceKey: String) -> (any JSScriptExecutor)? {
        let key = sourceKey.isEmpty ? "replace-rule" : sourceKey
        lock.lock()
        defer { lock.unlock() }
        guard (discardCount[key] ?? 0) < Self.maxRebuilds else { return nil }
        if let cached = executors[key] { return cached }
        let bridge = DefaultJavaSourceBridge(key: key, client: client)
        let engine = LegadoScriptEngine(bridge: bridge)
        executors[key] = engine
        return engine
    }

    func discardExecutor(objectID: ObjectIdentifier) {
        lock.lock()
        defer { lock.unlock() }
        guard let key = executors.first(where: { ObjectIdentifier($0.value) == objectID })?.key else { return }
        executors.removeValue(forKey: key)
        discardCount[key, default: 0] += 1
    }
}
