import Foundation

/// 正文/标题替换净化（移植 Android `ContentProcessor.kt` v1 子集）。
///
/// 支持：
/// - 正则/普通替换（按 `ReplaceRule.isRegex`）
/// - 作用范围过滤：`scopeTitle` / `scopeContent`、`scope`（「书名;书源名/URL」白名单）、`excludeScope`（黑名单）
/// - 作用范围/排除范围匹配按「书名 / 书URL / 书源URL / 书源名」做前缀匹配（对齐 Android `startsWith` 语义）
/// - JS 替换：`replacement` 为 JS 表达式（`@js:` 前缀或整体 `{{ ... }}`）时经 `jsExecutor` 求值，
///   超时（`timeoutMillisecond`，默认 `defaultTimeoutMs`）则跳过该规则并留日志
/// - 未启用规则跳过
public enum ContentProcessor {

    /// 全局默认 JS 超时（毫秒）。规则 `timeoutMillisecond <= 0` 时使用。
    public static let defaultTimeoutMs: Int64 = 3000

    /// 应用替换规则到文本。
    /// - Parameters:
    ///   - text: 待处理文本（正文或标题）
    ///   - rules: 替换规则（内部跳过未启用、作用域不匹配、JS 超时的）
    ///   - isTitle: 是否为标题（决定按 `scopeTitle` 还是 `scopeContent` 过滤）
    ///   - book: 当前书籍（用于 scope/excludeScope 匹配；nil 时不作范围过滤）
    ///   - jsExecutor: JS 执行器（nil 时 JS 替换按字面替换处理，不执行 JS）
    public static func apply(
        _ text: String,
        rules: [ReplaceRule],
        isTitle: Bool,
        book: Book? = nil,
        jsExecutor: (any JSScriptExecutor)? = nil
    ) -> String {
        var result = text
        for rule in rules {
            guard rule.isEnabled else { continue }
            if isTitle && !rule.scopeTitle { continue }
            if !isTitle && !rule.scopeContent { continue }
            if let book, !matchesScope(rule, book: book) { continue }
            result = apply(rule, to: result, jsExecutor: jsExecutor, book: book)
        }
        return result
    }

    /// 单条规则替换。
    /// - JS 替换：`replacement` 为 JS 表达式时求值（带超时），结果作为字面替换值；超时/异常则原样返回。
    /// - 非 JS：正则用模板替换（`$1` 等占位），普通用 `replacingOccurrences`。
    private static func apply(
        _ rule: ReplaceRule,
        to text: String,
        jsExecutor: (any JSScriptExecutor)?,
        book: Book?
    ) -> String {
        guard !rule.pattern.isEmpty else { return text }

        // JS 替换路径
        if let executor = jsExecutor, let js = jsExpression(rule.replacement) {
            let timeoutMs = rule.timeoutMillisecond > 0 ? rule.timeoutMillisecond : defaultTimeoutMs
            var bindings: [String: Any] = ["result": text]
            if let book {
                bindings["book"] = [
                    "name": book.name,
                    "bookUrl": book.bookUrl,
                    "origin": book.origin,
                    "originName": book.originName,
                    "author": book.author,
                ]
            }
            guard let value = evaluateJS(js, executor: executor, bindings: bindings, timeoutMs: timeoutMs) else {
                // 超时或求值失败：跳过该规则，保留原文本
                logSkipped(rule, reason: "JS 超时或求值失败")
                return text
            }
            let replacement = stringify(value)
            return replaceLiteral(rule, in: text, replacement: replacement)
        }

        // 字面/模板替换路径（正则用模板 `$1` 占位，普通用 replacingOccurrences；空替换即删除匹配）
        if rule.isRegex {
            guard let regex = try? NSRegularExpression(pattern: rule.pattern, options: [.caseInsensitive]) else {
                return text
            }
            let range = NSRange(text.startIndex..., in: text)
            return regex.stringByReplacingMatches(in: text, range: range, withTemplate: rule.replacement)
        }
        return text.replacingOccurrences(of: rule.pattern, with: rule.replacement)
    }

    /// 作用范围匹配（exclude 优先于 include）。
    /// 匹配目标：书名、书URL、书源URL（origin）、书源名（originName）；前缀匹配且大小写不敏感。
    private static func matchesScope(_ rule: ReplaceRule, book: Book) -> Bool {
        let targets = [book.name, book.bookUrl, book.origin, book.originName]
            .filter { !$0.isEmpty }
            .map { $0.lowercased() }

        if let exclude = rule.excludeScope, !exclude.isEmpty {
            let parts = scopeParts(exclude)
            if parts.contains(where: { p in targets.contains(where: { $0.hasPrefix(p.lowercased()) }) }) {
                return false
            }
        }
        if let scope = rule.scope, !scope.isEmpty {
            let parts = scopeParts(scope)
            if !parts.isEmpty && !parts.contains(where: { p in targets.contains(where: { $0.hasPrefix(p.lowercased()) }) }) {
                return false
            }
        }
        return true
    }

    /// 作用范围字符串按「;」分隔为 pattern 列表（去空白）。
    private static func scopeParts(_ raw: String) -> [String] {
        raw.components(separatedBy: ";").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
    }

    /// 判断 replacement 是否为 JS 表达式（`@js:` 前缀或整体 `{{ ... }}`）。
    /// 供上层在「JS 规则存在但 executor 因重试上限为 nil」时判断安全降级路径。
    public static func isJSReplacement(_ replacement: String) -> Bool {
        jsExpression(replacement) != nil
    }

    /// 应用替换规则到文本；当「存在 JS 规则但无可用 executor」（如因重试上限被禁用）时，
    /// 跳过这些 JS 规则（保留原文），仅应用非 JS 的字面/正则规则——避免把 `@js:`/`{{ }}` 表达式
    /// 当作字面替换字符串写入正文/标题（污染用户可见内容）。
    /// - 有 executor：行为与 `apply(...jsExecutor:)` 一致（JS 规则照常求值）。
    /// - 无 executor 且无 JS 规则：行为与 `apply(...jsExecutor: nil)` 一致（字面/正则替换）。
    public static func applySkippingJS(
        _ text: String,
        rules: [ReplaceRule],
        isTitle: Bool,
        book: Book? = nil,
        jsExecutor: (any JSScriptExecutor)?
    ) -> String {
        if let executor = jsExecutor {
            return apply(text, rules: rules, isTitle: isTitle, book: book, jsExecutor: executor)
        }
        let nonJS = rules.filter { !isJSReplacement($0.replacement) }
        return apply(text, rules: nonJS, isTitle: isTitle, book: book, jsExecutor: nil)
    }

    /// 判断 replacement 是否为 JS 表达式。支持 `@js:` 前缀与整体 `{{ ... }}` 两种形式。
    private static func jsExpression(_ replacement: String) -> String? {
        let t = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("@js:") {
            let body = String(t.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            return body.isEmpty ? nil : body
        }
        if t.hasPrefix("{{") && t.hasSuffix("}}") {
            let body = String(t.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespacesAndNewlines)
            return body.isEmpty ? nil : body
        }
        return nil
    }

    /// 按 executor 身份隔离的串行 JS 求值队列（P1-c 修复：JavaScriptCore 的 `JSContext` 非线程安全，
    /// 若多个规则/章节并发调用 shared executor 会并发访问同一 context 导致崩溃/数据竞争）。
    /// 用每个 executor 独立的串行队列把「同一 executor」的求值串行化（同 executor 内仍串行，
    /// 一个书源 JS 卡死不再阻塞其它书源）；排队与求值共用入队前创建的单调截止时间。
    /// `queues` 以 `ObjectIdentifier(executor)` 作 key，跨线程访问用 `queueLock` 保护。
    private static let queueLock = NSLock()
    private static var queues: [ObjectIdentifier: DispatchQueue] = [:]

    private static func queue(for executor: any JSScriptExecutor) -> DispatchQueue {
        let key = ObjectIdentifier(executor)
        queueLock.lock()
        defer { queueLock.unlock() }
        if let q = queues[key] { return q }
        let q = DispatchQueue(label: "legado.contentprocessor.jsEval.\(UInt(bitPattern: key))", qos: .userInitiated)
        queues[key] = q
        return q
    }

    /// 替换规则 JS 求值超时弃用回调（由上层 `AppContainer` 注入）。
    /// 当某 executor 的求值超时（调用方放弃等待）后回调其 `ObjectIdentifier`，
    /// 上层据此移除缓存的 executor → 下次惰性重建新 engine。
    /// 非隔离：可能从任意线程被调用（超时发生在调用方线程），注入方需自行切回主线程。
    public static var onExecutorTimeout: ((ObjectIdentifier) -> Void)?

    /// 排队、准入、求值共用绝对单调截止时间；超时返回 nil，真实引擎同步失去该次桥权限。
    private static func evaluateJS(
        _ script: String,
        executor: any JSScriptExecutor,
        bindings: [String: Any],
        timeoutMs: Int64
    ) -> Any? {
        let now = DispatchTime.now()
        // 保留规则最小 50ms；极大毫秒值饱和为 distantFuture，避免换算/相加溢出。
        let nanoseconds = UInt64(max(timeoutMs, 50)).multipliedReportingOverflow(by: 1_000_000)
        let sum = now.uptimeNanoseconds.addingReportingOverflow(nanoseconds.partialValue)
        let deadline: DispatchTime =
            nanoseconds.overflow || sum.overflow
            ? .distantFuture : DispatchTime(uptimeNanoseconds: sum.partialValue)
        let semaphore = DispatchSemaphore(value: 0)
        let box = ValueBox()
        queue(for: executor).async {
            defer { semaphore.signal() }
            guard DispatchTime.now() < deadline else { return }
            box.value = executor.evaluate(script, bindings: bindings, deadline: deadline)
        }
        let waitResult = semaphore.wait(timeout: deadline)
        if waitResult == .timedOut || DispatchTime.now() >= deadline {
            // 保留原队列的串行不变量；未启动的过期任务在 worker 中丢弃。
            // 真实引擎按同一 deadline 撤销本次 scope，不能全局取消 executor 而误伤后续求值。
            // 旧自定义执行器的在途调用可能继续运行；默认协议实现只能拒绝过期启动/结果。
            onExecutorTimeout?(ObjectIdentifier(executor))
            return nil
        }
        return box.value
    }

    /// 结果值 → 字符串。
    private static func stringify(_ value: Any) -> String {
        if let s = value as? String { return s }
        if let d = value as? Double, d.truncatingRemainder(dividingBy: 1) == 0 {
            return String(format: "%.0f", d)
        }
        return "\(value)"
    }

    /// 用字面替换值替换 pattern 的所有匹配（不用模板，`$` 按字面处理）。
    private static func replaceLiteral(_ rule: ReplaceRule, in text: String, replacement: String) -> String {
        if rule.isRegex {
            guard let regex = try? NSRegularExpression(pattern: rule.pattern, options: [.caseInsensitive]) else {
                return text
            }
            let ns = text as NSString
            let fullRange = NSRange(location: 0, length: ns.length)
            let matches = regex.matches(in: text, range: fullRange)
            guard !matches.isEmpty else { return text }
            var result = ""
            var last = 0
            for m in matches {
                result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                result += replacement
                last = NSMaxRange(m.range)
            }
            result += ns.substring(from: last)
            return result
        }
        return text.replacingOccurrences(of: rule.pattern, with: replacement)
    }

    private static func logSkipped(_ rule: ReplaceRule, reason: String) {
        let name = rule.name.isEmpty ? rule.pattern : rule.name
        CoreLogger.replacement.warning("跳过替换规则 \(name, privacy: .private)：\(reason, privacy: .private)")
    }

    /// 线程安全的单值容器（JS 后台线程写、主调用线程读）。
    private final class ValueBox: @unchecked Sendable {
        var value: Any?
    }
}
