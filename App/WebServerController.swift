import Foundation
import LegadoCore

/// 局域网 Web 服务器控制器：用数据库处理器构建路由 + 启停。
@MainActor
final class WebServerController: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var urlString = ""
    @Published private(set) var authToken = ""
    @Published private(set) var errorMessage: String?

    private let container: AppContainer
    private var server: LegadoWebServer?

    init(container: AppContainer) {
        self.container = container
    }

    func start() {
        let router = buildRouter()
        let port = Self.webPort()
        // 允许的 WS Origin：默认 localhost/127.0.0.1 + 本机局域网 IP（浏览器访问 Web 前端时 Origin 为该 IP）
        var allowedOrigins = LegadoWebServer.defaultAllowedOrigins
        if let ip = Self.localIPAddress(), ip != "127.0.0.1" {
            allowedOrigins.append("http://\(ip)")
        }
        let server = LegadoWebServer(
            port: port,
            router: router,
            allowedOrigins: allowedOrigins,
            bookSourceProvider: { [weak self] in self?.debugBookSources() ?? [] },
            rssSourceProvider: { [weak self] in self?.debugRssSources() ?? [] },
            searchProvider: { [weak self] key in self?.search(key) ?? [] }
        )
        do {
            try server.start()
            self.server = server
            isRunning = true
            authToken = server.authToken
            // 获取本机局域网 IP 展示
            urlString = "http://\(Self.localIPAddress() ?? "127.0.0.1"):\(port)"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// WebSocket /bookSourceDebug 回包源（书源列表）
    private func debugBookSources() -> [BookSource] {
        (try? container.sources.allEnabledSources()) ?? []
    }

    /// WebSocket /rssSourceDebug 回包源（RSS 源列表）
    private func debugRssSources() -> [RssSource] {
        (try? container.rss.allRssSources()) ?? []
    }

    func stop() {
        server?.stop()
        server = nil
        isRunning = false
    }

    /// 搜索（WebSocket /searchBook 回调；完成后批量回包）
    private func search(_ key: String) -> [SearchBook] {
        guard let source = try? container.sources.allEnabledSources().first else { return [] }
        let semaphore = DispatchSemaphore(value: 0)
        var result: [SearchBook] = []
        Task {
            do {
                result = try await WebBook.searchBookAwait(
                    bookSource: source, key: key, context: container.webBookContext()
                )
            } catch {
                result = []
            }
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 60)
        return result
    }

    // MARK: - 路由（对应 Android HttpServer.kt API 面）

    private func buildRouter() -> WebServerRouter {
        var api = WebServerRouter.ApiHandlers()
        api.getBookshelf = { [weak self] in
            guard let self else { return [] }
            return (try? self.container.books.allBooks())?.map { Self.bookDict($0) } ?? []
        }
        api.getBookSources = { [weak self] in
            guard let self else { return [] }
            return (try? self.container.sources.allSources())?.map { Self.sourceDict($0) } ?? []
        }
        api.getBookSource = { [weak self] url in
            guard let self, let s = try? self.container.sources.getSource(url) else { return [:] }
            return Self.sourceDict(s)
        }
        api.saveBookSource = { [weak self] json in
            guard let self else { return false }
            let sources = BookSourceImporter.parse(json)
            guard !sources.isEmpty else { return false }
            for s in sources {
                try? self.container.sources.saveSource(s)
            }
            return true
        }
        api.saveBookSources = api.saveBookSource
        api.deleteBookSources = { [weak self] urls in
            guard let self else { return false }
            for url in urls {
                try? self.container.sources.deleteSource(url)
            }
            return true
        }
        api.getReadConfig = {
            Self.readConfigDict()
        }
        api.saveReadConfig = { json in
            Self.applyReadConfig(json)
        }
        api.saveBookProgress = { [weak self] dict in
            guard let self, let bookUrl = dict["bookUrl"] else { return false }
            guard var book = try? self.container.books.getBook(bookUrl) else { return false }
            if let index = Int(dict["durChapterIndex"] ?? "") {
                book.durChapterIndex = Int64(index)
            }
            if let pos = Int(dict["durChapterPos"] ?? "") {
                book.durChapterPos = Int64(pos)
            }
            if let title = dict["durChapterTitle"], !title.isEmpty {
                book.durChapterTitle = title
            }
            try? self.container.books.saveBook(book)
            return true
        }
        api.saveBook = { [weak self] json in
            guard let self,
                  let data = json.data(using: .utf8),
                  let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let bookUrl = dict["bookUrl"] as? String else { return false }
            var book = (try? self.container.books.getBook(bookUrl)) ?? Book()
            book.bookUrl = bookUrl
            if let name = dict["name"] as? String { book.name = name }
            if let author = dict["author"] as? String { book.author = author }
            if let origin = dict["origin"] as? String { book.origin = origin }
            if let durIndex = dict["durChapterIndex"] as? Int { book.durChapterIndex = Int64(durIndex) }
            try? self.container.books.saveBook(book)
            return true
        }
        api.deleteBook = { [weak self] bookUrl in
            guard let self, !bookUrl.isEmpty else { return false }
            self.container.deleteBookCascading(bookUrl)
            return true
        }
        api.getChapterList = { [weak self] bookUrl in
            guard let self else { return [] }
            return (try? self.container.books.chapters(bookUrl: bookUrl))?.map { Self.chapterDict($0) } ?? []
        }
        api.getBookContent = { [weak self] dict in
            guard let self, let bookUrl = dict["bookUrl"] else { return "" }
            let chapterIndex = Int(dict["chapterIndex"] ?? "0") ?? 0
            guard let chapters = try? self.container.books.chapters(bookUrl: bookUrl),
                  chapters.indices.contains(chapterIndex) else { return "" }
            return self.container.contentStore.load(bookUrl: bookUrl, chapterUrl: chapters[chapterIndex].url) ?? ""
        }
        api.refreshToc = { [weak self] bookUrl in
            guard let self, !bookUrl.isEmpty,
                  var book = try? self.container.books.getBook(bookUrl),
                  let source = try? self.container.sources.getSource(book.origin) else { return false }
            if book.tocUrl.isEmpty { book.tocUrl = book.bookUrl }
            let semaphore = DispatchSemaphore(value: 0)
            var ok = false
            Task {
                defer { semaphore.signal() }
                do {
                    let info = try await WebBook.getBookInfoAwait(
                        bookSource: source, book: book, context: self.container.webBookContext())
                    let list = try await WebBook.getChapterListAwait(
                        bookSource: source, book: info, context: self.container.webBookContext())
                    try? self.container.books.saveChapters(list)
                    ok = true
                } catch {}
            }
            _ = semaphore.wait(timeout: .now() + 60)
            return ok
        }
        api.addLocalBook = { [weak self] urlText in
            guard let self, BookSourceImporter.isImportURL(urlText) else { return false }
            let semaphore = DispatchSemaphore(value: 0)
            var ok = false
            Task {
                defer { semaphore.signal() }
                do {
                    let rules = (try? self.container.system.allTxtTocRules()) ?? []
                    let imported = try await RemoteBookImporter.fetchAndImport(
                        url: urlText, client: self.container.httpClient, tocRules: rules)
                    try? self.container.books.saveBook(imported.book)
                    try? self.container.books.saveChapters(imported.chapters)
                    for (i, chapter) in imported.chapters.enumerated() {
                        try? self.container.contentStore.save(
                            bookUrl: imported.book.bookUrl, chapterUrl: chapter.url,
                            content: i < imported.contents.count ? imported.contents[i] : "")
                    }
                    ok = true
                } catch {}
            }
            _ = semaphore.wait(timeout: .now() + 120)
            return ok
        }
        api.getRssSources = { [weak self] in
            guard let self else { return [] }
            return (try? self.container.rss.allRssSources())?.map { Self.rssSourceDict($0) } ?? []
        }
        api.saveRssSources = { [weak self] json in
            guard let self else { return false }
            let sources = RssSourceImporter.parse(json)
            guard !sources.isEmpty else { return false }
            for s in sources {
                try? self.container.rss.saveSource(s)
            }
            return true
        }
        api.deleteRssSources = { [weak self] urls in
            guard let self else { return false }
            for url in urls {
                try? self.container.rss.deleteSource(url)
            }
            return true
        }
        api.getReplaceRules = { [weak self] in
            guard let self else { return [] }
            return (try? self.container.search.allReplaceRules())?.map { Self.replaceRuleDict($0) } ?? []
        }
        api.saveReplaceRule = { [weak self] json in
            guard let self, let data = json.data(using: .utf8),
                  let rule = try? JSONDecoder().decode(ReplaceRule.self, from: data) else { return false }
            return (try? self.container.search.saveReplaceRule(rule)) != nil
        }
        api.deleteReplaceRule = { [weak self] dict in
            guard let self, let id = Int64(dict["id"] ?? "") else { return false }
            return (try? self.container.search.deleteReplaceRule(id: id)) != nil
        }
        api.testReplaceRule = { dict in
            let pattern = dict["pattern"] ?? ""
            let replacement = dict["replacement"] ?? ""
            let isRegex = (dict["isRegex"] ?? "true").lowercased() != "false"
            var rule = ReplaceRule()
            rule.pattern = pattern
            rule.replacement = replacement
            rule.isRegex = isRegex
            return ContentProcessor.apply(dict["text"] ?? "", rules: [rule], isTitle: false)
        }
        api.imageProxy = { [weak self] url in
            guard let self, !url.isEmpty else { return nil }
            return Self.fetchImage(url: url, client: self.container.httpClient)
        }
        return WebServerRouter(api: api)
    }

    /// 图片代理：同步拉取图片字节（rawData + 信号量；Web 请求运行于同步线程）
    private static func fetchImage(url: String, client: HttpClient) -> Data? {
        let semaphore = DispatchSemaphore(value: 0)
        var result: Data?
        Task {
            defer { semaphore.signal() }
            if let (data, code) = try? await client.rawData(url: url), (200...299).contains(code) {
                result = data
            }
        }
        _ = semaphore.wait(timeout: .now() + 30)
        return result
    }

    private static func bookDict(_ book: Book) -> [String: Any] {
        ["bookUrl": book.bookUrl, "name": book.name, "author": book.author,
         "origin": book.origin, "durChapterIndex": book.durChapterIndex,
         "durChapterTitle": book.durChapterTitle ?? ""]
    }

    private static func sourceDict(_ s: BookSource) -> [String: Any] {
        ["bookSourceUrl": s.bookSourceUrl, "bookSourceName": s.bookSourceName,
         "bookSourceGroup": s.bookSourceGroup ?? "", "enabled": s.enabled]
    }

    private static func chapterDict(_ c: Chapter) -> [String: Any] {
        ["url": c.url, "title": c.title, "index": c.index]
    }

    private static func rssSourceDict(_ s: RssSource) -> [String: Any] {
        ["sourceUrl": s.sourceUrl, "sourceName": s.sourceName,
         "sourceGroup": s.sourceGroup ?? "", "enabled": s.enabled]
    }

    private static func replaceRuleDict(_ r: ReplaceRule) -> [String: Any] {
        ["id": r.id ?? 0, "name": r.name, "pattern": r.pattern, "replacement": r.replacement,
         "isEnabled": r.isEnabled, "isRegex": r.isRegex,
         "scopeTitle": r.scopeTitle, "scopeContent": r.scopeContent]
    }

    /// 阅读配置（UserDefaults 子集；对齐 Web 前端 getReadConfig 读取）
    static func readConfigDict() -> [String: Any] {
        [
            "fontSize": UserDefaults.standard.double(forKey: "reader_font_size"),
            "lineHeight": UserDefaults.standard.double(forKey: "reader_line_height"),
            "searchConcurrency": UserDefaults.standard.integer(forKey: "search_concurrency")
        ]
    }

    /// 应用 Web 端保存的阅读配置（fontSize/lineHeight/searchConcurrency）
    static func applyReadConfig(_ json: String) -> Bool {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        if let v = obj["fontSize"] as? Double, v > 0 {
            UserDefaults.standard.set(v, forKey: "reader_font_size")
        }
        if let v = obj["lineHeight"] as? Double, v > 0 {
            UserDefaults.standard.set(v, forKey: "reader_line_height")
        }
        if let v = obj["searchConcurrency"] as? Int, v > 0 {
            UserDefaults.standard.set(v, forKey: "search_concurrency")
        }
        return true
    }

    /// Web 服务端口（UserDefaults web_port；越界回退 8080）
    private static func webPort() -> UInt16 {
        let p = UserDefaults.standard.integer(forKey: "web_port")
        return (1024...65530).contains(p) ? UInt16(p) : 8080
    }

    /// 本机局域网 IP（简化：取 en0 IPv4）
    private static func localIPAddress() -> String? {        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else { return nil }
        defer { freeifaddrs(ifaddr) }
        var ptr = ifaddr
        while ptr != nil {
            let interface = ptr!.pointee
            let family = interface.ifa_addr.pointee.sa_family
            if family == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                                &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
                    address = String(cString: host)
                }
            }
            ptr = interface.ifa_next
        }
        return address
    }
}
