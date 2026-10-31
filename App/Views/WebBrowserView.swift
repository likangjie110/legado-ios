import LegadoCore
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - 内置浏览器（等价 Android WebViewActivity）

/// 内置浏览器 Cloudflare 挑战流程状态（4.1 合规处理：仅提示等待/手动完成，不做自动绕过）。
private enum CFChallengePhase: Equatable {
    /// 无挑战，隐藏提示
    case none
    /// 已命中挑战，等待页面 JS 自动通过
    case waiting
    /// 等待超时仍未通过，提示用户手动完成
    case manual
}

/// 内置浏览器：地址栏 + WKWebView（B15-d 图片保存 / 下载监听 + 4.1 CF 挑战合规提示）
struct WebBrowserView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var address = WebBrowserView.initialAddress()
    @State private var loadToken = 0
    /// 当前 WebView 实际加载的 URL（工具栏「保存图片」用）
    @State private var currentURL: URL?
    /// 保存/下载结果提示
    @State private var toastMessage: String?
    /// CF 挑战流程状态（驱动顶部非阻塞横幅）
    @State private var cfPhase: CFChallengePhase = .none
    /// 命中挑战且当前使用了与默认不同的自定义 UA → 显示尾部警告（不自动改 UA）
    @State private var cfCustomUAHint = false

    /// 初始地址：UI 测试（-uitest-browser-cf）时直接打开本地 mock 挑战页（file://），否则默认搜索引擎。
    private static func initialAddress() -> String {
        if ProcessInfo.processInfo.arguments.contains("-uitest-browser-cf"),
            let url = Bundle.main.url(forResource: "mock-cf-challenge", withExtension: "html")
        {
            return url.absoluteString
        }
        return "https://www.bing.com"
    }

    /// 处理 CF 挑战流程回调：更新横幅，并判断是否提示「自定义 UA 可能导致验证失败」。
    private func handleCFPhase(_ phase: CFChallengePhase) {
        cfPhase = phase
        if phase != .none {
            let ua = UserDefaults.standard.string(forKey: "http_user_agent") ?? ""
            cfCustomUAHint = !ua.isEmpty
        } else {
            cfCustomUAHint = false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("输入网址", text: $address)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { go() }
                Button("前往") { go() }
                    .buttonStyle(.bordered)
            }
            .padding(8)
            Divider()
            WebBrowserWebView(
                address: address,
                loadToken: loadToken,
                currentURL: $currentURL,
                client: container.httpClient,
                onToast: { toastMessage = $0 },
                onCFPhase: { handleCFPhase($0) }
            )
            .ignoresSafeArea(edges: .bottom)
            .overlay(alignment: .top) {
                if cfPhase != .none {
                    CFChallengeBanner(phase: cfPhase, customUAHint: cfCustomUAHint)
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                }
            }
        }
        .navigationTitle("内置浏览器")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    saveCurrentImage()
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .accessibilityLabel("保存图片")
            }
        }
        .toast(toastMessage)
    }

    private func go() {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        // 便捷：把无协议/无路径/无扩展名的裸资源名解析为 bundle 内同名 .html（本地页/UI 测试用）。
        if let assetURL = bundleHTMLURL(for: text) {
            address = assetURL.absoluteString
            loadToken += 1
            return
        }
        // 既有行为：非 http(s)/file 前缀补 https。保留 file:// 以支持本地页加载。
        if !text.hasPrefix("http://") && !text.hasPrefix("https://") && !text.hasPrefix("file://") {
            address = "https://" + text
        }
        loadToken += 1
    }

    /// 未带协议、路径、扩展名的裸字符串 → bundle 内同名 .html URL（无同名文件返回 nil）。
    private func bundleHTMLURL(for name: String) -> URL? {
        guard !name.isEmpty, !name.contains("://"), !name.contains("/"), !name.contains(".") else { return nil }
        return Bundle.main.url(forResource: name, withExtension: "html")
    }

    /// B15-d：工具栏「保存图片」—— 拉取当前页面 URL 字节，图片存相册（降级 Documents）。
    private func saveCurrentImage() {
        guard let url = currentURL else {
            toastMessage = String(localized: "当前页面暂无地址可保存")
            return
        }
        Task {
            do {
                let (data, code) = try await container.httpClient.rawData(url: url.absoluteString)
                guard (200...299).contains(code), !data.isEmpty else {
                    DispatchQueue.main.async { self.toastMessage = String(localized: "拉取失败（HTTP \(code)）") }
                    return
                }
                guard UIImage(data: data) != nil else {
                    DispatchQueue.main.async { self.toastMessage = String(localized: "当前页面不是图片，未保存") }
                    return
                }
                await BrowserMediaSaver.save(
                    data: data,
                    fileName: url.lastPathComponent,
                    mimeType: "image/*",
                    onToast: { toastMessage = $0 }
                )
            } catch {
                DispatchQueue.main.async { self.toastMessage = String(localized: "保存失败：\(error.localizedDescription)") }
            }
        }
    }
}

/// 内置浏览器 CF 挑战顶部非阻塞横幅（4.1）：等待 JS 自动通过 / 超时提示手动完成；自定义 UA 时追加尾部警告。
private struct CFChallengeBanner: View {
    let phase: CFChallengePhase
    let customUAHint: Bool

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                if phase == .waiting {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                }
                Image(systemName: "shield.lefthalf.filled")
                    .foregroundStyle(.white)
                Text(
                    phase == .waiting
                        ? String(localized: "站点验证中，请稍候…")
                        : String(localized: "请手动完成站点验证")
                )
                .font(.subheadline)
                .foregroundStyle(.white)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.orange.opacity(0.92), in: Capsule())
            // 非阻塞：不拦截触摸，页面仍可交互
            .allowsHitTesting(false)

            if customUAHint {
                Text(String(localized: "自定义 UA 可能导致验证失败"))
                    .font(.caption2)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.55), in: Capsule())
                    .allowsHitTesting(false)
            }
        }
    }
}

/// WKWebView 包装（B15-d：图片保存按钮数据来源 + 下载监听 + 4.1 CF 挑战检测）
private struct WebBrowserWebView: UIViewRepresentable {
    let address: String
    let loadToken: Int
    @Binding var currentURL: URL?
    let client: HttpClient
    let onToast: (String) -> Void
    let onCFPhase: (CFChallengePhase) -> Void

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        // B15：内置浏览器沿用全局 UA 设置（http_user_agent）。
        // B15-c header PoC：WKWebView 无法用 WKURLSchemeHandler 拦截 http/https，注入自定义 header 需
        // 自定义 scheme + 整站 URL 重写（破坏相对路径/JS/CORS），风险高故不强行合入，保留 customUserAgent 即可。
        if let ua = UserDefaults.standard.string(forKey: "http_user_agent"), !ua.isEmpty {
            view.customUserAgent = ua
        }
        view.navigationDelegate = context.coordinator
        context.coordinator.webView = view
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.webView = uiView
        if let url = URL(string: address), uiView.url?.absoluteString != address {
            uiView.load(URLRequest(url: url))
        }
    }

    func makeCoordinator() -> Coordinator {
        let binding = $currentURL
        return Coordinator(
            client: client, onToast: onToast,
            onURLChange: { url in
                binding.wrappedValue = url
            }, onCFPhase: onCFPhase)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let client: HttpClient
        private let onToast: (String) -> Void
        private let onURLChange: (URL?) -> Void
        private let onCFPhase: (CFChallengePhase) -> Void
        /// 供 CF 挑战复发检查使用（weak 避免 WebView ↔ Coordinator 循环引用）
        weak var webView: WKWebView?

        /// CF 挑战复发检查定时器（侦测自动通过/手动完成）
        private var challengeTimer: Timer?
        /// 首次命中挑战的时间（用于等待超时阈值）
        private var challengeDetectedAt: Date?
        /// 等待超时后提示「手动完成」的阈值（秒）
        private let cfManualThreshold: TimeInterval = 8
        /// 挑战存在时的复发检查间隔（秒）
        private let cfRecheckInterval: TimeInterval = 4
        /// 自动复查时长上限（秒）：超过则停止轮询，保留当前提示（避免永久后台检查）
        private let cfMaxRecheckDuration: TimeInterval = 60

        init(
            client: HttpClient, onToast: @escaping (String) -> Void,
            onURLChange: @escaping (URL?) -> Void, onCFPhase: @escaping (CFChallengePhase) -> Void
        ) {
            self.client = client
            self.onToast = onToast
            self.onURLChange = onURLChange
            self.onCFPhase = onCFPhase
        }

        deinit {
            challengeTimer?.invalidate()
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onURLChange(webView.url)
            self.webView = webView
            // 4.1 CF 挑战合规检测：命中 → 等待 JS 自动通过；超时未过 → 提示手动完成；标记消失 → 隐藏。
            checkCFChallenge(on: webView)
        }

        // MARK: - CF 挑战合规检测（仅检测与提示，不做自动绕过）

        /// 取页面完整 HTML 并判定是否命中 CF 挑战标记，据此更新横幅状态与复发检查。
        private func checkCFChallenge(on webView: WKWebView) {
            webView.evaluateJavaScript("document.documentElement ? document.documentElement.outerHTML : ''") { [weak self] result, _ in
                guard let self else { return }
                let html = (result as? String) ?? ""
                let title = webView.title ?? ""
                let detected = CFChallengeDetector.detect(title: title, html: html)
                if detected {
                    if self.challengeDetectedAt == nil {
                        self.challengeDetectedAt = Date()
                    }
                    let elapsed = Date().timeIntervalSince(self.challengeDetectedAt!)
                    let phase: CFChallengePhase = elapsed >= self.cfManualThreshold ? .manual : .waiting
                    self.reportCFPhase(phase)
                    self.ensureCFRecheck()
                } else {
                    self.challengeDetectedAt = nil
                    self.reportCFPhase(.none)
                    self.stopCFRecheck()
                }
            }
        }

        /// 主线程回传挑战阶段到 SwiftUI（更新非阻塞横幅）。
        private func reportCFPhase(_ phase: CFChallengePhase) {
            DispatchQueue.main.async { [self] in
                self.onCFPhase(phase)
            }
        }

        /// 挑战存在时确保复发检查定时器已启动；超过自动复查上限则不再轮询。
        private func ensureCFRecheck() {
            guard challengeTimer == nil else { return }
            if let start = challengeDetectedAt, Date().timeIntervalSince(start) >= cfMaxRecheckDuration {
                return
            }
            let timer = Timer.scheduledTimer(withTimeInterval: cfRecheckInterval, repeats: true) { [weak self] _ in
                guard let self else { return }
                if let start = self.challengeDetectedAt,
                    Date().timeIntervalSince(start) >= self.cfMaxRecheckDuration
                {
                    self.stopCFRecheck()
                    return
                }
                if let wv = self.webView {
                    self.checkCFChallenge(on: wv)
                }
            }
            challengeTimer = timer
        }

        /// 停止复发检查定时器。
        private func stopCFRecheck() {
            challengeTimer?.invalidate()
            challengeTimer = nil
        }

        /// B15-d 下载监听：WebKit 无法内联显示的类型（mimeType 不能 show）→ 取消导航，由应用层拉取保存（图片存相册、其余存 Documents）。
        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
        ) {
            let mime = navigationResponse.response.mimeType ?? ""
            if !navigationResponse.canShowMIMEType, let url = navigationResponse.response.url, BrowserMediaSaver.isDownloadable(mime) {
                decisionHandler(.cancel)
                Task {
                    await download(url: url, mime: mime)
                }
            } else {
                decisionHandler(.allow)
            }
        }

        /// 应用层拉取并保存（图片存相册，非图片存 Documents）。
        private func download(url: URL, mime: String) async {
            do {
                let (data, code) = try await client.rawData(url: url.absoluteString)
                guard (200...299).contains(code), !data.isEmpty else {
                    DispatchQueue.main.async { self.onToast(String(localized: "下载失败（HTTP \(code)）")) }
                    return
                }
                await BrowserMediaSaver.save(
                    data: data,
                    fileName: url.lastPathComponent,
                    mimeType: mime,
                    onToast: onToast
                )
            } catch {
                DispatchQueue.main.async { self.onToast(String(localized: "下载失败：\(error.localizedDescription)")) }
            }
        }
    }
}

/// B15-d：浏览器媒体保存 —— 图片存相册（权限受限/失败降级 Documents），非图片存 Documents。
/// toast 统一经主队列回调以安全更新 SwiftUI @State。
/// 4.5 复用：RSS 正文长按保存图片也走本保存器。
enum BrowserMediaSaver {
    static func save(data: Data, fileName: String, mimeType: String?, onToast: @escaping (String) -> Void) async {
        let isImage = mimeType?.hasPrefix("image/") == true || UIImage(data: data) != nil
        if isImage, let image = UIImage(data: data) {
            await saveImage(image, data: data, fileName: fileName, onToast: onToast)
        } else {
            saveFile(data: data, fileName: fileName, onToast: onToast)
        }
    }

    private static func saveImage(
        _ image: UIImage, data: Data, fileName: String, onToast: @escaping (String) -> Void
    ) async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        // 相册权限未授权（含模拟器受限/拒绝）→ 降级存 Documents 并提示路径
        guard status == .authorized else {
            saveFile(data: data, fileName: fileName, isPhotoFallback: true, onToast: onToast)
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
            DispatchQueue.main.async { onToast(String(localized: "已保存图片到相册")) }
        } catch {
            saveFile(data: data, fileName: fileName, isPhotoFallback: true, onToast: onToast)
        }
    }

    private static func saveFile(data: Data, fileName: String, isPhotoFallback: Bool = false, onToast: @escaping (String) -> Void) {
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            DispatchQueue.main.async { onToast(String(localized: "保存失败：无法访问 Documents")) }
            return
        }
        let name = fileName.isEmpty ? "download_\(Int(Date().timeIntervalSince1970))" : fileName
        let dest = dir.appendingPathComponent(name)
        do {
            try data.write(to: dest)
            if isPhotoFallback {
                DispatchQueue.main.async { onToast(String(localized: "相册不可用，已存 Documents/\(name)")) }
            } else {
                DispatchQueue.main.async { onToast(String(localized: "已下载到 Documents/\(name)")) }
            }
        } catch {
            DispatchQueue.main.async { onToast(String(localized: "保存失败：\(error.localizedDescription)")) }
        }
    }

    static func isDownloadable(_ mime: String) -> Bool {
        let m = mime.lowercased()
        if m.isEmpty { return false }
        // 排除 HTML/文本/可内联显示的页面类型，只把明确可下载的类型当下载处理
        if m.contains("html") || m.contains("text") || m == "application/xml" || m.contains("json") {
            return false
        }
        return true
    }
}
