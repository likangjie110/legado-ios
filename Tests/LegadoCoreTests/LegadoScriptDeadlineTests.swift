import Foundation
import Testing
@testable import LegadoCore

struct LegadoScriptDeadlineTests {
    @Test func expiredDeadlineDoesNotCreateSlotOrCallBridge() {
        let bridge = DefaultJavaSourceBridge(key: UUID().uuidString)
        let engine = LegadoScriptEngine(bridge: bridge, maxRebuilds: 1,
                                       executionBudget: ScriptExecutionBudget(maxInFlight: 1))
        let executor: any JSScriptExecutor = engine
        #expect(executor.evaluate("source.put('expired', 'bad')", bindings: [:],
                                  deadline: DispatchTime(uptimeNanoseconds: 1)) == nil)
        #expect(engine.slotGeneration == nil)
        #expect(bridge.get("expired") == "")
        #expect(executor.evaluate("1 + 1", bindings: [:]) as? Double == 2,
                "未启动的过期请求不能耗尽 maxRebuilds")
    }

    @Test func shorterEngineDeadlineStillRevokesBridge() {
        let bridge = DefaultJavaSourceBridge(key: UUID().uuidString)
        let budget = ScriptExecutionBudget(maxInFlight: 1)
        let engine = LegadoScriptEngine(bridge: bridge, timeout: 0.02, executionBudget: budget)
        let executor: any JSScriptExecutor = engine
        let start = DispatchTime.now()
        #expect(executor.evaluate("var end = Date.now() + 150; while (Date.now() < end) {}; source.put('late', 'bad')",
                                  bindings: [:], deadline: .now() + 1) == nil)
        #expect(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds < 500_000_000)
        let drain = LegadoScriptEngine(bridge: bridge, timeout: 1, executionBudget: budget)
        #expect(drain.evaluate("source.put('next', 'ok')", bindings: [:]) as? String == "ok")
        #expect(bridge.get("late") == "")
    }

    @Test func shorterCallerDeadlineIsUsedThroughProtocol() {
        let bridge = DefaultJavaSourceBridge(key: UUID().uuidString)
        let engine = LegadoScriptEngine(bridge: bridge, executionBudget: ScriptExecutionBudget(maxInFlight: 1))
        let executor: any JSScriptExecutor = engine
        #expect(executor.evaluate("var end = Date.now() + 150; while (Date.now() < end) {}; source.put('late', 'bad')",
                                  bindings: [:], deadline: .now() + 0.02) == nil)
        #expect(executor.evaluate("source.put('next', 'ok')", bindings: [:], deadline: .now() + 1) as? String == "ok")
        #expect(bridge.get("late") == "")
        #expect(bridge.get("next") == "ok")
    }

    @Test(arguments: [TimeInterval.greatestFiniteMagnitude, TimeInterval(UInt64.max), 18_446_744_073.0])
    func extremelyLargeEngineTimeoutsDoNotOverflow(_ timeout: TimeInterval) {
        let bridge = DefaultJavaSourceBridge(key: UUID().uuidString)
        let engine = LegadoScriptEngine(bridge: bridge, timeout: timeout,
                                       executionBudget: ScriptExecutionBudget(maxInFlight: 1))
        #expect(engine.evaluate("40 + 2", bindings: [:]) as? Double == 42)
        #expect(engine.evaluate("40 + 2", bindings: [:], deadline: .now() + 1) as? Double == 42)
    }

    @Test(arguments: [-TimeInterval.greatestFiniteMagnitude, -1, 0, .infinity, -.infinity, .nan])
    func invalidEngineTimeoutsAreRejectedWithoutSideEffects(_ timeout: TimeInterval) {
        let bridge = DefaultJavaSourceBridge(key: UUID().uuidString)
        let engine = LegadoScriptEngine(bridge: bridge, timeout: timeout,
                                       executionBudget: ScriptExecutionBudget(maxInFlight: 1))
        #expect(engine.evaluate("source.put('invalid', 'bad')", bindings: [:]) == nil)
        #expect(engine.evaluate("source.put('invalid', 'bad')", bindings: [:], deadline: .now() + 1) == nil)
        #expect(engine.slotGeneration == nil)
        #expect(bridge.get("invalid") == "")
    }

    @Test func legacyExecutorRemainsCompatibleWithDeadlineOverload() {
        let legacy = LegacyExecutor()
        let executor: any JSScriptExecutor = legacy
        #expect(executor.evaluate("expired", bindings: [:], deadline: DispatchTime(uptimeNanoseconds: 1)) == nil)
        #expect(legacy.scripts.isEmpty)
        #expect(executor.evaluate("normal", bindings: [:], deadline: .now() + 1) as? String == "normal")
        #expect(executor.evaluate("slow", bindings: [:], deadline: .now() + 0.02) == nil)
        #expect(legacy.scripts == ["normal", "slow"], "默认实现兼容旧方法并拒绝迟到返回值")
        #expect(executor.evaluate("later", bindings: [:]) as? String == "later")
    }

    private final class LegacyExecutor: JSScriptExecutor {
        var scripts: [String] = []
        func evaluate(_ script: String, bindings: [String: Any]) -> Any? {
            scripts.append(script)
            if script == "slow" { Thread.sleep(forTimeInterval: 0.06) }
            return script
        }
    }
}
