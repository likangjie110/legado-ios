import LegadoCore
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - 书源登录（等价 Android SourceLoginActivity）

/// 书源登录：加载 loginUrl（真实登录页，含图形验证码由用户输入），登录后抓取 Cookie 持久化。
/// - 抓取方案：优先 `WKHTTPCookieStore`（可取 HttpOnly），兜底 `evaluateJavaScript("document.cookie")`，
///   经 `CookieJar` 按书源域过滤并序列化为 `"name=value; name2=value2"`，存到 cookies 表（key=书源 URL），
///   `WebBook` 请求经 `cookieProvider` 自动注入。
/// - 书源无 loginUrl 时回退手动 Cookie 模式（保留 mock 验证码回环仅作演示兜底）。
/// - 若配置了 loginCheckJs，页面加载完成且判定登录成功时自动触发抓取。
struct SourceLoginView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var sources: [BookSource] = []
    @State private var selectedURL: String?
    @State private var username = ""
    @State private var password = ""
    @State private var code = ""
    @State private var cookie = ""
    @State private var message: String?
    // 验证码演示回环（mock 源）：图片/答案在弹窗前一次性生成
    @State private var showCaptcha = false
    @State private var captchaImage: UIImage?
    @State private var captchaAnswer = ""
    @State private var toastMessage: String?
    // 登录页 WebView 引用（供 document.cookie 兜底抓取）
    @State private var loginWebView: WKWebView?

    var body: some View {
        Form {
            Section("书源") {
                Picker("选择书源", selection: $selectedURL) {
                    ForEach(sources, id: \.bookSourceUrl) { source in
                        Text(source.bookSourceName).tag(Optional(source.bookSourceUrl))
                    }
                }
            }
            if let source = selectedSource {
                if hasLoginPage(source) {
                    Section("登录页面") {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8).fill(Color(.secondarySystemBackground))
                            LoginWebViewContainer(
                                url: loginURL(for: source),
                                loginCheckJs: source.loginCheckJs,
                                onLoginDetected: { captureCookies() },
                                webView: $loginWebView
                            )
                        }
                        .frame(height: 320)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    Section {
                        Button("完成登录（抓取 Cookie）") { captureCookies() }
                    } footer: {
                        Text("在网页中完成登录（含验证码）后，点击此按钮抓取并持久化 Cookie。若书源配置了 loginCheckJs，登录成功时会自动触发。")
                    }
                } else {
                    Section("登录地址") {
                        Text(source.loginUrl ?? String(localized: "（未配置登录地址）"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            Section("账号") {
                TextField("用户名", text: $username)
                    .textInputAutocapitalization(.never)
                SecureField("密码", text: $password)
                TextField("验证码（可选）", text: $code)
                    .textInputAutocapitalization(.never)
            }
            Section {
                TextField("登录后从浏览器复制的 Cookie（可选）", text: $cookie)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("Cookie")
            } footer: {
                Text("保存后该书源的请求会自动携带 Cookie；清空并保存可清除。")
            }
            Section {
                Button("保存登录信息") { login() }
                Button("清除登录信息", role: .destructive) { clear() }
                if hasLoginPageSelected {
                    Button("清除设备登录态") { clearDeviceCookies() }
                }
            }
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .listTransparentBackground()
        .navigationTitle("书源登录")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // 演示/接入点：本地 mock 验证码回环，与真实源验证码不同
                Button("测试验证码") { presentMockCaptcha() }
            }
        }
        .task {
            sources = (try? container.sources.allSources()) ?? []
            selectedURL = sources.first?.bookSourceUrl
            loadCookie()
        }
        .onChange(of: selectedURL) { _ in loadCookie() }
        .sheet(isPresented: $showCaptcha) {
            VerificationCodeView(
                image: captchaImage,
                onSubmit: submitCaptcha,
                onCancel: { showCaptcha = false })
        }
        .toast(toastMessage)
    }

    /// 打开验证码弹窗并生成 mock 验证码（图片 + 答案）
    private func presentMockCaptcha() {
        let mock = VerificationCodeView.mockCaptcha()
        captchaImage = mock.image
        captchaAnswer = mock.answer
        showCaptcha = true
    }

    /// mock 校验回环：输入 == 答案 → 通过，否则失败
    private func submitCaptcha(_ input: String) {
        if input == captchaAnswer {
            toastMessage = String(localized: "验证通过")
        } else {
            toastMessage = String(localized: "验证失败，请重试")
        }
        showCaptcha = false
    }

    private var selectedSource: BookSource? {
        sources.first { $0.bookSourceUrl == selectedURL }
    }

    /// 预填已存 Cookie
    private func loadCookie() {
        guard let url = selectedURL else { return }
        cookie = (try? container.cache.getCookie(url: url)) ?? ""
    }

    /// 是否展示登录页 WebView（书源配置了 loginUrl）
    private var hasLoginPageSelected: Bool {
        selectedSource.map { hasLoginPage($0) } ?? false
    }

    private func hasLoginPage(_ source: BookSource) -> Bool {
        !(source.loginUrl ?? "").isEmpty
    }

    private func loginURL(for source: BookSource) -> URL? {
        guard let s = source.loginUrl, !s.isEmpty else { return nil }
        return URL(string: s)
    }

    private func login() {
        guard let source = selectedSource else { return }
        let bridge = SourceBridgeRegistry.bridge(for: source.bookSourceUrl, client: container.httpClient)
        let info = [
            "username": username,
            "password": password,
            "code": code,
            "url": source.loginUrl ?? "",
        ]
        if let data = try? JSONSerialization.data(withJSONObject: info) {
            bridge.putLoginInfo(String(data: data, encoding: .utf8) ?? "")
        }
        // 常见 header 生成：Basic 认证
        if !username.isEmpty {
            let raw = "\(username):\(password)"
            let basic = "Basic \(Data(raw.utf8).base64EncodedString())"
            bridge.putLoginHeader("{\"Authorization\":\"\(basic)\"}")
        }
        // Cookie 持久化（WebBook 请求注入）
        saveCookieToSource(cookie, source: source)
    }

    private func clear() {
        guard let source = selectedSource else { return }
        try? container.cache.deleteCookie(url: source.bookSourceUrl)
        cookie = ""
        let bridge = SourceBridgeRegistry.bridge(for: source.bookSourceUrl, client: container.httpClient)
        bridge.putLoginInfo("")
        bridge.putLoginHeader("")
        message = String(localized: "已清除登录信息")
    }

    /// 把 Cookie 写到 cookies 表（key=书源 URL），并回填输入框与提示。
    /// `captured=true` 表示来自网页抓取（提示与手动保存区分）。
    private func saveCookieToSource(_ jar: String, source: BookSource, captured: Bool = false) {
        let trimmed = jar.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try? container.cache.deleteCookie(url: source.bookSourceUrl)
        } else {
            try? container.cache.saveCookie(url: source.bookSourceUrl, cookie: trimmed)
        }
        cookie = trimmed
        if captured {
            message =
                trimmed.isEmpty
                ? String(localized: "已保存登录信息（未设置 Cookie）")
                : String(localized: "已保存登录信息（已从网页抓取 Cookie）")
        } else {
            message =
                trimmed.isEmpty
                ? String(localized: "已保存登录信息（未设置 Cookie）")
                : String(localized: "已保存登录信息（Cookie 已持久化，请求自动携带）")
        }
    }

    /// 抓取登录 Cookie：优先 `WKHTTPCookieStore.getAllCookies`（含 HttpOnly），
    /// 按「loginUrl 域 ∪ bookSourceUrl 域」过滤 + 序列化；再以 `evaluateJavaScript("document.cookie")`
    /// 兜底合并（非 HttpOnly），且兜底同样受该域集合约束。
    private func captureCookies() {
        guard let source = selectedSource else { return }
        let domains = loginDomains(for: source)
        let store = WKWebsiteDataStore.default().httpCookieStore
        store.getAllCookies { cookies in
            let base = CookieJar.serialize(httpCookies: cookies, domains: domains)
            Task { @MainActor in
                if let webView = self.loginWebView {
                    webView.evaluateJavaScript("document.cookie") { result, _ in
                        var jar = base
                        if let s = result as? String, !s.isEmpty {
                            // document.cookie 限定在当前页面域；仅当该页域在允许集合内才合并
                            if CookieJar.hostInDomains(webView.url?.host ?? "", domains: domains) {
                                jar = CookieJar.merge(base, s)
                            }
                        }
                        self.saveCookieToSource(jar, source: source, captured: true)
                    }
                } else {
                    self.saveCookieToSource(base, source: source, captured: true)
                }
            }
        }
    }

    /// 登录 Cookie 允许的域集合 = 书源域 ∪ 登录页域（去重、去空）。
    /// 与 CookieJar 的过滤域保持一致，避免 loginUrl 与书源不同域时丢 Cookie。
    private func loginDomains(for source: BookSource) -> [String] {
        var set = Set<String>()
        if let h = URL(string: source.bookSourceUrl)?.host, !h.isEmpty { set.insert(h) }
        if let lp = source.loginUrl, let h = URL(string: lp)?.host, !h.isEmpty { set.insert(h) }
        return Array(set)
    }

    /// 清除设备上的登录态：删除该书源域名在 WKHTTPCookieStore 里的 cookie。
    /// 已保存到书源的 Cookie 不受影响（书源请求仍会注入）。
    private func clearDeviceCookies() {
        guard let source = selectedSource else { return }
        let host = URL(string: source.bookSourceUrl)?.host ?? ""
        let store = WKWebsiteDataStore.default().httpCookieStore
        store.getAllCookies { cookies in
            let matching = CookieJar.filter(httpCookies: cookies, domain: host)
            for c in matching {
                store.delete(c, completionHandler: nil)
            }
            DispatchQueue.main.async {
                self.toastMessage = String(localized: "已清除设备登录态")
            }
        }
    }
}

// MARK: - 书源登录页 WebView（加载 loginUrl）

/// 加载书源 loginUrl 的 WKWebView 包装。
/// - 页面加载完成后，若配置了 loginCheckJs 且判定登录成功，触发 `onLoginDetected`。
/// - 绑定 `webView` 供外部做 `document.cookie` 兜底抓取。
private struct LoginWebViewContainer: UIViewRepresentable {
    let url: URL?
    let loginCheckJs: String?
    let onLoginDetected: () -> Void
    @Binding var webView: WKWebView?

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        if let ua = UserDefaults.standard.string(forKey: "http_user_agent"), !ua.isEmpty {
            view.customUserAgent = ua
        }
        context.coordinator.loginCheckJs = loginCheckJs
        context.coordinator.onLoginDetected = onLoginDetected
        // 延迟回传引用，避免在视图更新期间直接改 @State
        DispatchQueue.main.async { self.webView = view }
        if let url { view.load(URLRequest(url: url)) }
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.loginCheckJs = loginCheckJs
        context.coordinator.onLoginDetected = onLoginDetected
        if let url, uiView.url?.absoluteString != url.absoluteString {
            uiView.load(URLRequest(url: url))
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(loginCheckJs: loginCheckJs, onLoginDetected: onLoginDetected)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var loginCheckJs: String?
        var onLoginDetected: () -> Void

        init(loginCheckJs: String?, onLoginDetected: @escaping () -> Void) {
            self.loginCheckJs = loginCheckJs
            self.onLoginDetected = onLoginDetected
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // loginCheckJs：自动判定登录态（truthy 即视为已登录，触发抓取）
            guard let js = loginCheckJs, !js.isEmpty else { return }
            webView.evaluateJavaScript(js) { [weak self] result, error in
                guard error == nil else { return }
                if let r = result, !(r is NSNull) {
                    let s = "\(r)".trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    let truthy = !s.isEmpty && s != "false" && s != "0" && s != "null" && s != "undefined"
                    if truthy {
                        DispatchQueue.main.async { self?.onLoginDetected() }
                    }
                }
            }
        }
    }
}
