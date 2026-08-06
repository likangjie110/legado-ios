import Foundation
import LegadoCore

/// 局域网 Web 服务器控制器：用数据库处理器构建路由 + 启停。
@MainActor
final class WebServerController: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var urlString = ""
    @Published private(set) var errorMessage: String?

    private let container: AppContainer
    private var server: LegadoWebServer?

    init(container: AppContainer) {
        self.container = container
    }

    func start() {
        let router = buildRouter()
        let server = LegadoWebServer(port: 8080, router: router) { [weak self] key in
            self?.search(key) ?? []
        }
        do {
            try server.start()
            self.server = server
            isRunning = true
            // 获取本机局域网 IP 展示
            urlString = "http://\(Self.localIPAddress() ?? "127.0.0.1"):8080"
        } catch {
            errorMessage = error.localizedDescription
        }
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
        api.saveBookSource = { [weak self] json in
            guard let self else { return false }
            let sources = BookSourceImporter.parse(json)
            guard !sources.isEmpty else { return false }
            for s in sources {
                try? self.container.sources.saveSource(s)
            }
            return true
        }
        api.saveBookProgress = { [weak self] dict in
            guard let self, let bookUrl = dict["bookUrl"] else { return false }
            guard var book = try? self.container.books.getBook(bookUrl) else { return false }
            if let index = Int(dict["durChapterIndex"] ?? "") {
                book.durChapterIndex = Int64(index)
            }
            try? self.container.books.saveBook(book)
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
        return WebServerRouter(api: api)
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

    /// 本机局域网 IP（简化：取 en0 IPv4）
    private static func localIPAddress() -> String? {
        var address: String?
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
