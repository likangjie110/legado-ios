import Foundation

/// 在创建执行槽位前准入；超时只撤销作用域，执行真正退出时才归还配额。
/// 局部预算供隔离运行使用，bridge 身份及 source key 的互斥仍跨预算共享。
final class ScriptExecutionBudget {
    static let shared = ScriptExecutionBudget(maxInFlight: 4)
    let maxInFlight: Int

    private static let condition = NSCondition()
    private static var bridges: Set<ObjectIdentifier> = []
    private static var sources: Set<String> = []
    private var inFlight = 0

    init(maxInFlight: Int) {
        precondition(maxInFlight > 0)
        self.maxInFlight = maxInFlight
    }

    func acquire(bridge: any JavaSourceBridge, sourceKey: String?, until deadline: DispatchTime) -> Lease? {
        let identity = ObjectIdentifier(bridge)
        Self.condition.lock()
        defer { Self.condition.unlock() }
        while DispatchTime.now() < deadline {
            if inFlight < maxInFlight && !Self.bridges.contains(identity)
                && !(sourceKey.map { Self.sources.contains($0) } ?? false) {
                inFlight += 1
                Self.bridges.insert(identity)
                if let sourceKey { Self.sources.insert(sourceKey) }
                return Lease(budget: self, bridge: identity, source: sourceKey)
            }
            let now = DispatchTime.now()
            guard now < deadline else { return nil }
            let remaining = Double(deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1_000_000_000
            _ = Self.condition.wait(until: Date(timeIntervalSinceNow: min(remaining, 0.05)))
        }
        return nil
    }

    private func release(_ lease: Lease) {
        Self.condition.lock()
        defer { Self.condition.unlock() }
        guard !lease.released else { return }
        lease.released = true
        inFlight -= 1
        Self.bridges.remove(lease.bridge)
        if let source = lease.source { Self.sources.remove(source) }
        Self.condition.broadcast()
    }

    final class Lease {
        private let budget: ScriptExecutionBudget
        fileprivate let bridge: ObjectIdentifier
        fileprivate let source: String?
        fileprivate var released = false // 由 condition 保护

        fileprivate init(budget: ScriptExecutionBudget, bridge: ObjectIdentifier, source: String?) {
            self.budget = budget
            self.bridge = bridge
            self.source = source
        }

        func finish() { budget.release(self) }
        deinit { finish() }
    }
}

/// 每次求值独立的截止时间和撤销标记；不持锁执行任意原生桥方法，保证看门狗有界。
final class ScriptExecutionScope {
    let deadline: DispatchTime
    private let lock = NSLock()
    private var revoked = false
    private var started = false
    private static let threadKey = "io.legado.script-execution-scope"

    init(deadline: DispatchTime) { self.deadline = deadline }

    var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return !revoked && DispatchTime.now() < deadline
    }

    var remaining: TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        let now = DispatchTime.now()
        guard !revoked, now < deadline else { return 0 }
        return Double(deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1_000_000_000
    }

    func start() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !revoked, DispatchTime.now() < deadline else { return false }
        started = true
        return true
    }

    var hasStarted: Bool {
        lock.lock()
        defer { lock.unlock() }
        return started
    }

    func revoke() {
        lock.lock()
        revoked = true
        lock.unlock()
    }

    static var current: ScriptExecutionScope? {
        Thread.current.threadDictionary[threadKey] as? ScriptExecutionScope
    }

    func withCurrent<T>(_ body: () -> T) -> T {
        let previous = Thread.current.threadDictionary[Self.threadKey]
        Thread.current.threadDictionary[Self.threadKey] = self
        defer { Thread.current.threadDictionary[Self.threadKey] = previous }
        return body()
    }
}

/// 桥闭包只持有槽位的作用域入口；已弃用槽位永远不会获得新求值的权限。
final class ScriptExecutionAccess {
    var scope: ScriptExecutionScope? // 仅在对应槽位的串行队列读写

    var isActive: Bool { scope?.isActive == true }

    func call<T>(or fallback: T, _ body: () -> T) -> T {
        guard isActive else { return fallback }
        return body()
    }
}
