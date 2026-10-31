import Foundation
import JavaScriptCore

/// 书源 JS 执行引擎（JavaScriptCore 实现，等价 Android RhinoScriptEngine）。
///
/// - 每引擎独立 VM；槽位在获得执行配额后惰性创建。
/// - 默认共享有限在途预算；同 bridge/真实 source key 的执行串行，超时后仍占用至真正退出。
/// - `timeout`（默认 5s）与外层 deadline 取较早者；超时撤销桥权限、弃用槽位并返回 nil。
/// - `maxRebuilds`（默认 3）仍限制单引擎超时次数；不使用私有 JavaScriptCore 中断接口。
/// - JavaScriptCore 内的旧脚本可能继续运行，但不能再发起 java/source 原生调用。
/// - **importScript 白名单**：仅 `http`/`https` 远程脚本与 Bundle 本地资源；远程响应
///   超过 1MB 拒绝；`file:`/`data:`/`ftp:` 等 scheme 直接拒绝（防本地文件读取/任意拉码）。
/// - 同步求值语义不变。
public final class LegadoScriptEngine: JSScriptExecutor {
    /// 单次求值等待上限（秒）；超时即弃用该槽位。
    public let timeout: TimeInterval
    /// 允许的超时重建次数上限；达到后本引擎拒绝后续求值（避免无限泄漏 VM/线程）。
    public let maxRebuilds: Int
    /// importScript 响应最大字节数。
    public static let maxImportScriptBytes = 1_048_576

    private let bridge: any JavaSourceBridge
    private let sourceKey: String?
    private let executionBudget: ScriptExecutionBudget
    private let lock = NSLock()
    private var slot: Slot?
    /// 已因超时重建的次数（受 `lock` 保护）
    private var rebuildCount = 0

    /// 执行槽位：串行队列 + 独立虚拟机/上下文（毒化后整体替换）。
    private final class Slot {
        let queue: DispatchQueue
        var context: JSContext?  // 仅在 queue 上构造和访问
        let access = ScriptExecutionAccess()
        var evaluation: ScriptExecutionScope?  // 由引擎 lock 保护，区分复用同一槽位的求值

        init() {
            queue = DispatchQueue(label: "legado.js.\(UUID().uuidString)")
        }
    }

    public convenience init(bridge: any JavaSourceBridge, timeout: TimeInterval = 5.0, maxRebuilds: Int = 3) {
        self.init(bridge: bridge, timeout: timeout, maxRebuilds: maxRebuilds, executionBudget: .shared)
    }

    init(
        bridge: any JavaSourceBridge, timeout: TimeInterval = 5.0, maxRebuilds: Int = 3,
        executionBudget: ScriptExecutionBudget
    ) {
        self.bridge = bridge
        let key = bridge.key
        // 未指定书源的独立默认桥仍互相隔离；同一桥始终按对象身份互斥。
        self.sourceKey = key.isEmpty || key == "default-source" ? nil : key
        self.executionBudget = executionBudget
        self.timeout = timeout
        self.maxRebuilds = maxRebuilds
    }

    // MARK: - JSScriptExecutor

    public func evaluate(_ script: String, bindings: [String: Any]) -> Any? {
        evaluate(script, bindings: bindings, deadline: .distantFuture)
    }

    public func evaluate(_ script: String, bindings: [String: Any], deadline outerDeadline: DispatchTime) -> Any? {
        let now = DispatchTime.now()
        guard timeout.isFinite, timeout > 0, now < outerDeadline else { return nil }
        // 避免 DispatchTime + Double 将极大 timeout 转为纳秒时溢出；无法表示的远期时间饱和。
        let nanoseconds = timeout * 1_000_000_000
        let ownDeadline: DispatchTime
        if nanoseconds.isFinite, nanoseconds < Double(UInt64.max) {
            let sum = now.uptimeNanoseconds.addingReportingOverflow(UInt64(nanoseconds))
            ownDeadline = sum.overflow ? .distantFuture : DispatchTime(uptimeNanoseconds: sum.partialValue)
        } else {
            ownDeadline = .distantFuture
        }
        let deadline = min(outerDeadline, ownDeadline)
        guard now < deadline else { return nil }
        let remaining = Double(deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1_000_000_000
        let bridgeDeadline = Date().addingTimeInterval(remaining)
        lock.lock()
        if rebuildCount >= maxRebuilds {
            lock.unlock()
            CoreLogger.script.warning("拒绝求值：引擎已累计超时 \(self.rebuildCount) 次（上限 \(self.maxRebuilds)），不再重建")
            return nil
        }
        lock.unlock()

        guard let lease = executionBudget.acquire(bridge: bridge, sourceKey: sourceKey, until: deadline) else {
            CoreLogger.script.warning("拒绝求值：执行配额或书源隔离等待已达截止时间")
            return nil
        }
        let scope = ScriptExecutionScope(deadline: deadline)
        lock.lock()
        guard rebuildCount < maxRebuilds, DispatchTime.now() < deadline else {
            lock.unlock()
            lease.finish()
            return nil
        }
        let slot = self.slot ?? Slot()
        slot.evaluation = scope
        self.slot = slot
        lock.unlock()

        let semaphore = DispatchSemaphore(value: 0)
        let result = EvaluationResult()
        slot.queue.async { [weak self, bridge] in
            defer {
                // 在唤醒下一位准入者之前弃用过期槽位，覆盖工作线程先于看门狗收尾的竞态。
                if !scope.isActive { self?.retire(slot, scope: scope) }
                scope.revoke()
                lease.finish()
                semaphore.signal()
            }
            guard scope.start() else { return }
            scope.withCurrent {
                slot.access.scope = scope
                defer { slot.access.scope = nil }
                bridge.beginEvaluation(deadline: bridgeDeadline)
                defer { bridge.endEvaluation() }
                result.store(Self.evaluateIn(slot: slot, bridge: bridge, script: script, bindings: bindings))
            }
        }
        if semaphore.wait(timeout: deadline) == .timedOut {
            scope.revoke()
            let rebuilds = retire(slot, scope: scope)
            CoreLogger.script.warning("超时弃用：求值已达截止时间，桥权限已撤销（\(rebuilds)/\(self.maxRebuilds)）")
            return nil
        }
        guard DispatchTime.now() < deadline else { return nil }
        return result.value
    }

    @discardableResult
    private func retire(_ slot: Slot, scope: ScriptExecutionScope) -> Int {
        lock.lock()
        defer { lock.unlock() }
        if self.slot === slot, slot.evaluation === scope {
            self.slot = nil  // replacement 仅在下一次实际准入后创建
            if scope.hasStarted { rebuildCount += 1 }
        }
        return rebuildCount
    }

    // MARK: - 槽位内求值（仅在 slot.queue 上执行）

    private static func evaluateIn(
        slot: Slot, bridge: any JavaSourceBridge,
        script: String, bindings: [String: Any]
    ) -> Any? {
        guard slot.access.isActive else { return nil }
        if slot.context == nil {
            guard let vm = JSVirtualMachine(), let context = JSContext(virtualMachine: vm) else {
                return nil
            }
            context.exceptionHandler = { _, exception in
                CoreLogger.script.error("异常: \(exception?.toString() ?? "unknown", privacy: .private)")
            }
            slot.context = context
            injectJavaObject(into: context, bridge: bridge, access: slot.access)
        }
        guard let context = slot.context, slot.access.isActive else { return nil }
        for (key, value) in bindings where key != "java" && key != "source" {
            guard slot.access.isActive else { return nil }
            context.setObject(toJSObject(value), forKeyedSubscript: key as NSString)
        }
        guard slot.access.isActive, let value = context.evaluateScript(script), slot.access.isActive else { return nil }
        return toSwiftValue(value)
    }

    /// 用例内部隔离校验：当前槽位是否已被毒化替换（新槽位与旧不同）。
    var slotGeneration: ObjectIdentifier? {
        lock.lock()
        defer { lock.unlock() }
        return slot.map(ObjectIdentifier.init)
    }

    private final class EvaluationResult {
        private let lock = NSLock()
        private var stored: Any?
        func store(_ value: Any?) {
            lock.lock()
            stored = value
            lock.unlock()
        }
        var value: Any? {
            lock.lock()
            defer { lock.unlock() }
            return stored
        }
    }

    // MARK: - importScript 白名单（可测纯函数）

    /// importScript 路径白名单：http/https 远程、或（无 scheme 的）Bundle 本地资源。
    /// `file:`/`data:`/`ftp:`/`javascript:` 一律拒绝。
    static func isAllowedImportScriptPath(_ path: String) -> Bool {
        guard let url = URL(string: path), let scheme = url.scheme?.lowercased() else {
            // 无 scheme：视为 Bundle 本地资源路径（fetchScript 走 Bundle.module）
            return true
        }
        return scheme == "http" || scheme == "https"
    }

    // MARK: - java 桥注入

    private static func injectJavaObject(
        into context: JSContext, bridge: any JavaSourceBridge,
        access: ScriptExecutionAccess
    ) {
        guard let java = JSValue(newObjectIn: context) else { return }

        java.setObject(
            { (url: String) -> String in access.call(or: "") { bridge.ajax(url) } } as @convention(block) (String) -> String,
            forKeyedSubscript: "ajax" as NSString)
        java.setObject(
            { (key: String, value: String) -> String in access.call(or: "") { bridge.put(key, value) } }
                as @convention(block) (String, String) -> String,
            forKeyedSubscript: "put" as NSString)
        java.setObject(
            { (key: String) -> String in access.call(or: "") { bridge.get(key) } } as @convention(block) (String) -> String,
            forKeyedSubscript: "get" as NSString)
        java.setObject(
            { (str: String) -> String in access.call(or: "") { bridge.base64Encode(str) } } as @convention(block) (String) -> String,
            forKeyedSubscript: "base64Encode" as NSString)
        java.setObject(
            { (str: String) -> String in access.call(or: "") { bridge.base64Decode(str) } } as @convention(block) (String) -> String,
            forKeyedSubscript: "base64Decode" as NSString)
        java.setObject(
            { (str: String) -> String in access.call(or: "") { bridge.md5Encode(str) } } as @convention(block) (String) -> String,
            forKeyedSubscript: "md5Encode" as NSString)
        java.setObject(
            { () -> String in access.call(or: "") { bridge.randomUUID() } } as @convention(block) () -> String,
            forKeyedSubscript: "randomUUID" as NSString)
        java.setObject(
            { (tag: String) -> String in access.call(or: "") { bridge.getCookie(tag) ?? "" } } as @convention(block) (String) -> String,
            forKeyedSubscript: "getCookie" as NSString)
        java.setObject(
            { (msg: String) -> Void in access.call(or: ()) { bridge.log(msg) } } as @convention(block) (String) -> Void,
            forKeyedSubscript: "log" as NSString)
        java.setObject(
            { (msg: String) -> Void in access.call(or: ()) { bridge.toast(msg) } } as @convention(block) (String) -> Void,
            forKeyedSubscript: "toast" as NSString)
        java.setObject(
            { () -> String in access.call(or: "") { bridge.key } } as @convention(block) () -> String,
            forKeyedSubscript: "getKey" as NSString)

        // connect(url, headers?) → JS 对象 {body(): String, code: Int}（对齐 Android StrResponse）
        java.setObject(
            { [weak context] (url: String, headers: String) -> JSValue? in
                guard access.isActive, let context else { return nil }
                let res = bridge.connect(url, headers)
                guard access.isActive else { return nil }
                if let obj = JSValue(newObjectIn: context) {
                    obj.setObject(
                        { () -> String in access.call(or: "") { res.body } } as @convention(block) () -> String,
                        forKeyedSubscript: "body" as NSString)
                    obj.setObject(res.code as NSNumber, forKeyedSubscript: "code" as NSString)
                    obj.setObject(res.url as NSString, forKeyedSubscript: "url" as NSString)
                    return obj
                }
                return JSValue(undefinedIn: context)
            } as @convention(block) (String, String) -> JSValue?,
            forKeyedSubscript: "connect" as NSString)

        // importScript(path) → 拉取并立即求值（本地/远程），返回是否成功。
        // 白名单：http/https 远程 + Bundle 本地；响应 > maxImportScriptBytes 拒绝。
        java.setObject(
            { [weak context] (path: String) -> Bool in
                guard access.isActive, let context else { return false }
                guard Self.isAllowedImportScriptPath(path) else {
                    CoreLogger.script.warning("importScript 拒绝非白名单路径: \(path, privacy: .private)")
                    return false
                }
                let script = bridge.fetchScript(path)
                guard access.isActive, !script.isEmpty else { return false }
                if script.utf8.count > Self.maxImportScriptBytes {
                    CoreLogger.script.warning("importScript 拒绝超限脚本: \(path, privacy: .private)")
                    return false
                }
                context.evaluateScript(script)
                return access.isActive
            } as @convention(block) (String) -> Bool,
            forKeyedSubscript: "importScript" as NSString)

        // 登录信息/登录头（v1 内存存储）
        java.setObject(
            { () -> String in access.call(or: "") { bridge.getLoginInfo() } } as @convention(block) () -> String,
            forKeyedSubscript: "getLoginInfo" as NSString)
        java.setObject(
            { (info: String) -> Void in access.call(or: ()) { bridge.putLoginInfo(info) } } as @convention(block) (String) -> Void,
            forKeyedSubscript: "putLoginInfo" as NSString)
        java.setObject(
            { () -> String in access.call(or: "") { bridge.getLoginHeader() } } as @convention(block) () -> String,
            forKeyedSubscript: "getLoginHeader" as NSString)
        java.setObject(
            { (header: String) -> Void in access.call(or: ()) { bridge.putLoginHeader(header) } } as @convention(block) (String) -> Void,
            forKeyedSubscript: "putLoginHeader" as NSString)

        // java 与 source 为同一对象（对齐 Android BaseSource 注入）
        context.setObject(java, forKeyedSubscript: "java" as NSString)
        context.setObject(java, forKeyedSubscript: "source" as NSString)
    }

    // MARK: - 值转换

    /// Swift 值 → JS 可接受对象（字符串/字典/数组/数值）
    private static func toJSObject(_ value: Any) -> Any {
        switch value {
        case let s as String:
            return s as NSString
        case let d as [String: Any]:
            return (try? JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: d))) ?? d
        case let a as [Any]:
            return (try? JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: a))) ?? a
        case let n as NSNumber:
            return n
        case let b as Bool:
            return b as NSNumber
        case let i as Int:
            return i as NSNumber
        case let d as Double:
            return d as NSNumber
        case is NSNull:
            return NSNull()
        default:
            return "\(value)"
        }
    }

    /// JSValue → Swift 值
    private static func toSwiftValue(_ value: JSValue) -> Any {
        if value.isUndefined || value.isNull { return "" }
        if value.isString { return value.toString() ?? "" }
        if value.isNumber { return value.toDouble() }
        if value.isBoolean { return value.toBool() }
        if let obj = value.toObject() { return obj }
        return ""
    }
}
