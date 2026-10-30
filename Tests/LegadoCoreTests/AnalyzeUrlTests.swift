import Testing
import Foundation
@testable import LegadoCore

/// 录制型 JS 执行器：捕获 bindings，不真正执行 JS（用于断言引擎收到的绑定）
private final class RecordingExecutor: JSScriptExecutor {
    var captured: [String: Any] = [:]
    var result: Any?
    func evaluate(_ script: String, bindings: [String: Any]) -> Any? {
        captured = bindings
        return result
    }
}

/// 回归：AnalyzeUrl.evalJS 必须注入 baseUrl。
/// 场景：书源 searchUrl 以 `@js:`/`<js>` 前缀或 `{{js:}}` 内嵌引用 baseUrl（如起点中文
/// `@js:url=baseUrl+"/so/{{key}}.html"`），这些 JS 在 analyzeUrl() 之前求值，
/// 必须回退到构造参数 baseUrl（书源地址），否则抛 ReferenceError: Can't find variable: baseUrl。
struct AnalyzeUrlBaseUrlTests {

    @Test func jsPrefixBindsConstructorBaseUrl() {
        let recorder = RecordingExecutor()
        recorder.result = "https://book.example.com/so/x.html"
        let analyzeUrl = AnalyzeUrl(
            mUrl: "@js:baseUrl + \"/so/x.html\"",
            baseUrl: "https://book.example.com",
            source: nil,
            engine: recorder,
            client: HttpClient()
        )
        analyzeUrl.initUrl()
        #expect(recorder.captured["baseUrl"] as? String == "https://book.example.com")
        #expect(analyzeUrl.url == "https://book.example.com/so/x.html")
    }

    @Test func inlineJsBindsConstructorBaseUrl() {
        let recorder = RecordingExecutor()
        recorder.result = "https://book.example.com"
        let analyzeUrl = AnalyzeUrl(
            mUrl: "{{js:baseUrl}}/so/x.html",
            baseUrl: "https://book.example.com",
            source: nil,
            engine: recorder,
            client: HttpClient()
        )
        analyzeUrl.initUrl()
        #expect(recorder.captured["baseUrl"] as? String == "https://book.example.com")
    }

    @Test func realEngineEvaluatesBaseUrlInSearchUrl() {
        let bridge = DefaultJavaSourceBridge()
        let engine = LegadoScriptEngine(bridge: bridge)
        let analyzeUrl = AnalyzeUrl(
            mUrl: "@js:baseUrl + \"/so/x.html\"",
            key: "斗破苍穹",
            baseUrl: "https://book.example.com",
            source: bridge,
            engine: engine,
            client: HttpClient()
        )
        analyzeUrl.initUrl()
        // 修复前：baseUrl 未绑定 → ReferenceError → 求值为空 → url 退化为书源地址本身
        // 修复后：完整拼出搜索地址
        #expect(analyzeUrl.url == "https://book.example.com/so/x.html")
    }
}
