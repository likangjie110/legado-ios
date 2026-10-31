import LegadoCore
import SwiftUI
import UIKit
import WebKit

// MARK: - RSS 正文 WebView（P1-3 / 4.5 增强）

/// WKWebView 包装：渲染 RSS 正文 HTML（html 变化时重新加载）。
/// 4.5 增强：① 导航级 URL 黑白名单拦截 ② 子资源黑白名单（`WKContentRuleList`）
/// ③ 全屏/内联视频 ④ 长按图片保存到相册。
struct RSSArticleWebView: UIViewRepresentable {
    let html: String
    var onToast: ((String) -> Void)?

    func makeUIView(context: Context) -> WKWebView {
        // 4.5 视频：允许内联播放 + 画中画（播放时系统默认可全屏）
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: config)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.navigationDelegate = context.coordinator
        context.coordinator.webView = view
        context.coordinator.onToast = onToast
        // 4.5 长按保存图片
        let longPress = UILongPressGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleLongPress(_:))
        )
        longPress.minimumPressDuration = 0.5
        view.addGestureRecognizer(longPress)
        // 子资源规则列表：编译在首次加载前完成（失败/超时只降级为导航级过滤）
        context.coordinator.prepareContentRules(for: view)
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.webView = uiView
        context.coordinator.onToast = onToast
        context.coordinator.requestLoad(html)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, WKNavigationDelegate {
        /// 规则列表编译兜底超时：超过后先渲染正文，避免白屏。
        private static let contentRuleTimeout: UInt64 = 2_000_000_000

        weak var webView: WKWebView?
        var onToast: ((String) -> Void)?
        private var lastHTML: String?
        /// 规则列表就绪前先挂起正文 HTML，防止首屏子资源绕过过滤。
        private var pendingHTML: String?
        private var contentRulesSettled = false

        /// 4.5 黑白名单配置（UserDefaults，换行分隔）。
        private var filterConfig: RssUrlFilter.Config {
            RssUrlFilter.Config.parse(
                allowlistText: UserDefaults.standard.string(forKey: "rss_url_allowlist") ?? "",
                blocklistText: UserDefaults.standard.string(forKey: "rss_url_blocklist") ?? ""
            )
        }

        /// 编译并注入子资源规则列表（`WKUserContentController.add`）。
        /// 无规则 / 编译失败 / 超时都只降级为导航级过滤，正文照常渲染。
        func prepareContentRules(for view: WKWebView) {
            guard let json = RssContentRuleList.json(config: filterConfig) else {
                settleContentRules()
                return
            }
            let identifier = RssContentRuleList.identifier(json: json)
            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: identifier,
                encodedContentRuleList: json
            ) { [weak self, weak view] list, _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if let list { view?.configuration.userContentController.add(list) }
                    self.settleContentRules()
                }
            }
            // 兜底：编译回调异常缓慢时不无限等待（此时子资源不过滤，导航级过滤仍生效）
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: Self.contentRuleTimeout)
                DispatchQueue.main.async { self?.settleContentRules() }
            }
        }

        /// 正文加载入口：规则列表就绪后立即加载，否则暂存等待。
        func requestLoad(_ html: String) {
            pendingHTML = html
            loadIfReady()
        }

        private func settleContentRules() {
            guard !contentRulesSettled else { return }
            contentRulesSettled = true
            loadIfReady()
        }

        private func loadIfReady() {
            guard contentRulesSettled, let view = webView else { return }
            guard let html = pendingHTML, html != lastHTML else {
                pendingHTML = nil
                return
            }
            pendingHTML = nil
            lastHTML = html
            view.loadHTMLString(html, baseURL: nil)
        }

        /// 4.5 黑白名单：拦截主/子框架导航（链接跳转）。子资源由规则列表覆盖。
        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if let url = navigationAction.request.url,
                let scheme = url.scheme?.lowercased(),
                scheme == "http" || scheme == "https"
            {
                if !RssUrlFilter.shouldAllow(url: url, config: filterConfig) {
                    let host = url.host ?? ""
                    DispatchQueue.main.async { self.onToast?(String(format: String(localized: "已拦截 %@"), host)) }
                    decisionHandler(.cancel)
                    return
                }
            }
            decisionHandler(.allow)
        }

        /// 4.5 长按：定位长按点下方最近的 `<img>` 并保存到相册。
        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, let view = gesture.view as? WKWebView else { return }
            let point = gesture.location(in: view)
            let js = "document.elementFromPoint(\(point.x), \(point.y))?.closest('img')?.src || ''"
            view.evaluateJavaScript(js) { [weak self] result, _ in
                guard let self else { return }
                guard let src = result as? String, !src.isEmpty, let url = URL(string: src),
                    let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https"
                else {
                    DispatchQueue.main.async { self.onToast?(String(localized: "当前不是图片，未保存")) }
                    return
                }
                self.downloadAndSave(url)
            }
        }

        private func downloadAndSave(_ url: URL) {
            Task {
                do {
                    let (data, response) = try await URLSession.shared.data(from: url)
                    let mime = response.mimeType ?? ""
                    // 长按只保存图片；非图片提示
                    guard mime.hasPrefix("image/") || UIImage(data: data) != nil else {
                        DispatchQueue.main.async { self.onToast?(String(localized: "当前不是图片，未保存")) }
                        return
                    }
                    await BrowserMediaSaver.save(
                        data: data,
                        fileName: url.lastPathComponent,
                        mimeType: mime,
                        onToast: { msg in
                            DispatchQueue.main.async { self.onToast?(msg) }
                        }
                    )
                } catch {
                    DispatchQueue.main.async { self.onToast?(String(format: String(localized: "保存失败：%@"), error.localizedDescription)) }
                }
            }
        }
    }
}
