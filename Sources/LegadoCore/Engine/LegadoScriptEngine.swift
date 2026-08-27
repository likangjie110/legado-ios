import Foundation
import JavaScriptCore

/// 书源 JS 执行引擎（JavaScriptCore 实现，等价 Android RhinoScriptEngine）。
///
/// 安全/性能设计（T3 H3 修复）：
/// - **每引擎独立 `JSVirtualMachine`**：跨书源脚本互不共享全局对象（隔离）。
/// - **看门狗 + 毒化弃用**：`evaluate` 在引擎专属串行队列上执行；等待结果超过
///   `timeout`（默认 5s）视为死循环/恶意脚本——立即返回 nil，并**整体替换执行槽位**
///   （旧槽位线程保持挂起但不被复用；后续调用落到新 VM），主线程/调用方不再被无限阻塞。
/// - **importScript 白名单**：仅 `http`/`https` 远程脚本与 Bundle 本地资源；远程响应
///   超过 1MB 拒绝；`file:`/`data:`/`ftp:` 等 scheme 直接拒绝（防本地文件读取/任意拉码）。
/// - 同步求值语义不变；`java.ajax/connect` 桥内信号量与网络请求同超时（30s，对齐 HttpClient 默认）。
public final class LegadoScriptEngine: JSScriptExecutor {
    /// 单次求值等待上限（秒）；超时即弃用该槽位。
    public let timeout: TimeInterval
    /// importScript 响应最大字节数。
    public static let maxImportScriptBytes = 1_048_576

    private let bridge: any JavaSourceBridge
    private let lock = NSLock()
    private var slot: Slot

    /// 执行槽位：串行队列 + 独立虚拟机/上下文（毒化后整体替换）。
    private final class Slot {
        let queue: DispatchQueue
        let vm: JSVirtualMachine
        let context: JSContext

        init(queue: DispatchQueue, vm: JSVirtualMachine, context: JSContext) {
            self.queue = queue
            self.vm = vm
            self.context = context
        }
    }

    public init(bridge: any JavaSourceBridge, timeout: TimeInterval = 5.0) {
        self.bridge = bridge
        self.timeout = timeout
        self.slot = Self.makeSlot(bridge: bridge)
    }

    // MARK: - JSScriptExecutor

    public func evaluate(_ script: String, bindings: [String: Any]) -> Any? {
        lock.lock()
        let slot = self.slot
        lock.unlock()
        let semaphore = DispatchSemaphore(value: 0)
        var result: Any?
        slot.queue.async { [weak self] in
            guard let self else {
                semaphore.signal()
                return
            }
            result = self.evaluateIn(slot: slot, script: script, bindings: bindings)
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + timeout) == .timedOut {
            // 毒化：旧槽位弃用（线程挂起但不再复用），替换为新槽位
            lock.lock()
            self.slot = Self.makeSlot(bridge: bridge)
            lock.unlock()
            print("[Legado JS] 超时弃用：求值超过 \(timeout)s（脚本可能死循环），引擎已重置")
            return nil
        }
        return result
    }

    // MARK: - 槽位内求值（仅在 slot.queue 上执行）

    private func evaluateIn(slot: Slot, script: String, bindings: [String: Any]) -> Any? {
        for (key, value) in bindings where key != "java" && key != "source" {
            slot.context.setObject(toJSObject(value), forKeyedSubscript: key as NSString)
        }
        guard let value = slot.context.evaluateScript(script) else { return nil }
        return toSwiftValue(value)
    }

    /// 用例内部隔离校验：当前槽位是否已被毒化替换（新槽位与旧不同）。
    var slotGeneration: ObjectIdentifier {
        lock.lock()
        defer { lock.unlock() }
        return ObjectIdentifier(slot)
    }

    // MARK: - 槽位构造

    private static func makeSlot(bridge: any JavaSourceBridge) -> Slot {
        let queue = DispatchQueue(label: "legado.js.\(UUID().uuidString)")
        guard let vm = JSVirtualMachine(), let context = JSContext(virtualMachine: vm) else {
            fatalError("无法创建 JSVirtualMachine/JSContext")
        }
        context.exceptionHandler = { _, exception in
            print("[Legado JS] 异常: \(exception?.toString() ?? "unknown")")
        }
        let slot = Slot(queue: queue, vm: vm, context: context)
        injectJavaObject(into: context, bridge: bridge)
        return slot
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

    private static func injectJavaObject(into context: JSContext, bridge: any JavaSourceBridge) {
        guard let java = JSValue(newObjectIn: context) else { return }

        java.setObject({ (url: String) -> String in bridge.ajax(url) } as @convention(block) (String) -> String,
                       forKeyedSubscript: "ajax" as NSString)
        java.setObject({ (key: String, value: String) -> String in bridge.put(key, value) } as @convention(block) (String, String) -> String,
                       forKeyedSubscript: "put" as NSString)
        java.setObject({ (key: String) -> String in bridge.get(key) } as @convention(block) (String) -> String,
                       forKeyedSubscript: "get" as NSString)
        java.setObject({ (str: String) -> String in bridge.base64Encode(str) } as @convention(block) (String) -> String,
                       forKeyedSubscript: "base64Encode" as NSString)
        java.setObject({ (str: String) -> String in bridge.base64Decode(str) } as @convention(block) (String) -> String,
                       forKeyedSubscript: "base64Decode" as NSString)
        java.setObject({ (str: String) -> String in bridge.md5Encode(str) } as @convention(block) (String) -> String,
                       forKeyedSubscript: "md5Encode" as NSString)
        java.setObject({ () -> String in bridge.randomUUID() } as @convention(block) () -> String,
                       forKeyedSubscript: "randomUUID" as NSString)
        java.setObject({ (tag: String) -> String in bridge.getCookie(tag) ?? "" } as @convention(block) (String) -> String,
                       forKeyedSubscript: "getCookie" as NSString)
        java.setObject({ (msg: String) -> Void in bridge.log(msg) } as @convention(block) (String) -> Void,
                       forKeyedSubscript: "log" as NSString)
        java.setObject({ (msg: String) -> Void in bridge.toast(msg) } as @convention(block) (String) -> Void,
                       forKeyedSubscript: "toast" as NSString)
        java.setObject({ () -> String in bridge.key } as @convention(block) () -> String,
                       forKeyedSubscript: "getKey" as NSString)

        // connect(url, headers?) → JS 对象 {body(): String, code: Int}（对齐 Android StrResponse）
        java.setObject({ (url: String, headers: String) -> JSValue in
            let res = bridge.connect(url, headers)
            if let obj = JSValue(newObjectIn: context) {
                obj.setObject({ () -> String in res.body } as @convention(block) () -> String,
                              forKeyedSubscript: "body" as NSString)
                obj.setObject(res.code as NSNumber, forKeyedSubscript: "code" as NSString)
                obj.setObject(res.url as NSString, forKeyedSubscript: "url" as NSString)
                return obj
            }
            return JSValue(undefinedIn: context)
        } as @convention(block) (String, String) -> JSValue,
                       forKeyedSubscript: "connect" as NSString)

        // importScript(path) → 拉取并立即求值（本地/远程），返回是否成功。
        // 白名单：http/https 远程 + Bundle 本地；响应 > maxImportScriptBytes 拒绝。
        java.setObject({ (path: String) -> Bool in
            guard Self.isAllowedImportScriptPath(path) else {
                print("[Legado JS] importScript 拒绝非白名单路径: \(path)")
                return false
            }
            let script = bridge.fetchScript(path)
            guard !script.isEmpty else { return false }
            if script.utf8.count > Self.maxImportScriptBytes {
                print("[Legado JS] importScript 拒绝超限脚本: \(path)")
                return false
            }
            context.evaluateScript(script)
            return true
        } as @convention(block) (String) -> Bool,
                       forKeyedSubscript: "importScript" as NSString)

        // 登录信息/登录头（v1 内存存储）
        java.setObject({ () -> String in bridge.getLoginInfo() } as @convention(block) () -> String,
                       forKeyedSubscript: "getLoginInfo" as NSString)
        java.setObject({ (info: String) -> Void in bridge.putLoginInfo(info) } as @convention(block) (String) -> Void,
                       forKeyedSubscript: "putLoginInfo" as NSString)
        java.setObject({ () -> String in bridge.getLoginHeader() } as @convention(block) () -> String,
                       forKeyedSubscript: "getLoginHeader" as NSString)
        java.setObject({ (header: String) -> Void in bridge.putLoginHeader(header) } as @convention(block) (String) -> Void,
                       forKeyedSubscript: "putLoginHeader" as NSString)

        // java 与 source 为同一对象（对齐 Android BaseSource 注入）
        context.setObject(java, forKeyedSubscript: "java" as NSString)
        context.setObject(java, forKeyedSubscript: "source" as NSString)
    }

    // MARK: - 值转换

    /// Swift 值 → JS 可接受对象（字符串/字典/数组/数值）
    private func toJSObject(_ value: Any) -> Any {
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
    private func toSwiftValue(_ value: JSValue) -> Any {
        if value.isUndefined || value.isNull { return "" }
        if value.isString { return value.toString() ?? "" }
        if value.isNumber { return value.toDouble() }
        if value.isBoolean { return value.toBool() }
        if let obj = value.toObject() { return obj }
        return ""
    }
}
