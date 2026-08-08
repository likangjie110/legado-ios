import SwiftUI
import WebKit
import UniformTypeIdentifiers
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
                        VStack(alignment: .leading, spacing: 3) {
                            Text(hit.bookName).font(.body).lineLimit(1)
                            Text(hit.chapterTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            Text(hit.snippet).font(.caption).foregroundStyle(.tertiary).lineLimit(2)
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
}

// MARK: - 内置浏览器（等价 Android WebViewActivity）

/// 内置浏览器：地址栏 + WKWebView
struct WebBrowserView: View {
    @State private var address = "https://www.bing.com"
    @State private var loadToken = 0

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
            WebBrowserWebView(address: address, loadToken: loadToken)
                .ignoresSafeArea(edges: .bottom)
        }
        .navigationTitle("内置浏览器")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func go() {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.hasPrefix("http://") && !text.hasPrefix("https://") {
            address = "https://" + text
        }
        loadToken += 1
    }
}

/// WKWebView 包装
private struct WebBrowserWebView: UIViewRepresentable {
    let address: String
    let loadToken: Int

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if let url = URL(string: address), uiView.url?.absoluteString != address {
            uiView.load(URLRequest(url: url))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, WKNavigationDelegate {}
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
                Text(result.isEmpty ? "（空）" : result)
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
            analyzeRule.setContent(content.isEmpty ? "测试内容" : content, baseUrl: source.bookSourceUrl)
            let value = analyzeRule.getString(rule)
            await MainActor.run {
                result = value
                running = false
            }
        }
    }
}

// MARK: - 书源登录（等价 Android SourceLoginActivity）

/// 书源登录：展示 loginUrl，填写 loginUi 字段（v1 用户名/密码），写入桥登录信息
struct SourceLoginView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var sources: [BookSource] = []
    @State private var selectedURL: String?
    @State private var username = ""
    @State private var password = ""
    @State private var code = ""
    @State private var message: String?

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
                    Text(source.loginUrl ?? "（未配置登录地址）")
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
                Button("保存登录信息") { login() }
            }
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("书源登录")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            sources = (try? container.sources.allSources()) ?? []
            selectedURL = sources.first?.bookSourceUrl
        }
    }

    private var selectedSource: BookSource? {
        sources.first { $0.bookSourceUrl == selectedURL }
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
        message = "登录信息已保存（v1 内存存储）"
    }
}

// MARK: - 配置中心（等价 Android ConfigActivity，精选常用项）

/// 配置中心：搜索线程数、阅读默认字号/行距、启动清理缓存
struct ConfigSettingsView: View {
    @AppStorage("search_concurrency") private var searchConcurrency = 6
    @AppStorage("reader_font_size") private var fontSize = 18.0
    @AppStorage("reader_line_height") private var lineHeight = 1.6
    @AppStorage("cleanup_cache_on_launch") private var cleanupOnLaunch = false

    var body: some View {
        Form {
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
            }
            Section("缓存") {
                Toggle("启动时清理过期缓存", isOn: $cleanupOnLaunch)
            }
            Section {
                Text("设置自动保存（UserDefaults）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("配置中心")
        .navigationBarTitleDisplayMode(.inline)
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
                message = "已导入 \(count) 个文件"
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
