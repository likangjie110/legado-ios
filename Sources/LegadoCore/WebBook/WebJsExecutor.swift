import Foundation

/// webJs 执行器（Android `BackstageWebView` 等价）：在 webView 加载 html 后执行 JS，返回页面文本。
public protocol WebJsExecutor {
    func execute(html: String, url: String?, js: String, headers: [String: String]) async throws -> String
}

#if canImport(WebKit)
import WebKit

/// WKWebView 实现（App 内使用；macOS/iOS 均可编译）
@MainActor
public final class WKWebViewJsExecutor: NSObject, WebJsExecutor, WKNavigationDelegate {
    private var webView: WKWebView?

    public override init() {
        super.init()
    }

    public func execute(html: String, url: String?, js: String, headers: [String: String]) async throws -> String {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 375, height: 800), configuration: config)
        view.navigationDelegate = self
        self.webView = view
        let baseURL = url.flatMap { URL(string: $0) }
        view.loadHTMLString(html, baseURL: baseURL)
        // 等待页面加载与 JS 执行（v1 固定延迟；生产可监听 didFinish 回调）
        try await Task.sleep(nanoseconds: 1_500_000_000)
        let result = try await view.evaluateJavaScript(js)
        self.webView = nil
        return "\(result ?? "")"
    }
}
#endif
