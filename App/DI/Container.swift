import Foundation
import LegadoCore

/// 轻量依赖容器（对齐 Android 手写单例 `App`/`appDb` 风格）。
/// 数据库文件位于 Application Support/legado.db。
@MainActor
final class AppContainer: ObservableObject {
    static let shared = AppContainer()

    let database: AppDatabase
    let httpClient: HttpClient

    // 数据访问层
    let books: BookRepository
    let sources: BookSourceRepository
    let search: SearchRepository
    let bookmarks: BookmarkRepository
    let rss: RssRepository
    let cache: CacheRepository
    let system: SystemRepository

    // 章节内容存储（本地书/缓存）
    let contentStore: ChapterContentStore

    // TTS
    let tts: TtsViewModel

    private init() {
        do {
            let dir = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let dbURL = dir.appendingPathComponent("legado.db")
            // UI 测试确定性：-uitest-reset 启动参数清空数据库与章节缓存（每次全新状态）
            if ProcessInfo.processInfo.arguments.contains("-uitest-reset") {
                try? FileManager.default.removeItem(at: dbURL)
                try? FileManager.default.removeItem(at: dir.appendingPathComponent("legado"))
                UserDefaults.standard.removeObject(forKey: "hasSeenWelcome")
                UserDefaults.standard.removeObject(forKey: "search_concurrency")
                UserDefaults.standard.removeObject(forKey: "reader_font_size")
                UserDefaults.standard.removeObject(forKey: "reader_line_height")
            }
            database = try AppDatabase.open(at: dbURL.path)
        } catch {
            assertionFailure("数据库打开失败: \(error)")
            database = (try? AppDatabase.inMemory()) ?? { fatalError("无法创建数据库") }()
        }

        let queue = database.dbQueue
        books = BookRepository(db: queue)
        sources = BookSourceRepository(db: queue)
        search = SearchRepository(db: queue)
        bookmarks = BookmarkRepository(db: queue)
        rss = RssRepository(db: queue)
        cache = CacheRepository(db: queue)
        system = SystemRepository(db: queue)
        httpClient = HttpClient()
        contentStore = ChapterContentStore()
        tts = TtsViewModel()
        // 首次启动安装默认书源（搜索可用）与默认 TXT 目录规则（本地/远程导入可用）
        try? DefaultData.installDefaultSources(into: sources)
        try? DefaultData.installDefaultTxtTocRules(into: system)
        // UI 测试确定性：-uitest-seed-reader 预置一本本地书（章节 + 缓存正文），阅读器 UI 测试零网络
        if ProcessInfo.processInfo.arguments.contains("-uitest-seed-reader") {
            try? seedReaderUITestData()
        }
        // UI 测试确定性：-uitest-seed-sources 预置两个书源（书源管理/发现页数据）
        if ProcessInfo.processInfo.arguments.contains("-uitest-seed-sources") {
            try? seedSourceUITestData()
        }
        // UI 测试确定性：-uitest-seed-rss 预置 RSS 数据（源/文章/收藏）
        if ProcessInfo.processInfo.arguments.contains("-uitest-seed-rss") {
            try? seedRSSUITestData()
        }
        // UI 测试确定性：-uitest-seed-misc 预置数据类数据（替换规则/书签/阅读记录/缓存/Cookie/搜索历史）
        if ProcessInfo.processInfo.arguments.contains("-uitest-seed-misc") {
            try? seedMiscUITestData()
        }
        // UI 测试确定性：-uitest-seed-media 预置媒体书（音频/漫画/视频）
        if ProcessInfo.processInfo.arguments.contains("-uitest-seed-media") {
            try? seedMediaUITestData()
        }
        // UI 测试确定性：-uitest-seed-badbook 预置一本"书源不存在"的书（验证打开失败态的重试/加入书架）
        if ProcessInfo.processInfo.arguments.contains("-uitest-seed-badbook") {
            try? seedBadBookUITestData()
        }
    }

    /// 预置"书源不存在"的书：打开阅读器应进入失败态（未找到书源），无网络依赖
    private func seedBadBookUITestData() throws {
        var book = Book()
        book.bookUrl = "https://bad-source.example.com/book?bid=1"
        book.name = "UI坏源书"
        book.author = "测试"
        book.origin = "https://bad-source.example.com"
        book.originName = "不存在书源"
        book.type = 0
        book.tocUrl = book.bookUrl
        try books.saveBook(book)
    }

    /// 预置媒体书测试数据（音频/漫画/视频各一本，章节直接入库）
    private func seedMediaUITestData() throws {
        try seedMediaBook(
            name: "UI音频书", type: 1,
            chapterURLs: ["https://uitest-audio.com/1.mp3", "https://uitest-audio.com/2.mp3"],
            chapterTitles: ["第一章 音频", "第二章 音频"],
            contents: [nil, nil])
        try seedMediaBook(
            name: "UI漫画书", type: 2,
            chapterURLs: ["https://uitest-manga.com/ch1", "https://uitest-manga.com/ch2"],
            chapterTitles: ["第一章 漫画", "第二章 漫画"],
            contents: ["https://uitest-manga.com/1.jpg\nhttps://uitest-manga.com/2.jpg",
                       "https://uitest-manga.com/3.jpg"])
        try seedMediaBook(
            name: "UI视频书", type: 3,
            chapterURLs: ["https://uitest-video.com/1.mp4", "https://uitest-video.com/2.mp4"],
            chapterTitles: ["第一章 视频", "第二章 视频"],
            contents: [nil, nil])
    }

    private func seedMediaBook(name: String, type: Int64,
                               chapterURLs: [String], chapterTitles: [String],
                               contents: [String?]) throws {
        let bookUrl = "loc://uitest/\(type)"
        var book = Book()
        book.bookUrl = bookUrl
        book.name = name
        book.origin = "loc_uitest"
        book.type = type
        book.tocUrl = bookUrl
        book.totalChapterNum = Int64(chapterURLs.count)
        var chapters: [Chapter] = []
        for (i, url) in chapterURLs.enumerated() {
            var chapter = Chapter()
            chapter.url = url
            chapter.title = i < chapterTitles.count ? chapterTitles[i] : "第\(i + 1)章"
            chapter.baseUrl = bookUrl
            chapter.bookUrl = bookUrl
            chapter.index = Int64(i)
            chapters.append(chapter)
            if i < contents.count, let content = contents[i] {
                try contentStore.save(bookUrl: bookUrl, chapterUrl: chapter.url, content: content)
            }
        }
        if let first = chapters.first {
            book.durChapterIndex = first.index
            book.durChapterTitle = first.title
        }
        try books.saveBook(book)
        try books.saveChapters(chapters)
    }

    /// 预置 RSS 测试数据
    private func seedRSSUITestData() throws {
        var source = RssSource()
        source.sourceUrl = "https://uitest-rss.com/feed"
        source.sourceName = "UI测试RSS源"
        source.enabled = true
        try rss.saveSource(source)

        var a1 = RssArticle()
        a1.origin = source.sourceUrl
        a1.title = "RSS测试文章一"
        a1.link = "https://uitest-rss.com/1"
        a1.description = "这是第一篇文章的简介"
        a1.content = "这是第一篇文章的正文内容，用于 RSS 阅读界面验证。"
        a1.order = 0
        try rss.saveArticle(a1)

        var a2 = RssArticle()
        a2.origin = source.sourceUrl
        a2.title = "RSS测试文章二"
        a2.link = "https://uitest-rss.com/2"
        a2.description = "这是第二篇文章的简介"
        a2.content = "这是第二篇文章的正文内容。"
        a2.order = 1
        try rss.saveArticle(a2)

        var star = RssStar()
        star.origin = source.sourceUrl
        star.link = "https://uitest-rss.com/2"
        star.title = "RSS测试文章二"
        star.starTime = Int64(Date().timeIntervalSince1970 * 1000)
        try rss.saveStar(star)
    }

    /// 预置数据类测试数据
    private func seedMiscUITestData() throws {
        var rule = ReplaceRule()
        rule.name = "UI测试规则"
        rule.pattern = "测试"
        rule.replacement = "替换"
        rule.isEnabled = true
        try search.saveReplaceRule(rule)

        var bookmark = Bookmark()
        bookmark.time = Int64(Date().timeIntervalSince1970 * 1000)
        bookmark.bookName = "UI测试书"
        bookmark.chapterName = "第一章 测试"
        bookmark.chapterIndex = 0
        bookmark.content = "这是书签摘录内容"
        try bookmarks.saveBookmark(bookmark)

        var record = ReadRecord()
        record.deviceId = "uitest"
        record.bookName = "UI测试书"
        record.readTime = 1800
        record.lastRead = Int64(Date().timeIntervalSince1970 * 1000)
        try system.saveReadRecord(record)

        try cache.put("uitest-cache", value: "缓存值",
                      deadline: Int64(Date().timeIntervalSince1970 * 1000) + 60_000)
        try cache.put("uitest-expired", value: "已过期",
                      deadline: Int64(Date().timeIntervalSince1970 * 1000) - 60_000)
        try cache.saveCookie(url: "https://uitest-cookie.com", cookie: "session=abc123")

        try search.saveKeyword(SearchKeyword(word: "完美世界", usage: 1,
                                             lastUseTime: Int64(Date().timeIntervalSince1970 * 1000)))

        // 文件管理测试数据
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        try? "uitest 文件内容".data(using: .utf8)?.write(to: docs.appendingPathComponent("uitest.txt"))
    }

    /// 预置书源测试数据（书源管理列表、发现页数据）
    private func seedSourceUITestData() throws {
        var a = BookSource()
        a.bookSourceUrl = "https://uitest-source-a.com"
        a.bookSourceName = "UI源A"
        a.exploreUrl = "https://uitest-source-a.com/explore"
        a.enabled = true
        a.enabledExplore = true
        try sources.saveSource(a)

        var b = BookSource()
        b.bookSourceUrl = "https://uitest-source-b.com"
        b.bookSourceName = "UI源B"
        b.exploreUrl = "https://uitest-source-b.com/explore"
        b.enabled = true
        b.enabledExplore = true
        try sources.saveSource(b)
    }

    /// 预置本地书测试数据（本地书路径：章节走 DB、正文走 contentStore 缓存，不触网）
    private func seedReaderUITestData() throws {
        let bookUrl = "loc://uitest/reader"
        var book = Book()
        book.bookUrl = bookUrl
        book.name = "UI测试书"
        book.author = "测试作者"
        book.origin = "loc_uitest"
        book.type = 0
        book.tocUrl = bookUrl
        book.totalChapterNum = 2

        let contents = [
            "夜已深，漆黑一片，景物不可见。但山中并不宁静，猛兽咆哮，震动山河，万木摇颤，乱叶簌簌坠落。群山万壑间，洪荒猛兽横行，这是一段用于 UI 自动化测试的正文内容，长度足够长以验证阅读器分页渲染效果。",
            "第二章 测试内容，同样足够长的正文文本用于阅读器验证，确保分页与翻页正常工作。"
        ]
        var chapters: [Chapter] = []
        for (i, c) in contents.enumerated() {
            var chapter = Chapter()
            chapter.url = "\(bookUrl)#\(i)"
            chapter.title = i == 0 ? "第一章 测试" : "第二章 测试"
            chapter.baseUrl = bookUrl
            chapter.bookUrl = bookUrl
            chapter.index = Int64(i)
            chapters.append(chapter)
            try contentStore.save(bookUrl: bookUrl, chapterUrl: chapter.url, content: c)
        }
        if let first = chapters.first {
            book.durChapterIndex = first.index
            book.durChapterTitle = first.title
        }
        try books.saveBook(book)
        try books.saveChapters(chapters)
    }

    /// WebBook 调用上下文（注入 webJs 执行器，webView/webJs 选项书源可用）
    func webBookContext() -> WebBook.Context {
        var context = WebBook.Context(client: httpClient)
        context.webJsExecutor = WKWebViewJsExecutor()
        return context
    }

    /// 级联删除书籍：书（外键级联章节）+ 该书书签（按 bookUrl）+ 章节内容缓存文件（遗留1）
    func deleteBookCascading(_ bookUrl: String) {
        try? books.deleteBook(bookUrl)
        try? bookmarks.deleteBookmarks(bookUrl: bookUrl)
        try? contentStore.deleteBook(bookUrl: bookUrl)
    }

    /// 导入本地文件为书籍（文件关联 / onOpenURL 用），成功返回书名
    @discardableResult
    func importLocalFile(at url: URL) -> String? {
        do {
            let rules = (try? system.allTxtTocRules()) ?? []
            let imported = try LocalBookImporter.importFile(url: url, tocRules: rules)
            try books.saveBook(imported.book)
            try books.saveChapters(imported.chapters)
            for (i, chapter) in imported.chapters.enumerated() {
                try contentStore.save(
                    bookUrl: imported.book.bookUrl, chapterUrl: chapter.url,
                    content: i < imported.contents.count ? imported.contents[i] : "")
            }
            return imported.book.name
        } catch {
            return nil
        }
    }
}

/// TTS 的 SwiftUI 桥接（TtsController 为纯逻辑类）
@MainActor
final class TtsViewModel: ObservableObject {
    @Published private(set) var state: TtsController.State = .idle
    @Published private(set) var currentIndex = 0
    @Published var rate: Float = UserDefaults.standard.object(forKey: "tts_rate") as? Float ?? 0.5
    @Published var pitch: Float = UserDefaults.standard.object(forKey: "tts_pitch") as? Float ?? 1.0
    /// 朗读队列自然结束回调（用于阅读器自动切章）
    var onFinished: (() -> Void)?

    private var controller: TtsController
    private var texts: [String] = []

    init(engine: (any TtsEngine)? = nil) {
        if let engine {
            controller = TtsController(engine: engine)
        } else {
            controller = TtsController(engine: AVSpeechTtsEngine())
        }
        controller.rate = UserDefaults.standard.object(forKey: "tts_rate") as? Float ?? 0.5
        controller.pitch = UserDefaults.standard.object(forKey: "tts_pitch") as? Float ?? 1.0
        controller.onStateChange = { [weak self] state, index in
            guard let self else { return }
            let prev = self.state
            self.state = state
            self.currentIndex = index
            if prev == .playing && state == .idle {
                self.onFinished?()
            }
        }
    }

    /// 切换 TTS 引擎（如 HTTP TTS 配置）
    func setEngine(_ engine: any TtsEngine) {
        let wasActive = controller.isActive
        controller.stop()
        controller = TtsController(engine: engine)
        controller.rate = rate
        controller.pitch = pitch
        controller.onStateChange = { [weak self] state, index in
            guard let self else { return }
            let prev = self.state
            self.state = state
            self.currentIndex = index
            if prev == .playing && state == .idle {
                self.onFinished?()
            }
        }
        if wasActive, !texts.isEmpty {
            controller.start(texts)
        }
    }

    /// 朗读文本（按段落分段）
    func speak(_ text: String) {
        let paragraphs = text.components(separatedBy: "\n").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        guard !paragraphs.isEmpty else { return }
        texts = paragraphs
        controller.rate = rate
        controller.pitch = pitch
        controller.start(texts)
    }

    func toggle() {
        switch controller.state {
        case .idle:
            guard !texts.isEmpty else { return }
            controller.start(texts)
        case .playing:
            controller.pause()
        case .paused:
            controller.resume()
        }
    }

    func stop() {
        controller.stop()
    }

    var isActive: Bool { controller.isActive }
}
