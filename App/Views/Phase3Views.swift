import SwiftUI
import WebKit
import UniformTypeIdentifiers
import UIKit
import Photos
import LegadoCore

// MARK: - 全文搜索（等价 Android SearchContentActivity）

/// 全文搜索：检索书架书籍的缓存/本地章节内容
struct FullTextSearchView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var keyword = ""
    @State private var results: [FullTextHit] = []
    @State private var searching = false
    @State private var done = false
    // P1-12：进度与取消
    @State private var totalBooks = 0
    @State private var scannedBooks = 0
    @State private var cancelRequested = false

    /// 全文命中项
    struct FullTextHit: Identifiable {
        let id: String
        let bookUrl: String
        let bookName: String
        let chapterTitle: String
        let snippet: String
        var chapterIndex: Int64
    }

    var body: some View {
        List {
            if searching {
                Section {
                    VStack(spacing: 8) {
                        ProgressView("搜索中…")
                        Text("已扫描 \(scannedBooks)/\(totalBooks) 本")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("取消") { cancelRequested = true }
                            .font(.footnote)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
            } else if done {
                Section("结果（\(results.count)）") {
                    ForEach(results) { hit in
                        if let book = (try? container.books.getBook(hit.bookUrl)) {
                            NavigationLink {
                                ReaderDestinationView(book: book, initialChapterIndex: hit.chapterIndex)
                            } label: {
                                hitRow(hit)
                            }
                        } else {
                            hitRow(hit)
                        }
                    }
                }
                if results.isEmpty {
                    Section { Text("无匹配内容").font(.footnote).foregroundStyle(.secondary) }
                }
            }
        }
        .navigationTitle("全文搜索")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $keyword, prompt: "搜索书架书籍内容")
        .onSubmit(of: .search) { runSearch() }
    }

    private func runSearch() {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        searching = true
        done = false
        totalBooks = 0
        scannedBooks = 0
        cancelRequested = false
        Task.detached { [weak container] in
            guard let container else { return }
            var hits: [FullTextHit] = []
            let books = (try? container.books.allBooks()) ?? []
            let total = books.count
            await MainActor.run { totalBooks = total }
            for book in books {
                // P1-12：取消检查（任务内轮询标志）
                let shouldCancel = await MainActor.run { cancelRequested }
                if shouldCancel { break }
                let chapters = (try? container.books.chapters(bookUrl: book.bookUrl)) ?? []
                for chapter in chapters {
                    guard let content = container.contentStore.load(bookUrl: book.bookUrl, chapterUrl: chapter.url) else { continue }
                    guard let range = content.range(of: key, options: .caseInsensitive) else { continue }
                    let start = content.index(range.lowerBound, offsetBy: max(0, content.distance(from: content.startIndex, to: range.lowerBound) - 30))
                    let end = content.index(range.upperBound, offsetBy: min(60, content.distance(from: range.upperBound, to: content.endIndex)))
                    let snippet = String(content[start..<end])
                    hits.append(FullTextHit(
                        id: "\(book.bookUrl)#\(chapter.url)",
                        bookUrl: book.bookUrl,
                        bookName: book.name,
                        chapterTitle: chapter.title,
                        snippet: snippet,
                        chapterIndex: chapter.index
                    ))
                    if hits.count >= 200 { break }
                }
                if hits.count >= 200 { break }
                await MainActor.run { scannedBooks += 1 }
            }
            await MainActor.run {
                results = hits
                searching = false
                done = true
            }
        }
    }

    private func hitRow(_ hit: FullTextHit) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(hit.bookName).font(.body).lineLimit(1)
            Text(hit.chapterTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(hit.snippet).font(.caption).foregroundStyle(.tertiary).lineLimit(2)
        }
    }
}

// MARK: - 内置浏览器（等价 Android WebViewActivity）

/// 内置浏览器：地址栏 + WKWebView（B15-d 图片保存 / 下载监听）
struct WebBrowserView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var address = "https://www.bing.com"
    @State private var loadToken = 0
    /// 当前 WebView 实际加载的 URL（工具栏「保存图片」用）
    @State private var currentURL: URL?
    /// 保存/下载结果提示
    @State private var toastMessage: String?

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
                onToast: { toastMessage = $0 }
            )
            .ignoresSafeArea(edges: .bottom)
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
        if !text.hasPrefix("http://") && !text.hasPrefix("https://") {
            address = "https://" + text
        }
        loadToken += 1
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

/// WKWebView 包装（B15-d：图片保存按钮数据来源 + 下载监听）
private struct WebBrowserWebView: UIViewRepresentable {
    let address: String
    let loadToken: Int
    @Binding var currentURL: URL?
    let client: HttpClient
    let onToast: (String) -> Void

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        // B15：内置浏览器沿用全局 UA 设置（http_user_agent）。
        // B15-c header PoC：WKWebView 无法用 WKURLSchemeHandler 拦截 http/https，注入自定义 header 需
        // 自定义 scheme + 整站 URL 重写（破坏相对路径/JS/CORS），风险高故不强行合入，保留 customUserAgent 即可。
        if let ua = UserDefaults.standard.string(forKey: "http_user_agent"), !ua.isEmpty {
            view.customUserAgent = ua
        }
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if let url = URL(string: address), uiView.url?.absoluteString != address {
            uiView.load(URLRequest(url: url))
        }
    }

    func makeCoordinator() -> Coordinator {
        let binding = $currentURL
        return Coordinator(client: client, onToast: onToast) { url in
            binding.wrappedValue = url
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        private let client: HttpClient
        private let onToast: (String) -> Void
        private let onURLChange: (URL?) -> Void

        init(client: HttpClient, onToast: @escaping (String) -> Void, onURLChange: @escaping (URL?) -> Void) {
            self.client = client
            self.onToast = onToast
            self.onURLChange = onURLChange
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onURLChange(webView.url)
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
private enum BrowserMediaSaver {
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

    fileprivate static func isDownloadable(_ mime: String) -> Bool {
        let m = mime.lowercased()
        if m.isEmpty { return false }
        // 排除 HTML/文本/可内联显示的页面类型，只把明确可下载的类型当下载处理
        if m.contains("html") || m.contains("text") || m == "application/xml" || m.contains("json") {
            return false
        }
        return true
    }
}

// MARK: - 书源调试器（等价 Android BookSourceDebugActivity）

/// 书源规则调试：输入内容与规则，逐步执行查看结果
struct BookSourceDebugView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var sources: [BookSource] = []
    @State private var selectedURL: String?
    @State private var content = ""
    @State private var rule = ""
    @State private var result = ""
    @State private var running = false

    var body: some View {
        Form {
            Section("书源") {
                Picker("选择书源", selection: $selectedURL) {
                    ForEach(sources, id: \.bookSourceUrl) { source in
                        Text(source.bookSourceName).tag(Optional(source.bookSourceUrl))
                    }
                }
            }
            Section("输入") {
                TextEditor(text: $content)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 100)
                TextField("规则（如 $.title 或 @js:...）", text: $rule)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section("执行") {
                Button {
                    run()
                } label: {
                    HStack {
                        Text("执行规则")
                        if running { Spacer(); ProgressView() }
                    }
                }
                .disabled(running || rule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Section("结果") {
                Text(result.isEmpty ? String(localized: "（空）") : result)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .navigationTitle("书源调试")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            sources = (try? container.sources.allSources()) ?? []
            selectedURL = sources.first?.bookSourceUrl
        }
    }

    private func run() {
        guard let url = selectedURL, let source = sources.first(where: { $0.bookSourceUrl == url }) else { return }
        running = true
        result = ""
        Task {
            let bridge = SourceBridgeRegistry.bridge(for: source.bookSourceUrl, client: container.httpClient)
            let engine = LegadoScriptEngine(bridge: bridge)
            let analyzeRule = AnalyzeRule(variables: [:], source: bridge, engine: engine)
            analyzeRule.setContent(content.isEmpty ? String(localized: "测试内容") : content, baseUrl: source.bookSourceUrl)
            let value = analyzeRule.getString(rule)
            await MainActor.run {
                result = value
                running = false
            }
        }
    }
}

// MARK: - 书源登录（等价 Android SourceLoginActivity）

/// 书源登录：展示 loginUrl，填写 loginUi 字段（v1 用户名/密码/验证码/Cookie），写入桥登录信息。
/// P1-2：Cookie 持久化到 cookies 表（key=书源 URL），WebBook 请求自动注入。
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
                Section("登录地址") {
                    Text(source.loginUrl ?? String(localized: "（未配置登录地址）"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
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
            }
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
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
            VerificationCodeView(image: captchaImage,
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

    private func login() {
        guard let source = selectedSource else { return }
        let bridge = SourceBridgeRegistry.bridge(for: source.bookSourceUrl, client: container.httpClient)
        let info = [
            "username": username,
            "password": password,
            "code": code,
            "url": source.loginUrl ?? ""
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
        let trimmed = cookie.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try? container.cache.deleteCookie(url: source.bookSourceUrl)
        } else {
            try? container.cache.saveCookie(url: source.bookSourceUrl, cookie: trimmed)
        }
        message = trimmed.isEmpty
            ? String(localized: "已保存登录信息（未设置 Cookie）")
            : String(localized: "已保存登录信息（Cookie 已持久化，请求自动携带）")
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
}

// MARK: - 配置中心（等价 Android ConfigActivity，精选常用项 + P2 主题/封面/Web）

/// 设置中心：主题（强调色）、封面、搜索、阅读默认、Web 端口、缓存
struct ConfigSettingsView: View {
    @AppStorage("accent_color") private var accentHex = ""
    @AppStorage("cover_show_name") private var coverShowName = true
    @AppStorage("search_concurrency") private var searchConcurrency = 6
    @AppStorage("reader_font_size") private var fontSize = 18.0
    @AppStorage("reader_line_height") private var lineHeight = 1.6
    @AppStorage("web_port") private var webPort = 8080
    @AppStorage("cleanup_cache_on_launch") private var cleanupOnLaunch = false
    @AppStorage("http_user_agent") private var userAgent = ""
    @AppStorage("custom_hosts") private var customHosts = ""
    @AppStorage("auto_refresh_shelf") private var autoRefreshShelf = false
    @AppStorage("auto_refresh_interval") private var autoRefreshInterval = 30
    @AppStorage("pre_download_chapter_count") private var preDownloadCount = 1
    @AppStorage("book_export_file_name") private var exportFileNameJS = ""
    /// S4 i18n：语言（system/zh/en），启动时经 LegadoAppDelegate 写 AppleLanguages，重启生效
    @AppStorage("app_language") private var appLanguage = "system"
    @State private var showRestartAlert = false

    var body: some View {
        Form {
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 10)], spacing: 10) {
                    ForEach(AppTheme.presets) { preset in
                        Button {
                            accentHex = preset.hex
                        } label: {
                            VStack(spacing: 4) {
                                Circle()
                                    .fill(AppTheme.color(hex: preset.hex))
                                    .frame(width: 34, height: 34)
                                    .overlay(
                                        Circle().stroke(accentHex == preset.hex ? Color.primary : Color.gray.opacity(0.3),
                                                        lineWidth: accentHex == preset.hex ? 2.5 : 1)
                                    )
                                Text(preset.name)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("主题")
            } footer: {
                Text("切换 App 强调色（书架/按钮/高亮等）。")
            }
            Section {
                Picker("界面语言", selection: $appLanguage) {
                    Text("跟随系统").tag("system")
                    Text("中文").tag("zh")
                    Text("English").tag("en")
                }
                .pickerStyle(.menu)
            } header: {
                Text("语言")
            } footer: {
                Text("切换后重启 App 生效。")
            }
            Section("封面") {
                Toggle("封面占位显示书名", isOn: $coverShowName)
            }
            Section("搜索") {
                Stepper(value: $searchConcurrency, in: 1...12) {
                    HStack {
                        Text("搜索线程数")
                        Spacer()
                        Text("\(searchConcurrency)").foregroundStyle(.secondary)
                    }
                }
            }
            Section("阅读器默认") {
                Stepper(value: $fontSize, in: 12...30, step: 1) {
                    HStack {
                        Text("默认字号")
                        Spacer()
                        Text("\(Int(fontSize))").foregroundStyle(.secondary)
                    }
                }
                Stepper(value: $lineHeight, in: 1.2...2.2, step: 0.1) {
                    HStack {
                        Text("默认行距")
                        Spacer()
                        Text(String(format: "%.1f", lineHeight)).foregroundStyle(.secondary)
                    }
                }
                Stepper(value: $preDownloadCount, in: 0...10, step: 1) {
                    HStack {
                        Text("预下载章数")
                        Spacer()
                        Text("\(preDownloadCount)").foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Stepper(value: $webPort, in: 1024...65530) {
                    HStack {
                        Text("Web 服务端口")
                        Spacer()
                        Text("\(webPort)").foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Web 服务")
            } footer: {
                Text("重启 Web 服务后生效（当前默认 8080）。")
            }
            Section("缓存") {
                Toggle("启动时清理过期缓存", isOn: $cleanupOnLaunch)
            }
            Section {
                Toggle("自动刷新书架目录", isOn: $autoRefreshShelf)
                Stepper(value: $autoRefreshInterval, in: 5...1440, step: 5) {
                    HStack {
                        Text("刷新间隔（分钟）")
                        Spacer()
                        Text("\(autoRefreshInterval)").foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("书架")
            } footer: {
                Text("开启后按间隔后台更新网络书目录；低于 5 分钟按 5 分钟算。")
            }
            Section {
                TextField("User-Agent（留空用默认）", text: $userAgent, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("自定义 Hosts（ip 域名，每行一条）", text: $customHosts, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: customHosts) { newValue in
                        HttpClient.setCustomHosts(CustomHosts(newValue))
                    }
            } header: {
                Text("网络")
            } footer: {
                Text("所有书源/详情/正文请求缺省携带该 UA；书源自带头时以源内为准。自定义 Hosts 命中 `ip 域名` 的 HTTP 请求会把主机改为该 IP 并带上原 Host 头（用于内网打通）。")
            }
            Section {
                TextField("导出文件名 JS（留空用默认：书名）", text: $exportFileNameJS, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("导出")
            } footer: {
                Text("配置 `bookExportFileName` 表达式（bindings：name/author/epubIndex）生成导出文件名；留空用默认：书名。")
            }
            Section {
                Text("设置自动保存（UserDefaults）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("配置中心")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: appLanguage) { newValue in
            // S4 i18n：立即写入 AppleLanguages，下次启动即按新语言；无需两次重启
            LegadoAppDelegate.applyAppLanguage(newValue)
            showRestartAlert = true
        }
        .alert("重启 App 生效", isPresented: $showRestartAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text("语言切换需重启 App 后生效。")
        }
    }
}

// MARK: - 文件管理（等价 Android FileManageActivity，Documents 浏览）

/// 文件管理：浏览 Documents、打开/分享/删除、导入
struct FileManageView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var files: [URL] = []
    @State private var showImporter = false
    @State private var message: String?

    private var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }

    var body: some View {
        List {
            Section("Documents（\(files.count)）") {
                ForEach(files, id: \.path) { url in
                    ShareLink(item: url) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(url.lastPathComponent).font(.body).lineLimit(1)
                            Text(sizeText(url)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { offsets in
                    for i in offsets {
                        try? FileManager.default.removeItem(at: files[i])
                    }
                    reload()
                }
            }
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("文件管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showImporter = true
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .accessibilityLabel("导入文件")
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                var count = 0
                for url in urls {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        let dest = documents.appendingPathComponent(url.lastPathComponent)
                        if (try? data.write(to: dest)) != nil { count += 1 }
                    }
                }
                message = String(localized: "已导入 \(count) 个文件")
                reload()
            }
        }
        .onAppear(perform: reload)
    }

    private func reload() {
        files = (try? FileManager.default.contentsOfDirectory(at: documents, includingPropertiesForKeys: [.fileSizeKey])) ?? []
    }

    private func sizeText(_ url: URL) -> String {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if size > 1024 * 1024 { return String(format: "%.1f MB", Double(size) / 1024 / 1024) }
        return "\(size / 1024) KB"
    }
}

// MARK: - 欢迎页（等价 Android WelcomeActivity）

/// 首次启动欢迎页
struct WelcomeView: View {
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "books.vertical.fill")
                .font(.system(size: 64))
                .foregroundStyle(Color.accentColor)
            Text("欢迎使用 Legado")
                .font(.largeTitle)
                .bold()
            Text("开源阅读器：书源搜索、发现、本地 TXT/EPUB、RSS 订阅、TTS 朗读、WebDAV 备份。\n在「我的 → 书源管理」导入书源即可开始使用。")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
            Button("开始使用") { onDone() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.bottom, 40)
        }
    }
}
