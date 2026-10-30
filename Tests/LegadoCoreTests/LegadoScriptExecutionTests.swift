import Testing
import Foundation
@testable import LegadoCore

/// 使用有限脚本/可释放的原生等待，验证真实 JS → bridge 边界。
@Suite(.serialized)
struct LegadoScriptExecutionTests {
    @Test func timedOutExecutionCannotCallBridgeAgain() {
        let bridge = ExecutionTestBridge()
        let engine = LegadoScriptEngine(bridge: bridge, timeout: 0.02)
        let script = """
        java.put('before', 'kept');
        var savedPut = source.put;
        var savedAjax = java.ajax;
        var end = Date.now() + 250;
        while (Date.now() < end) {}
        java.put('late-java', 'bad');
        savedPut('late-source', 'bad');
        source.get('before');
        source.getCookie('late-cookie');
        source.getLoginInfo();
        java.getLoginHeader();
        savedAjax('https://example.invalid/ajax');
        source.connect('https://example.invalid/connect', '{}');
        source.putLoginInfo('bad-info');
        java.putLoginHeader('bad-header');
        java.importScript('helper.js');
        java.log('late-log');
        source.toast('late-toast');
        """

        #expect(engine.evaluate(script, bindings: [:]) == nil)
        #expect(bridge.finished.wait(timeout: .now() + 2) == .success)
        #expect(bridge.storage.get("before") == "kept")
        #expect(bridge.storage.get("late-java") == "")
        #expect(bridge.storage.get("late-source") == "")
        #expect(bridge.storage.getLoginInfo() == "")
        #expect(bridge.storage.getLoginHeader() == "")
        #expect(bridge.effects == ["put:before"])
    }

    @Test func newEngineCannotBypassSameBridgeQuarantine() {
        let bridge = ExecutionTestBridge()
        let release = DispatchSemaphore(value: 0)
        bridge.onLog = { _ in _ = release.wait(timeout: .now() + 2) }
        let first = LegadoScriptEngine(bridge: bridge, timeout: 0.02)
        #expect(first.evaluate("java.log('hold'); 'done'", bindings: [:]) == nil)
        let second = LegadoScriptEngine(bridge: bridge, timeout: 0.03)
        let start = Date()
        #expect(second.evaluate("java.put('escape', 'bad')", bindings: [:]) == nil)
        #expect(Date().timeIntervalSince(start) < 0.5)
        #expect(bridge.storage.get("escape") == "")
        release.signal()
        #expect(bridge.finished.wait(timeout: .now() + 2) == .success)
        #expect(second.evaluate("2 + 3", bindings: [:]) as? Double == 5)
    }

    @Test func newBridgeCannotBypassSameSourceQuarantine() {
        let firstBridge = ExecutionTestBridge()
        let secondBridge = ExecutionTestBridge(key: firstBridge.key)
        let release = DispatchSemaphore(value: 0)
        firstBridge.onLog = { _ in _ = release.wait(timeout: .now() + 2) }
        let first = LegadoScriptEngine(bridge: firstBridge, timeout: 0.02)
        #expect(first.evaluate("java.log('hold')", bindings: [:]) == nil)
        let second = LegadoScriptEngine(bridge: secondBridge, timeout: 0.03)
        #expect(second.evaluate("source.put('escape', 'bad')", bindings: [:]) == nil)
        #expect(secondBridge.storage.get("escape") == "")
        release.signal()
        #expect(firstBridge.finished.wait(timeout: .now() + 2) == .success)
        #expect(second.evaluate("source.put('recovered', 'ok')", bindings: [:]) as? String == "ok")
    }

    @Test func defaultEnginesShareFiniteAdmission() {
        let bridges = (0..<12).map { _ in ExecutionTestBridge() }
        let releases = bridges.map { _ in DispatchSemaphore(value: 0) }
        for (bridge, release) in zip(bridges, releases) {
            bridge.onLog = { _ in _ = release.wait(timeout: .now() + 3) }
            let engine = LegadoScriptEngine(bridge: bridge, timeout: 0.02, maxRebuilds: 1)
            #expect(engine.evaluate("java.log('hold')", bindings: [:]) == nil)
        }
        let started = bridges.filter { $0.effects.contains("log:hold") }
        #expect(!started.isEmpty)
        #expect(started.count < bridges.count, "新 engine 必须共享有限的默认在途预算")
        releases.forEach { $0.signal() }
        for bridge in started {
            #expect(bridge.finished.wait(timeout: .now() + 2) == .success)
        }
        let healthy = LegadoScriptEngine(bridge: ExecutionTestBridge(), timeout: 0.5)
        #expect(healthy.evaluate("6 * 7", bindings: [:]) as? Double == 42)
    }

    @Test func localBudgetRemainsOccupiedUntilExecutionActuallyEnds() {
        let budget = ScriptExecutionBudget(maxInFlight: 1)
        let bridge = ExecutionTestBridge()
        let release = DispatchSemaphore(value: 0)
        bridge.onLog = { _ in _ = release.wait(timeout: .now() + 2) }
        let first = LegadoScriptEngine(bridge: bridge, timeout: 0.02, executionBudget: budget)
        #expect(first.slotGeneration == nil, "未求值不得创建 VM/队列")
        #expect(first.evaluate("java.log('hold'); java.put('late', 'bad')", bindings: [:]) == nil)
        #expect(first.slotGeneration == nil, "超时后不得预建 replacement")

        let nextBridge = ExecutionTestBridge()
        let second = LegadoScriptEngine(bridge: nextBridge, timeout: 0.03, maxRebuilds: 1, executionBudget: budget)
        let start = Date()
        #expect(second.evaluate("source.put('ran', 'bad')", bindings: [:]) == nil)
        #expect(Date().timeIntervalSince(start) < 0.5)
        #expect(second.slotGeneration == nil, "未准入不得创建 VM/队列")
        #expect(nextBridge.storage.get("ran") == "")

        release.signal()
        #expect(bridge.finished.wait(timeout: .now() + 2) == .success)
        #expect(second.evaluate("source.put('recovered', 'ok')", bindings: [:]) as? String == "ok",
                "准入拒绝不得耗尽 maxRebuilds，真正结束后须释放预算")
        #expect(bridge.storage.get("late") == "")
    }

    @Test func sameSourceCannotEscapeThroughAnotherLocalBudget() {
        let bridge = ExecutionTestBridge()
        let release = DispatchSemaphore(value: 0)
        bridge.onLog = { _ in _ = release.wait(timeout: .now() + 2) }
        let first = LegadoScriptEngine(bridge: bridge, timeout: 0.02,
                                      executionBudget: ScriptExecutionBudget(maxInFlight: 1))
        #expect(first.evaluate("source.log('hold')", bindings: [:]) == nil)
        let second = LegadoScriptEngine(bridge: ExecutionTestBridge(key: bridge.key), timeout: 0.03,
                                       executionBudget: ScriptExecutionBudget(maxInFlight: 1))
        #expect(second.evaluate("1 + 1", bindings: [:]) == nil)
        #expect(second.slotGeneration == nil)
        release.signal()
        #expect(bridge.finished.wait(timeout: .now() + 2) == .success)
        #expect(second.evaluate("1 + 1", bindings: [:]) as? Double == 2)
    }

    @Test func defaultPlaceholderKeysKeepIndependentBridgesIsolated() {
        let budget = ScriptExecutionBudget(maxInFlight: 2)
        let firstBridge = DefaultJavaSourceBridge()
        let secondBridge = DefaultJavaSourceBridge()
        let release = DispatchSemaphore(value: 0)
        firstBridge.onLog = { _ in _ = release.wait(timeout: .now() + 2) }
        let first = LegadoScriptEngine(bridge: firstBridge, timeout: 0.02, executionBudget: budget)
        #expect(first.evaluate("java.put('private', 'old'); java.log('hold')", bindings: [:]) == nil)
        let second = LegadoScriptEngine(bridge: secondBridge, timeout: 0.1, executionBudget: budget)
        #expect(second.evaluate("source.get('private') + (6 * 7)", bindings: [:]) as? String == "42")
        release.signal()
        let recovered = LegadoScriptEngine(bridge: firstBridge, timeout: 0.5, executionBudget: budget)
        #expect(recovered.evaluate("1 + 1", bindings: [:]) as? Double == 2)
    }

    @Test func normalRequestWaitsWithinItsBudgetAndRecovers() {
        let budget = ScriptExecutionBudget(maxInFlight: 1)
        let bridge = ExecutionTestBridge()
        let release = DispatchSemaphore(value: 0)
        bridge.onLog = { _ in _ = release.wait(timeout: .now() + 2) }
        let first = LegadoScriptEngine(bridge: bridge, timeout: 0.02, executionBudget: budget)
        #expect(first.evaluate("java.log('hold')", bindings: [:]) == nil)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { release.signal() }
        let second = LegadoScriptEngine(bridge: bridge, timeout: 0.5, executionBudget: budget)
        #expect(second.evaluate("40 + 2", bindings: [:]) as? Double == 42)
    }

    @Test func expiredAdmissionDeadlinesReturnWithoutOverflow() {
        let budget = ScriptExecutionBudget(maxInFlight: 1)
        let owner = ExecutionTestBridge()
        let lease = budget.acquire(bridge: owner, sourceKey: owner.key, until: .now() + 1)
        #expect(lease != nil)
        defer { lease?.finish() }
        let waiting = ExecutionTestBridge()
        for _ in 0..<500 {
            #expect(budget.acquire(bridge: waiting, sourceKey: waiting.key,
                                   until: .now() + .nanoseconds(100)) == nil)
        }
    }

    @Test func importedScriptSharesOuterScope() {
        let bridge = ExecutionTestBridge()
        bridge.onFetchScript = {
            "var end = Date.now() + 150; while (Date.now() < end) {}; source.put('imported', 'bad')"
        }
        let engine = LegadoScriptEngine(bridge: bridge, timeout: 0.02,
                                       executionBudget: ScriptExecutionBudget(maxInFlight: 1))
        #expect(engine.evaluate("java.importScript('helper.js')", bindings: [:]) == nil)
        #expect(bridge.finished.wait(timeout: .now() + 2) == .success)
        #expect(bridge.storage.get("imported") == "")
        #expect(bridge.effects == ["importScript"])
    }

    @Test func importScriptRechecksDeadlineAfterFetching() {
        let bridge = ExecutionTestBridge()
        let release = DispatchSemaphore(value: 0)
        bridge.onFetchScript = {
            _ = release.wait(timeout: .now() + 2)
            return "var end = Date.now() + 500; while (Date.now() < end) {}"
        }
        let engine = LegadoScriptEngine(bridge: bridge, timeout: 0.02)
        #expect(engine.evaluate("java.importScript('helper.js')", bindings: [:]) == nil)
        release.signal()
        let finished = bridge.finished.wait(timeout: .now() + 0.2)
        #expect(finished == .success, "超时后不应继续执行刚取回的脚本")
        if finished != .success {
            _ = bridge.finished.wait(timeout: .now() + 2)
        }
    }

    @Test func timedOutAjaxCancelsPendingRequest() {
        let probe = ExecutionRequestProbe()
        ExecutionPendingProtocol.probe = probe
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ExecutionPendingProtocol.self]
        let session = URLSession(configuration: configuration)
        defer {
            session.invalidateAndCancel()
            ExecutionPendingProtocol.probe = nil
        }
        let bridge = DefaultJavaSourceBridge(key: UUID().uuidString, client: HttpClient(session: session))
        let engine = LegadoScriptEngine(bridge: bridge, timeout: 0.1)
        #expect(engine.evaluate("java.ajax('https://execution.test/pending')", bindings: [:]) == nil)
        #expect(probe.started.wait(timeout: .now() + 1) == .success)
        #expect(probe.stopped.wait(timeout: .now() + 0.5) == .success,
                "原生网络任务应随执行作用域失效而取消")
    }

    @Test func normalBridgeAliasesLibrariesAndConnectKeepWorking() {
        let bridge = ExecutionTestBridge()
        bridge.onFetchScript = { "function helper(value) { return '[' + value + ']'; }" }
        let engine = LegadoScriptEngine(bridge: bridge)
        #expect(engine.evaluate("var savedPut = source.put; source.header = 'custom'; java.importScript('helper.js'); helper('a')",
                                bindings: [:]) as? String == "[a]")
        #expect(engine.evaluate("savedPut('key', 'value'); source.header + '|' + helper(java.get('key'))",
                                bindings: [:]) as? String == "custom|[value]")
        #expect(engine.evaluate("var res = java.connect('https://execution.test/result', '{}'); [res.body(), res.code, res.url].join('|')",
                                bindings: [:]) as? String == "body|200|https://execution.test/result")
    }

    @Test func concurrentCallsOnOneEngineRemainUsable() async {
        let engine = LegadoScriptEngine(bridge: ExecutionTestBridge(), timeout: 0.5, maxRebuilds: 1,
                                       executionBudget: ScriptExecutionBudget(maxInFlight: 2))
        await withTaskGroup(of: Double?.self) { group in
            for _ in 0..<8 {
                group.addTask { engine.evaluate("6 * 7", bindings: [:]) as? Double }
            }
            for await value in group { #expect(value == 42) }
        }
        #expect(engine.evaluate("1 + 1", bindings: [:]) as? Double == 2)
    }
}

private final class ExecutionRequestProbe {
    let started = DispatchSemaphore(value: 0)
    let stopped = DispatchSemaphore(value: 0)
}

private final class ExecutionPendingProtocol: URLProtocol {
    static var probe: ExecutionRequestProbe?
    private var requestProbe: ExecutionRequestProbe?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        requestProbe = Self.probe
        requestProbe?.started.signal()
    }
    override func stopLoading() { requestProbe?.stopped.signal() }
}

private final class ExecutionTestBridge: JavaSourceBridge {
    let storage: DefaultJavaSourceBridge
    var key: String { storage.key }
    let finished = DispatchSemaphore(value: 0)
    var onLog: ((String) -> Void)?
    var onFetchScript: (() -> String)?
    private let lock = NSLock()
    private var recordedEffects: [String] = []

    init(key: String = UUID().uuidString) {
        storage = DefaultJavaSourceBridge(key: key)
    }

    var effects: [String] {
        lock.lock()
        defer { lock.unlock() }
        return recordedEffects
    }

    private func record(_ effect: String) {
        lock.lock()
        recordedEffects.append(effect)
        lock.unlock()
    }

    func endEvaluation() { finished.signal() }
    func put(_ key: String, _ value: String) -> String {
        record("put:\(key)")
        return storage.put(key, value)
    }
    func get(_ key: String) -> String { record("get"); return storage.get(key) }
    func ajax(_ url: String) -> String { record("ajax"); return "body" }
    func connect(_ url: String, _ headers: String?) -> StrResponse {
        record("connect")
        return StrResponse(url: url, body: "body", code: 200)
    }
    func fetchScript(_ path: String) -> String {
        record("importScript")
        return onFetchScript?() ?? "source.put('imported', 'bad')"
    }
    func log(_ message: String) { record("log:\(message)"); onLog?(message) }
    func toast(_ message: String) { record("toast") }
    func base64Encode(_ str: String) -> String { storage.base64Encode(str) }
    func base64Decode(_ str: String) -> String { storage.base64Decode(str) }
    func md5Encode(_ str: String) -> String { storage.md5Encode(str) }
    func randomUUID() -> String { storage.randomUUID() }
    func getCookie(_ tag: String) -> String? { record("cookie"); return storage.getCookie(tag) }
    func getLoginInfo() -> String { record("getLoginInfo"); return storage.getLoginInfo() }
    func putLoginInfo(_ info: String) { record("loginInfo"); storage.putLoginInfo(info) }
    func getLoginHeader() -> String { record("getLoginHeader"); return storage.getLoginHeader() }
    func putLoginHeader(_ header: String) { record("loginHeader"); storage.putLoginHeader(header) }
}
