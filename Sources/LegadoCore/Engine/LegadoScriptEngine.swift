import Foundation
import JavaScriptCore

/// 书源 JS 执行引擎（JavaScriptCore 实现，等价 Android RhinoScriptEngine）。
///
/// - 注入全局 `java`/`source` 对象（同一 JS 对象，桥接 JavaSourceBridge 方法）
/// - `evaluate(_:bindings:)` 注入规则场景变量（result/baseUrl/book/chapter…）
/// - 同步求值；异步 HTTP（ajax）在桥内用信号量同步（等价 runBlocking）
public final class LegadoScriptEngine: JSScriptExecutor {
    private let context: JSContext
    private let bridge: any JavaSourceBridge

    public init(bridge: any JavaSourceBridge) {
        self.bridge = bridge
        guard let ctx = JSContext() else { fatalError("无法创建 JSContext") }
        self.context = ctx
        ctx.exceptionHandler = { _, exception in
            print("[Legado JS] 异常: \(exception?.toString() ?? "unknown")")
        }
        injectJavaObject(into: ctx, bridge: bridge)
    }

    // MARK: - JSScriptExecutor

    public func evaluate(_ script: String, bindings: [String: Any]) -> Any? {
        // java/source 已由引擎注入，跳过避免被绑定值覆盖
        for (key, value) in bindings where key != "java" && key != "source" {
            context.setObject(toJSObject(value), forKeyedSubscript: key as NSString)
        }
        guard let value = context.evaluateScript(script) else { return nil }
        return toSwiftValue(value)
    }

    // MARK: - java 桥注入

    private func injectJavaObject(into context: JSContext, bridge: any JavaSourceBridge) {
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
