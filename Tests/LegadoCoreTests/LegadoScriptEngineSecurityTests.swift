import Testing
import Foundation
@testable import LegadoCore

/// 书源 JS 引擎安全（T3 H3）：看门狗毒化 + VM 隔离 + importScript 白名单
struct LegadoScriptEngineSecurityTests {

    @Test func importScriptPathWhitelist() {
        #expect(LegadoScriptEngine.isAllowedImportScriptPath("https://cdn.example.com/x.js"))
        #expect(LegadoScriptEngine.isAllowedImportScriptPath("http://cdn.example.com/x.js"))
        #expect(LegadoScriptEngine.isAllowedImportScriptPath("libs/helper.js"))   // Bundle 本地资源
        #expect(!LegadoScriptEngine.isAllowedImportScriptPath("file:///etc/hosts"))
        #expect(!LegadoScriptEngine.isAllowedImportScriptPath("data:text/javascript,alert(1)"))
        #expect(!LegadoScriptEngine.isAllowedImportScriptPath("ftp://example.com/x.js"))
        #expect(!LegadoScriptEngine.isAllowedImportScriptPath("javascript:alert(1)"))
    }

    @Test func importScriptMaxSize() {
        #expect(LegadoScriptEngine.maxImportScriptBytes == 1_048_576)
    }

    @Test func vmIsolation() {
        let a = LegadoScriptEngine(bridge: DefaultJavaSourceBridge())
        let b = LegadoScriptEngine(bridge: DefaultJavaSourceBridge())
        _ = a.evaluate("globalThis.__isoTest = 42; 'set'", bindings: [:])
        // 独立 VM：B 看不到 A 的全局
        let visible = b.evaluate("String(typeof globalThis.__isoTest)", bindings: [:]) as? String
        #expect(visible == "undefined")
    }

    @Test func watchdogPoisonAndRebuild() {
        let bridge = DefaultJavaSourceBridge(key: UUID().uuidString)
        let budget = ScriptExecutionBudget(maxInFlight: 1)
        let engine = LegadoScriptEngine(bridge: bridge, timeout: 0.04, executionBudget: budget)
        let start = Date()
        let hung = engine.evaluate("globalThis.oldSlot = true; var end = Date.now() + 150; while (Date.now() < end) {}", bindings: [:])
        let elapsed = Date().timeIntervalSince(start)
        #expect(hung == nil)
        #expect(elapsed < 3.0)   // 有界等待（远小于无限挂起）
        #expect(engine.slotGeneration == nil)
        // 旧执行真正结束前保持隔离；此请求在预算内等待结束并使用全新 VM。
        let replacement = LegadoScriptEngine(bridge: bridge, timeout: 0.5, executionBudget: budget)
        #expect(replacement.evaluate("typeof oldSlot", bindings: [:]) as? String == "undefined")
        let ok = engine.evaluate("1 + 1", bindings: [:]) as? Double
        #expect(ok == 2.0)
    }

    @Test func evaluationStillWorksNormal() {
        let engine = LegadoScriptEngine(bridge: DefaultJavaSourceBridge())
        let r = engine.evaluate("var x = 6 * 7; x", bindings: [:]) as? Double
        #expect(r == 42)
        // bindings 注入
        let r2 = engine.evaluate("a + b", bindings: ["a": 1, "b": 2]) as? Double
        #expect(r2 == 3)
    }

    /// 连续超时：每次都有界返回 nil 并重建槽位；达到 maxRebuilds 后拒绝求值且不再重建。
    @Test func consecutiveTimeoutsStopRebuildingAfterLimit() {
        let bridge = DefaultJavaSourceBridge(key: UUID().uuidString)
        let budget = ScriptExecutionBudget(maxInFlight: 1)
        let engine = LegadoScriptEngine(bridge: bridge, timeout: 0.03, maxRebuilds: 2, executionBudget: budget)
        let drain = LegadoScriptEngine(bridge: bridge, timeout: 0.5, executionBudget: budget)
        for _ in 0..<2 {
            #expect(engine.evaluate("var end = Date.now() + 100; while (Date.now() < end) {}", bindings: [:]) == nil)
            #expect(drain.evaluate("1", bindings: [:]) as? Double == 1)
        }
        // 已达重建上限：直接拒绝（不再新建 VM/线程），正常脚本也返回 nil
        let generation = engine.slotGeneration
        #expect(engine.evaluate("1 + 1", bindings: [:]) == nil)
        #expect(engine.slotGeneration == generation)
    }

    /// 超时重建后（未达上限）正常脚本仍可执行
    @Test func evaluationRecoversBeforeRebuildLimit() {
        let bridge = DefaultJavaSourceBridge(key: UUID().uuidString)
        let budget = ScriptExecutionBudget(maxInFlight: 1)
        let engine = LegadoScriptEngine(bridge: bridge, timeout: 0.03, maxRebuilds: 3, executionBudget: budget)
        #expect(engine.evaluate("var end = Date.now() + 100; while (Date.now() < end) {}", bindings: [:]) == nil)
        let drain = LegadoScriptEngine(bridge: bridge, timeout: 0.5, executionBudget: budget)
        #expect(drain.evaluate("1", bindings: [:]) as? Double == 1)
        #expect(engine.evaluate("2 + 3", bindings: [:]) as? Double == 5)
    }
}
