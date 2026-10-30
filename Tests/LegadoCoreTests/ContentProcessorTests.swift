import Testing
import Foundation
@testable import LegadoCore

/// 替换净化应用器（ContentProcessor）+ 每书开关（Book.useReplaceRule）。
/// 串行执行：`ContentProcessor.onExecutorTimeout` 为全局静态回调，且本套件内存在会触发超时的用例
/// （慢执行器 + 小超时），并行运行会互相污染该全局回调（跨用例），故 `.serialized`。
@Suite(.serialized)
struct ContentProcessorTests {

    /// 可注入的 JS 执行器（用于 JS 替换/超时测试）
    final class MockJSEvaluator: JSScriptExecutor {
        var result: Any?
        var sleep: TimeInterval = 0
        func evaluate(_ script: String, bindings: [String: Any]) -> Any? {
            if sleep > 0 { Thread.sleep(forTimeInterval: sleep) }
            return result
        }
    }

    /// 首次调用阻塞（模拟卡死）、后续立即返回的执行器：
    /// 用于验证「同 executor 超时后仍复用同一队列（串行不变量保持）」——若超时后队列被移除并重建，
    /// 第二次调用会在新队列上立即成功（与首次卡死 block 并发访问同一 JSContext）；若保留原队列则串行等待→超时。
    final class OnceBlockingExecutor: JSScriptExecutor {
        private let lock = NSLock()
        private var blocked = true
        func evaluate(_ script: String, bindings: [String: Any]) -> Any? {
            lock.lock()
            let shouldBlock = blocked
            if blocked { blocked = false }
            lock.unlock()
            if shouldBlock {
                Thread.sleep(forTimeInterval: 2.0)
                return "blocked-value"
            }
            return script
        }
    }

    /// 并发探针：记录 evaluate 的「同时进行」最大数，用于验证替换 JS 求值被串行化（P1-c）。
    final class ConcurrencyProbeExecutor: JSScriptExecutor {
        private let lock = NSLock()
        private var inFlight = 0
        private var peak = 0
        func evaluate(_ script: String, bindings: [String: Any]) -> Any? {
            lock.lock()
            inFlight += 1
            peak = max(peak, inFlight)
            lock.unlock()
            Thread.sleep(forTimeInterval: 0.02)
            lock.lock()
            inFlight -= 1
            lock.unlock()
            return script
        }
        var peakConcurrency: Int {
            lock.lock(); defer { lock.unlock() }
            return peak
        }
    }

    private func rule(_ pattern: String, _ replacement: String, isRegex: Bool = true,
                      scopeTitle: Bool = false, scopeContent: Bool = true,
                      scope: String? = nil, excludeScope: String? = nil, enabled: Bool = true) -> ReplaceRule {
        var r = ReplaceRule()
        r.pattern = pattern
        r.replacement = replacement
        r.isRegex = isRegex
        r.scopeTitle = scopeTitle
        r.scopeContent = scopeContent
        r.scope = scope
        r.excludeScope = excludeScope
        r.isEnabled = enabled
        return r
    }

    @Test func plainReplace() {
        let rules = [rule("广告", "", isRegex: false)]
        #expect(ContentProcessor.apply("这是一个广告区域", rules: rules, isTitle: false) == "这是一个区域")
    }

    @Test func regexReplaceWithTemplate() {
        let rules = [rule("\\d+", "N")]
        #expect(ContentProcessor.apply("第123章 内容456", rules: rules, isTitle: false) == "第N章 内容N")
    }

    @Test func disabledRuleSkipped() {
        let rules = [rule("a", "b", enabled: false)]
        #expect(ContentProcessor.apply("abc", rules: rules, isTitle: false) == "abc")
    }

    @Test func scopeTitleContentFilter() {
        let titleOnly = rule("x", "y", scopeTitle: true, scopeContent: false)
        let contentOnly = rule("x", "z", scopeTitle: false, scopeContent: true)
        // 标题：只应用 scopeTitle 规则
        #expect(ContentProcessor.apply("xx", rules: [titleOnly, contentOnly], isTitle: true) == "yy")
        // 正文：只应用 scopeContent 规则
        #expect(ContentProcessor.apply("xx", rules: [titleOnly, contentOnly], isTitle: false) == "zz")
    }

    @Test func bookScopeAndExcludeFilter() {
        var book = Book(bookUrl: "https://a/book", origin: "https://a", name: "测试书")
        let scoped = rule("x", "y", scope: "别的书;https://a")
        let scopedMismatch = rule("x", "y", scope: "别的书")
        let excluded = rule("x", "y", excludeScope: "测试书")
        #expect(ContentProcessor.apply("xx", rules: [scoped], isTitle: false, book: book) == "yy")
        #expect(ContentProcessor.apply("xx", rules: [scopedMismatch], isTitle: false, book: book) == "xx")
        #expect(ContentProcessor.apply("xx", rules: [excluded], isTitle: false, book: book) == "xx")
    }

    @Test func invalidRegexKeepsOriginal() {
        let rules = [rule("(unclosed", "y")]
        #expect(ContentProcessor.apply("abc", rules: rules, isTitle: false) == "abc")
    }

    @Test func scopeMatchesBookUrlAndSourceName() {
        let bookUrl = Book(bookUrl: "https://a/book", origin: "https://a", name: "测试书")
        // bookUrl 前缀匹配（scope 命中 bookUrl）
        let byUrl = rule("x", "y", scope: "https://a/")
        #expect(ContentProcessor.apply("xx", rules: [byUrl], isTitle: false, book: bookUrl) == "yy")
        // originName（书源名）前缀匹配
        var bookSrc = Book(bookUrl: "https://b/book", origin: "https://b", name: "书X")
        bookSrc.originName = "某某书源"
        let bySrcName = rule("x", "y", scope: "某某")
        #expect(ContentProcessor.apply("xx", rules: [bySrcName], isTitle: false, book: bookSrc) == "yy")
        // 命中书名
        let byName = rule("x", "y", scope: "测试")
        #expect(ContentProcessor.apply("xx", rules: [byName], isTitle: false, book: bookUrl) == "yy")
        // 未命中任意字段 → 跳过
        let miss = rule("x", "y", scope: "不存在")
        #expect(ContentProcessor.apply("xx", rules: [miss], isTitle: false, book: bookUrl) == "xx")
    }

    @Test func excludeScopeMatchesBookUrlAndSourceName() {
        let book = Book(bookUrl: "https://a/book", origin: "https://a", name: "测试书")
        // 排除命中 bookUrl → 跳过
        let byUrl = rule("x", "y", excludeScope: "https://a/")
        #expect(ContentProcessor.apply("xx", rules: [byUrl], isTitle: false, book: book) == "xx")
        // 排除命中书名 → 跳过
        let byName = rule("x", "y", excludeScope: "测试")
        #expect(ContentProcessor.apply("xx", rules: [byName], isTitle: false, book: book) == "xx")
        // 排除一个不匹配项 → 不跳过
        let noMatch = rule("x", "y", excludeScope: "其他")
        #expect(ContentProcessor.apply("xx", rules: [noMatch], isTitle: false, book: book) == "yy")
    }

    @Test func jsReplacementEvaluated() {
        let eval = MockJSEvaluator()
        eval.result = "<广告>"
        var r = ReplaceRule()
        r.name = "JS规则"
        r.pattern = "广告"
        r.replacement = "@js: result"
        r.isRegex = false
        #expect(ContentProcessor.apply("这是广告区域", rules: [r], isTitle: false, jsExecutor: eval) == "这是<广告>区域")
    }

    @Test func jsTimeoutSkipsRule() {
        let eval = MockJSEvaluator()
        eval.sleep = 2.0
        var r = ReplaceRule()
        r.name = "慢JS规则"
        r.pattern = "广告"
        r.replacement = "@js: result"
        r.isRegex = false
        r.timeoutMillisecond = 100
        // 超时（0.1s）→ 跳过该规则，保留原文本
        #expect(ContentProcessor.apply("这是广告区域", rules: [r], isTitle: false, jsExecutor: eval) == "这是广告区域")
    }

    @Test func jsReplacementRequiresExecutor() {
        var r = ReplaceRule()
        r.pattern = "广告"
        r.replacement = "@js: 1+1"
        r.isRegex = false
        // 未提供 executor：按字面替换（不执行 JS）
        #expect(ContentProcessor.apply("这是广告区域", rules: [r], isTitle: false) == "这是@js: 1+1区域")
    }

    @Test func jsEvaluationSerializedPerEngine() {
        // 并发多次 apply（每次内部 dispatch 到同一串行队列求值），
        // 同一 executor（共享 JSContext）不应同时被求值（JavaScriptCore 非线程安全）。
        let probe = ConcurrencyProbeExecutor()
        let jsRule = rule("x", "@js: result", isRegex: false)
        let group = DispatchGroup()
        for _ in 0..<8 {
            group.enter()
            DispatchQueue.global().async {
                _ = ContentProcessor.apply("xxxx", rules: [jsRule], isTitle: false, jsExecutor: probe)
                group.leave()
            }
        }
        group.wait()
        #expect(probe.peakConcurrency == 1)
    }

    /// per-executor 隔离：executor A 卡死（sleep 2s）时，executor B 仍应能求得值，
    /// 且不被 A 的 2s 阻塞（B 应在 1s 内返回）。
    /// 当前全局单例队列会把 B 排在 A 之后（B 等 2s 才轮到）→ 时序断言失败。
    @Test func jsPerExecutorIsolation() {
        let slowExecutor = MockJSEvaluator()
        slowExecutor.sleep = 2.0
        slowExecutor.result = "A"
        let fastExecutor = MockJSEvaluator()
        fastExecutor.sleep = 0
        fastExecutor.result = "B"

        let jsRule = rule("x", "@js: result", isRegex: false)

        // executor A：后台占住自己的求值队列 2s
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            _ = ContentProcessor.apply("xxxx", rules: [jsRule], isTitle: false, jsExecutor: slowExecutor)
            group.leave()
        }
        // 给 A 一点时间进入 evaluate（卡死在自己的队列 worker 上）
        Thread.sleep(forTimeInterval: 0.1)

        // executor B：应独立求得值，不被 A 阻塞
        let start = Date()
        let resultB = ContentProcessor.apply("xxxx", rules: [jsRule], isTitle: false, jsExecutor: fastExecutor)
        let elapsed = Date().timeIntervalSince(start)
        group.wait() // 等 A 结束，避免测试进程残留孤儿线程

        #expect(resultB == "BBBB") // B 求得了自己的值
        #expect(elapsed < 1.0)      // B 不被 A 的 2s sleep 阻塞
    }

    /// 超时 → onExecutorTimeout 触发 → 容器清除缓存 → 下次惰性重建新 executor 可用。
    /// 用本地字典模拟 AppContainer 的弃用逻辑：onExecutorTimeout 收到 ObjectIdentifier 后从缓存移除。
    /// 验证：① 超时触发回调且携带正确 executor 身份；② 缓存被清除；③ 重建后新 executor 能正常求值。
    @Test func jsTimeoutTriggersDiscardAndRebuild() {
        var cache: [ObjectIdentifier: MockJSEvaluator] = [:]
        var discarded: [ObjectIdentifier] = []
        ContentProcessor.onExecutorTimeout = { oid in
            discarded.append(oid)
            cache.removeValue(forKey: oid)
        }
        defer { ContentProcessor.onExecutorTimeout = nil }

        let slow = MockJSEvaluator()
        slow.sleep = 2.0
        slow.result = "A"
        cache[ObjectIdentifier(slow)] = slow

        var slowRule = ReplaceRule()
        slowRule.name = "慢JS规则"
        slowRule.pattern = "广告"
        slowRule.replacement = "@js: result"
        slowRule.isRegex = false
        slowRule.timeoutMillisecond = 100 // 0.1s 超时

        // ① 超时 → 规则被跳过（保留原文）
        let result = ContentProcessor.apply("这是广告区域", rules: [slowRule], isTitle: false, jsExecutor: slow)
        #expect(result == "这是广告区域")
        // ① onExecutorTimeout 触发且携带正确 executor 身份
        #expect(discarded == [ObjectIdentifier(slow)])
        // ② 缓存被清除（模拟容器从 _replaceRuleJsExecutors 移除）
        #expect(cache[ObjectIdentifier(slow)] == nil)

        // ③ 重建后新 executor 可用（惰性重建：新对象正常求值，不再卡死）
        let fresh = MockJSEvaluator()
        fresh.sleep = 0
        fresh.result = "B"
        cache[ObjectIdentifier(fresh)] = fresh
        var okRule = ReplaceRule()
        okRule.name = "正常规则"
        okRule.pattern = "广告"
        okRule.replacement = "@js: result"
        okRule.isRegex = false
        #expect(ContentProcessor.apply("这是广告区域", rules: [okRule], isTitle: false, jsExecutor: fresh) == "这是B区域")
    }

    /// 无 executor（JS 规则被重试上限禁用）时：跳过 JS 规则、保留原文，不把 @js:/{{}} 表达式当字面替换进内容。
    @Test func jsRulesSkippedWhenNoExecutor() {
        var jsRule = ReplaceRule()
        jsRule.name = "JS规则"
        jsRule.pattern = "广告"
        jsRule.replacement = "@js: 1+1"
        jsRule.isRegex = false
        // ① JS 规则 + 无 executor → 跳过 JS 规则，保留原文（不污染）
        #expect(ContentProcessor.applySkippingJS("这是广告区域", rules: [jsRule], isTitle: false, jsExecutor: nil) == "这是广告区域")
        // ② 非 JS 字面规则 + 无 executor → 正常字面替换（保留既有路径）
        let literal = rule("广告", "内容", isRegex: false, scopeTitle: false, scopeContent: true)
        #expect(ContentProcessor.applySkippingJS("这是广告区域", rules: [literal], isTitle: false, jsExecutor: nil) == "这是内容区域")
        // ③ 混合（JS + 字面）+ 无 executor → 仅应用非 JS 规则，JS 规则保留原文
        #expect(ContentProcessor.applySkippingJS("这是广告区域", rules: [jsRule, literal], isTitle: false, jsExecutor: nil) == "这是内容区域")
        // ④ 有 executor → JS 规则照常求值
        let eval = MockJSEvaluator()
        eval.result = "OK"
        #expect(ContentProcessor.applySkippingJS("这是广告区域", rules: [jsRule], isTitle: false, jsExecutor: eval) == "这是OK区域")
    }

    /// 同 executor 超时后再次求值：仍复用同一串行队列（不新建队列并发），保持 per-executor 串行不变量。
    /// 若超时后队列被移除并重建（竞态），第二次调用会在新队列上立即成功（与首次卡死块并发访问同一 JSContext）→ 断言失败。
    @Test func jsExecutorQueueReusedAfterTimeout() {
        let executor = OnceBlockingExecutor()
        var r = ReplaceRule()
        r.name = "JS规则"
        r.pattern = "x"
        r.replacement = "@js: result"
        r.isRegex = false
        r.timeoutMillisecond = 100 // 0.1s 超时

        // 第一次：触发首次调用卡死（Q 上仍有该块在运行 2s），100ms 超时 → 规则被跳过
        let first = ContentProcessor.apply("xxxx", rules: [r], isTitle: false, jsExecutor: executor)
        #expect(first == "xxxx")

        // 第二次：同 executor（首次块仍在 Q 上），100ms 超时
        let second = ContentProcessor.apply("xxxx", rules: [r], isTitle: false, jsExecutor: executor)
        // 期望：保留原队列 → 第二次被 Q 上的卡死块阻塞 → 超时返回原文（不新建队列并发）
        #expect(second == "xxxx")
    }

    @Test func ruleTimeoutRevokesRealEngineBridgeBeforeLateWrite() {
        let bridge = DefaultJavaSourceBridge(key: UUID().uuidString)
        let engine = LegadoScriptEngine(bridge: bridge, executionBudget: ScriptExecutionBudget(maxInFlight: 1))
        var jsRule = rule("原文", """
        @js: source.put('before', 'kept');
        var end = Date.now() + 250; while (Date.now() < end) {}
        source.put('late', 'bad'); '替换值'
        """, isRegex: false)
        jsRule.timeoutMillisecond = 50

        let start = DispatchTime.now()
        #expect(ContentProcessor.apply("原文", rules: [jsRule], isTitle: false, jsExecutor: engine) == "原文")
        #expect(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds < 500_000_000)
        // 同桥准入保证旧有限执行已真正退出；不能用定时 sleep 猜测写入时刻。
        #expect(engine.evaluate("source.put('current', 'ok')", bindings: [:]) as? String == "ok")
        #expect(bridge.get("before") == "kept")
        #expect(bridge.get("late") == "", "替换规则返回原文后，旧脚本不能再写 bridge")
        #expect(bridge.get("current") == "ok", "旧请求的超时不能撤销该 executor 后续请求")
    }

    @Test func realRuleTimeoutNotifiesOnceAndKeepsLaterRequestsUsable() {
        let bridge = DefaultJavaSourceBridge(key: UUID().uuidString)
        let engine = LegadoScriptEngine(bridge: bridge, executionBudget: ScriptExecutionBudget(maxInFlight: 1))
        var discarded: [ObjectIdentifier] = []
        ContentProcessor.onExecutorTimeout = { discarded.append($0) }
        defer { ContentProcessor.onExecutorTimeout = nil }
        var jsRule = rule("x", "@js: var end = Date.now() + 150; while (Date.now() < end) {}; 'late'", isRegex: false)
        jsRule.timeoutMillisecond = 50
        #expect(ContentProcessor.apply("x", rules: [jsRule], isTitle: false, jsExecutor: engine) == "x")
        #expect(discarded == [ObjectIdentifier(engine)])
        let healthy = rule("x", "@js: source.put('healthy', 'ok')", isRegex: false)
        #expect(ContentProcessor.apply("x", rules: [healthy], isTitle: false, jsExecutor: engine) == "ok")
        #expect(discarded == [ObjectIdentifier(engine)], "后续正常求值不能被旧请求的超时回调误弃用")
    }

    @Test func expiredQueuedReplacementNeverEntersLegacyExecutor() {
        let executor = DeadlineQueueExecutor()
        let firstFinished = DispatchSemaphore(value: 0)
        let holdingRule = rule("x", "@js: hold", isRegex: false)
        DispatchQueue.global().async {
            _ = ContentProcessor.apply("x", rules: [holdingRule], isTitle: false, jsExecutor: executor)
            firstFinished.signal()
        }
        defer { executor.release.signal() }
        #expect(executor.started.wait(timeout: .now() + 1) == .success)
        var expired = rule("x", "@js: expired", isRegex: false)
        expired.timeoutMillisecond = 50
        #expect(ContentProcessor.apply("x", rules: [expired], isTitle: false, jsExecutor: executor) == "x")
        executor.release.signal()
        #expect(firstFinished.wait(timeout: .now() + 2) == .success)
        #expect(ContentProcessor.apply("x", rules: [rule("x", "@js: fresh", isRegex: false)],
                                       isTitle: false, jsExecutor: executor) == "fresh")
        #expect(executor.calls == ["hold", "fresh"], "排队期间已过期的任务不得进入 evaluate")
    }

    @Test func ruleDeadlineAlsoBoundsEngineAdmission() {
        let budget = ScriptExecutionBudget(maxInFlight: 1)
        let occupiedBridge = DefaultJavaSourceBridge(key: UUID().uuidString)
        let release = DispatchSemaphore(value: 0)
        occupiedBridge.onLog = { _ in _ = release.wait(timeout: .now() + 2) }
        defer { release.signal() }
        let occupied = LegadoScriptEngine(bridge: occupiedBridge, timeout: 0.02, executionBudget: budget)
        #expect(occupied.evaluate("java.log('hold')", bindings: [:]) == nil)

        let bridge = DefaultJavaSourceBridge(key: UUID().uuidString)
        let engine = LegadoScriptEngine(bridge: bridge, executionBudget: budget)
        var jsRule = rule("x", "@js: source.put('late-admission', 'bad'); 'new'", isRegex: false)
        jsRule.timeoutMillisecond = 50
        #expect(ContentProcessor.apply("x", rules: [jsRule], isTitle: false, jsExecutor: engine) == "x")
        release.signal()
        // 经同一 per-executor 队列排空旧请求，避免直接调用抢先获得配额导致假阴性。
        #expect(ContentProcessor.apply("x", rules: [rule("x", "@js: source.put('after', 'ok')", isRegex: false)],
                                       isTitle: false, jsExecutor: engine) == "ok")
        #expect(bridge.get("late-admission") == "", "准入等待不能重新获得引擎默认 5s 预算")
    }

    @Test func queueWaitConsumesRealEngineExecutionBudget() {
        let bridge = DefaultJavaSourceBridge(key: UUID().uuidString)
        let engine = LegadoScriptEngine(bridge: bridge, executionBudget: ScriptExecutionBudget(maxInFlight: 1))
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let firstFinished = DispatchSemaphore(value: 0)
        bridge.onLog = { _ in
            started.signal()
            _ = release.wait(timeout: .now() + 2)
        }
        defer { release.signal() }
        let holding = rule("x", "@js: java.log('hold'); 'first'", isRegex: false)
        DispatchQueue.global().async {
            _ = ContentProcessor.apply("x", rules: [holding], isTitle: false, jsExecutor: engine)
            firstFinished.signal()
        }
        #expect(started.wait(timeout: .now() + 1) == .success)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { release.signal() }
        var queued = rule("x", """
        @js: source.put('queued-started', 'yes');
        var end = Date.now() + 250; while (Date.now() < end) {}
        source.put('queued-late', 'bad'); 'late'
        """, isRegex: false)
        queued.timeoutMillisecond = 350
        #expect(ContentProcessor.apply("x", rules: [queued], isTitle: false, jsExecutor: engine) == "x")
        #expect(ContentProcessor.apply("x", rules: [rule("x", "@js: 'fresh'", isRegex: false)],
                                       isTitle: false, jsExecutor: engine) == "fresh")
        #expect(firstFinished.wait(timeout: .now() + 1) == .success)
        #expect(bridge.get("queued-started") == "yes")
        #expect(bridge.get("queued-late") == "", "排队时间必须扣入 scope，不能在 worker 启动时重置预算")
    }

    @Test(arguments: [Int64.max, Int64.min, 0, 1])
    func extremeRuleTimeoutsKeepNormalReplacementWorking(_ timeoutMs: Int64) {
        let executor = MockJSEvaluator()
        executor.result = "ok"
        var jsRule = rule("x", "@js: result", isRegex: false)
        jsRule.timeoutMillisecond = timeoutMs
        #expect(ContentProcessor.apply("x", rules: [jsRule], isTitle: false, jsExecutor: executor) == "ok")
    }

    private final class DeadlineQueueExecutor: JSScriptExecutor {
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var scripts: [String] = []
        var calls: [String] {
            lock.lock()
            defer { lock.unlock() }
            return scripts
        }

        func evaluate(_ script: String, bindings: [String: Any]) -> Any? {
            lock.lock()
            scripts.append(script)
            lock.unlock()
            if script == "hold" {
                started.signal()
                _ = release.wait(timeout: .now() + 2)
            }
            return script
        }

        // 故意不自行检查 deadline，验证 ContentProcessor 的 worker 会直接弃掉排队过期任务。
        func evaluate(_ script: String, bindings: [String: Any], deadline: DispatchTime) -> Any? {
            evaluate(script, bindings: bindings)
        }
    }

    @Test func bookUseReplaceRuleRoundTrip() {
        var book = Book()
        #expect(book.useReplaceRule == true) // 默认开启
        book.setUseReplaceRule(false)
        #expect(book.useReplaceRule == false)
        // 保留 readConfig 其它键
        book.readConfig = #"{"fontSize":18}"#
        book.setUseReplaceRule(true)
        #expect(book.useReplaceRule == true)
        let json = book.readConfig.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        #expect(json?["fontSize"] as? Int == 18)
        #expect(json?["useReplaceRule"] as? Bool == true)
    }
}
