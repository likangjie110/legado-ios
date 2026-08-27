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
        let engine = LegadoScriptEngine(bridge: DefaultJavaSourceBridge(), timeout: 0.4)
        let start = Date()
        let hung = engine.evaluate("while (true) {}", bindings: [:])
        let elapsed = Date().timeIntervalSince(start)
        #expect(hung == nil)
        #expect(elapsed < 3.0)   // 有界等待（远小于无限挂起）
        // 毒化后新槽位可正常求值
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
}
