import Foundation
import LegadoCore

/// 轻量依赖容器（对齐 Android 手写单例 `App`/`appDb` 风格）。
/// 数据库文件位于 Application Support/legado.db。
@MainActor
final class AppContainer: ObservableObject {
    private(set) static var shared: AppContainer?

    /// 只缓存成功打开持久库的容器；失败交给启动界面重试。
    static func load() throws -> AppContainer {
        if let shared { return shared }
        let container = try AppContainer()
        shared = container
        return container
    }

    let database: AppDatabase
    let httpClient: HttpClient

    /// 替换规则 JS 执行器（懒创建并缓存，避免每章新建 JSContext）。
    /// 仅当存在 JS 替换规则时才触发创建；bridge key 按当前书源分流。
    /// P1-b 修复：改为按 `sourceKey` 缓存，避免不同书源共用同一 executor ——
    /// 否则首个创建的书源会占住缓存的 bridge（`key`/`source.put/get` 存储泄漏到其它书源）。
    /// 替换规则 JS 执行器缓存锁：读写 `_replaceRuleJsExecutors` / `_replaceJsExecutorDiscardCount` 时加锁，
    /// 避免主线程 `discardReplaceRuleJsExecutor` 与（Swift 5 宽松模式下可能来自后台的）
    /// `replaceRuleJsExecutor` 并发访问字典造成数据竞争（P2-1）。
    private let replaceJsExecutorLock = NSLock()
    private var _replaceRuleJsExecutors: [String: any JSScriptExecutor] = [:]
    /// 各 sourceKey 的替换规则 JS 执行器已弃用次数（超时重建次数）。
    private var _replaceJsExecutorDiscardCount: [String: Int] = [:]
    /// 同一书源的重建上限 K：超时弃用达该次数后，本会话内不再为该源重建 JS 执行器
    /// （视为卡死源，放弃 JS 替换），避免「新建 engine→卡死→再弃用」的孤儿线程/JSContext 泄漏循环。
    /// ponytail: 每个被弃用且在途卡死的 executor 会泄漏 1 个忙碌队列线程；因有 K 上限，
    /// 同一书源的孤儿线程数硬上限为 K（而非「每源 1 个」或随重试次数无限增长）。
    private static let replaceJsExecutorMaxRebuilds = 3

    func replaceRuleJsExecutor(sourceKey: String) -> (any JSScriptExecutor)? {
        let key = sourceKey.isEmpty ? "replace-rule" : sourceKey
        replaceJsExecutorLock.lock()
        defer { replaceJsExecutorLock.unlock() }
        // 超时弃用达到上限：本会话内不再为该源重建（避免泄漏循环），返回 nil 走无 JS 字面替换路径
        if (_replaceJsExecutorDiscardCount[key] ?? 0) >= Self.replaceJsExecutorMaxRebuilds {
            return nil
        }
        if let cached = _replaceRuleJsExecutors[key] { return cached }
        let bridge = DefaultJavaSourceBridge(key: key, client: httpClient)
        let engine = LegadoScriptEngine(bridge: bridge)
        _replaceRuleJsExecutors[key] = engine
        return engine
    }

    /// 替换规则 JS 求值超时弃用（由 `ContentProcessor.onExecutorTimeout` 注入回调）。
    /// 超时后从缓存移除对应 executor 并累计弃用次数；下次 `replaceRuleJsExecutor` 惰性重建新 engine
    /// （重建次数达到 `replaceJsExecutorMaxRebuilds` 后不再重建）。
    private func discardReplaceRuleJsExecutor(oid: ObjectIdentifier) {
        replaceJsExecutorLock.lock()
        defer { replaceJsExecutorLock.unlock() }
        if let key = _replaceRuleJsExecutors.first(where: { ObjectIdentifier($0.value) == oid })?.key {
            _replaceRuleJsExecutors.removeValue(forKey: key)
            _replaceJsExecutorDiscardCount[key, default: 0] += 1
        }
    }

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

    /// 本地密码锁（P2）
    let localPassword: LocalPassword

    /// 登录 Cookie 读取盒（AppContainer 为 @MainActor，网络线程经此非隔离读取 cookies 表）
    private let cookieBox: CookieProviderBox
    /// WebDAV 自动备份执行器（启动即检查，默认关闭）
    private var autoBackup: WebDavAutoBackup?
    /// 书架自动刷新执行器（默认关闭）
    private var shelfAutoRefresh: ShelfAutoRefresher?
    /// 规则订阅自动更新执行器（默认关闭）
    private var ruleSubAutoRefresh: RuleSubAutoRefresher?

    private init() throws {
            // 迁移旧库到 App Group 共享容器（Widget 共用；无容器环境回退 Application Support）
            try AppGroup.migrateLegacyDatabase()
            let dbURL = AppGroup.sharedDatabaseURL()
            let contentDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            // UI 测试确定性：-uitest-reset 启动参数清空数据库与章节缓存（每次全新状态）
            if ProcessInfo.processInfo.arguments.contains("-uitest-reset") {
                for suffix in ["", "-wal", "-shm"] {
                    try? FileManager.default.removeItem(at: URL(fileURLWithPath: dbURL.path + suffix))
                }
                try? FileManager.default.removeItem(at: contentDir.appendingPathComponent("legado"))
                UserDefaults.standard.removeObject(forKey: "hasSeenWelcome")
                UserDefaults.standard.removeObject(forKey: "hasAgreedPrivacy")
                UserDefaults.standard.removeObject(forKey: "search_concurrency")
                UserDefaults.standard.removeObject(forKey: "reader_font_size")
                UserDefaults.standard.removeObject(forKey: "reader_line_height")
                UserDefaults.standard.removeObject(forKey: "reader_chinese_mode")
                UserDefaults.standard.removeObject(forKey: "reader_page_mode")
                UserDefaults.standard.removeObject(forKey: "reader_page_animation")
                UserDefaults.standard.removeObject(forKey: "reader_tap_layout")
                UserDefaults.standard.removeObject(forKey: "app_language")
                UserDefaults.standard.removeObject(forKey: "AppleLanguages")
            }
            var databasePath = dbURL.path
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-uitest-database-failure") {
                // 走真实的打开失败路径，测试不能绕过错误处理直接指定界面状态。
                databasePath = "/dev/null/legado-startup-test.db"
            }
            #endif
            database = try AppDatabase.open(at: databasePath)

        let queue = database.dbQueue
        books = BookRepository(db: queue)
        sources = BookSourceRepository(db: queue)
        search = SearchRepository(db: queue)
        bookmarks = BookmarkRepository(db: queue)
        rss = RssRepository(db: queue)
        cache = CacheRepository(db: queue)
        system = SystemRepository(db: queue)
        httpClient = HttpClient()
        httpClient.userAgentProvider = { UserDefaults.standard.string(forKey: "http_user_agent") }
        HttpClient.setCustomHosts(CustomHosts(UserDefaults.standard.string(forKey: "custom_hosts") ?? ""))
        contentStore = ChapterContentStore()
        tts = TtsViewModel()
        localPassword = LocalPassword()
        cookieBox = CookieProviderBox(repo: cache)
        // 替换规则 JS 超时 → 弃用缓存的执行器（下次惰性重建新 engine）；回调可能来自任意线程，切回主线程处理
        ContentProcessor.onExecutorTimeout = { [weak self] oid in
            Task { @MainActor in
                self?.discardReplaceRuleJsExecutor(oid: oid)
            }
        }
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
        // UI 测试确定性：-uitest-seed-login 预置一个带 loginUrl（本地 mock 登录页）的书源
        if ProcessInfo.processInfo.arguments.contains("-uitest-seed-login") {
            try? seedLoginSourceUITestData()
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
        // UI 测试确定性：-uitest-seed-source-group 预置带分组的书源（书源分组管理 UI 测试）
        if ProcessInfo.processInfo.arguments.contains("-uitest-seed-source-group") {
            try? seedSourceGroupUITestData()
        }
        // UI 测试确定性：-uitest-seed-share 写入一个 Share 收件箱任务文件（验证主 App 消费/删除通道）
        if ProcessInfo.processInfo.arguments.contains("-uitest-seed-share") {
            seedShareInboxUITestData()
        }
        // WebDAV 自动备份（配置默认关闭；启动后每分钟检查）
        let backup = WebDavAutoBackup(container: self)
        backup.start()
        autoBackup = backup
        // 书架自动刷新（配置默认关闭；启动后每分钟检查到期网络书）
        let shelfRefresh = ShelfAutoRefresher(container: self)
        shelfRefresh.start()
        shelfAutoRefresh = shelfRefresh
        // 规则订阅自动更新（配置默认关闭；启动后每分钟检查到期规则订阅）
        let ruleSubRefresh = RuleSubAutoRefresher(container: self)
        ruleSubRefresh.start()
        ruleSubAutoRefresh = ruleSubRefresh
        // 阶段 2.1：启动清理缓存——「启动时清理过期缓存」开关开启时执行一次（异步、失败静默）。
        // 清理动作本体在 CacheRepository.cleanupExpired()（Core 已有单测）；此处仅按开关触发一次。
        if UserDefaults.standard.bool(forKey: "cleanup_cache_on_launch") {
            let cacheRepo = cache
            Task.detached { try? cacheRepo.cleanupExpired() }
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

    /// 预置带分组的书源（书源分组管理 UI 测试，零网络）
    private func seedSourceGroupUITestData() throws {
        let seed: [(String, String, String?)] = [
            ("https://g1.example.com", "组A源1", "小说"),
            ("https://g2.example.com", "组A源2", "小说"),
            ("https://g3.example.com", "组B源", "漫画"),
            ("https://g4.example.com", "无组源", nil),
        ]
        for (url, name, group) in seed {
            var s = BookSource(bookSourceUrl: url, bookSourceName: name, bookSourceGroup: group)
            s.searchUrl = "https://g.example.com/search"
            try sources.saveSource(s)
        }
    }

    /// 预置 Share 收件箱任务文件（清空旧收件箱，保证 UI 测试确定性）。
    private func seedShareInboxUITestData() {
        guard let dir = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "group.io.legado.app") else { return }
        let inbox = dir.appendingPathComponent(ShareImportInbox.directoryName, isDirectory: true)
        try? FileManager.default.removeItem(at: inbox)
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(ShareImportInbox.legacyFileName))
        let text = #"{"bookSourceUrl":"https://share-ui.example","bookSourceName":"分享源","enabled":true}"#
        _ = try? ShareImportInbox.enqueue(text: text, in: dir)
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
        bookmark.bookUrl = "loc://uitest/reader"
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

    /// 预置一个带 loginUrl（本地 bundle mock 登录页，file://）的书源，供书源登录 WebView UI 测试。
    /// 确保 sources.first 是该源，这样 SourceLoginView 默认选中并展示登录页 WebView。
    private func seedLoginSourceUITestData() throws {
        var login = BookSource()
        login.bookSourceUrl = "https://uitest-login-source.com"
        login.bookSourceName = "UI登录源"
        login.customOrder = -1 // 保证排在最前，SourceLoginView 默认选中它
        login.enabled = true
        login.enabledExplore = true
        login.loginUrl = Self.mockLoginPageURL()
        login.loginCheckJs = nil
        try sources.saveSource(login)
    }

    /// bundle 内 mock 登录页的 file:// URL（UI 测试用；不存在则回退空串）
    private static func mockLoginPageURL() -> String {
        if let url = Bundle.main.url(forResource: "mock-login", withExtension: "html") {
            return url.absoluteString
        }
        return ""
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

        let baseContents = [
            "夜已深，漆黑一片，景物不可见。但山中并不宁静，猛兽咆哮，震动山河，万木摇颤，乱叶簌簌坠落。\n\n这是一段用于 UI 自动化测试的正文内容，长度足够长以验证阅读器分页渲染效果，同时包含多段落以验证段落换行是否正常显示。\n\n群山万壑间，洪荒猛兽横行，第三段用于验证多段落文本在阅读页中的换行渲染，确保每个段落都从新行开始。",
            "第二章 测试内容，同样足够长的正文文本用于阅读器验证，确保分页与翻页正常工作。\n\n这是第二章的第二个段落，用于验证切换章节后多段落渲染依然正确。"
        ]
        let longFeed = ProcessInfo.processInfo.arguments.contains("-uitest-reader-long-feed")
        let contents = baseContents.enumerated().map { index, text in
            longFeed ? Array(repeating: text, count: index == 0 ? 4 : 10).joined(separator: "\n\n") : text
        }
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

    /// WebBook 调用上下文（注入 webJs 执行器与登录 Cookie 提供者，webView/webJs 选项书源可用）
    func webBookContext() -> WebBook.Context {
        var context = WebBook.Context(client: httpClient)
        context.webJsExecutor = WKWebViewJsExecutor()
        context.cookieProvider = { [cookieBox] url in
            cookieBox.cookie(for: url)
        }
        return context
    }

    /// 级联删除书籍：书（外键级联章节）+ 该书书签（按 bookUrl）+ 章节内容缓存文件（遗留1）+ 自定义封面文件（任务5）
    func deleteBookCascading(_ bookUrl: String) {
        try? books.deleteBook(bookUrl)
        try? bookmarks.deleteBookmarks(bookUrl: bookUrl)
        try? contentStore.deleteBook(bookUrl: bookUrl)
        CustomCoverStore.deleteCover(for: bookUrl)
    }

    /// B11 规则订阅应用（手动/自动更新共用）：抓取 URL → 按 type 解析 → 保存对应仓库。
    /// 只改规则内容，不写 ruleSubs 订阅记录记录本身。解析/写库在后台任务执行。
    func applyRuleSub(url: String, type: Int64) async -> (applied: Int, error: String?) {
        do {
            let text = try await BookSourceImporter.fetchText(url: url, client: httpClient)
            let service = RuleSubscriptionService(importService:
                ImportService(sources: sources, rss: rss, search: search, system: system))
            return await Task.detached(priority: .utility) {
                service.apply(text: text, type: type)
            }.value
        } catch {
            return (0, error.localizedDescription)
        }
    }

    /// 通用导入（深链 / 剪贴板口令 / Web 端入口）：按内容自动识别类型并写入对应仓库。
    @discardableResult
    func importContent(_ text: String) -> (kind: ImportKind, count: Int, error: String?) {
        ImportService(sources: sources, rss: rss, search: search, system: system).importText(text)
    }

    /// B5-3：消费 Share 扩展经 App Group 共享文件投递的内容。
    /// 每个分享是独立任务文件；逐条导入，成功才删除，失败保留待下次重试。
    /// 文件读取 + 解析 + 写库全部在后台任务执行（避免主线程做重活）。
    /// 返回导入结果提示（无待处理文件返回 nil）。
    @discardableResult
    func importShareFile() async -> String? {
        let consumer = ShareInboxConsumer(importService:
            ImportService(sources: sources, rss: rss, search: search, system: system))
        return await Task.detached(priority: .userInitiated) {
            guard let dir = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: AppGroup.id) else { return nil }
            let report = consumer.consume(in: dir)
            guard !report.isBusy, !report.isEmpty else { return nil }
            let imported = report.imported
            let failures = report.failures.map(\.message)
            if failures.isEmpty { return String(localized: "已导入 \(imported) 个内容") }
            if imported == 0 {
                return String(localized: "导入失败：\(failures.first ?? "")（文件已保留，稍后重试）")
            }
            return String(localized: "已导入 \(imported) 个内容，另有 \(failures.count) 个失败（已保留待重试）")
        }.value
    }

    /// 导入本地文件为书籍（文件关联 / onOpenURL 用），成功返回书名。
    /// TXT/EPUB 解析与写库在后台任务执行，避免大文件阻塞主线程。
    @discardableResult
    func importLocalFile(at url: URL) async -> String? {
        try? await importLocalFileThrowing(at: url)
    }

    func importLocalFileThrowing(at url: URL) async throws -> String {
        let books = self.books
        let contentStore = self.contentStore
        let system = self.system
        return try await Task.detached(priority: .userInitiated) {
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
        }.value
    }

    /// 立即补跑一次自动任务（前台激活 / 系统后台刷新）。
    /// - Parameter allowInBackground: 系统后台刷新传 true（BGTask 允许后台执行）；
    ///   进程内 60s 轮询只在 App 活跃时执行。
    func runAutoTasksNow(allowInBackground: Bool = false) async {
        await autoBackup?.runNow(allowInBackground: allowInBackground)
        await shelfAutoRefresh?.runNow(allowInBackground: allowInBackground)
        await ruleSubAutoRefresh?.runNow(allowInBackground: allowInBackground)
    }
}

/// TTS 的 SwiftUI 桥接（TtsController 为纯逻辑类）
@MainActor
final class TtsViewModel: ObservableObject {
    @Published private(set) var state: TtsController.State = .idle
    @Published private(set) var currentIndex = 0
    @Published var rate: Float = UserDefaults.standard.object(forKey: "tts_rate") as? Float ?? 0.5
    @Published var pitch: Float = UserDefaults.standard.object(forKey: "tts_pitch") as? Float ?? 1.0
    /// 定时停止剩余秒数（nil 未开启；P1-4）
    @Published private(set) var timerRemaining: Int?
    /// 朗读队列自然结束回调（用于阅读器自动切章）
    var onFinished: ((UUID) -> Void)?
    /// 是否为「朗读选中」短读（结束时不应自动切下一章）
    private(set) var isReadingSelection = false
    /// 当前朗读句在整章文本中的全局 UTF-16 范围（nil 未朗读；用于高亮与自动翻页；4.6）
    @Published private(set) var highlightRange: NSRange?
    /// 当前朗读段落下标（整章段落序列下标；4.6）
    @Published private(set) var highlightParagraph: Int?

    private var controller: TtsController
    private var texts: [String] = []
    /// 当前朗读整章的句子/段落映射（4.6）。朗读选中片段时为 nil。
    private var segments: ReadAloudSegments?
    private var timerTask: Task<Void, Never>?

    init(engine: (any TtsEngine)? = nil) {
        if let engine {
            controller = TtsController(engine: engine)
        } else {
            controller = TtsController(engine: AVSpeechTtsEngine())
        }
        controller.rate = UserDefaults.standard.object(forKey: "tts_rate") as? Float ?? 0.5
        controller.pitch = UserDefaults.standard.object(forKey: "tts_pitch") as? Float ?? 1.0
        wireController()
    }

    /// 切换 TTS 引擎（如 HTTP TTS 配置）
    func setEngine(_ engine: any TtsEngine) {
        let wasActive = controller.isActive
        controller.stop()
        controller = TtsController(engine: engine)
        controller.rate = rate
        controller.pitch = pitch
        wireController()
        if wasActive, !texts.isEmpty {
            controller.start(texts)
        }
    }

    /// 统一接线控制器回调（初始化/切换引擎共用）。
    private func wireController() {
        controller.onStateChange = { [weak self] state, index in
            guard let self else { return }
            self.state = state
            self.currentIndex = index
            if state == .idle {
                self.highlightRange = nil
                self.highlightParagraph = nil
            } else if state == .playing {
                self.updateParagraphHighlight(index)
            }
        }
        // 自动续章只响应对列自然结束；手动 stop 不再触发（停止朗读不应跳到下一章）
        let wiredController = controller
        controller.onComplete = { [weak self, weak wiredController] in
            guard let self, let wiredController, self.controller === wiredController else { return }
            self.onFinished?(wiredController.sessionID)
        }
        controller.onCurrentRange = { [weak self] range in
            self?.handleSpeakRange(range)
        }
    }

    /// 朗读文本（按段落分段；整章，启用高亮映射）
    func speak(_ text: String) {
        isReadingSelection = false
        enqueue(text, buildHighlight: true)
    }

    /// 朗读选中的一段/一词（短读；结束后不自动切章，见 advanceForTTS 的 isReadingSelection 分支）。
    /// 不进入整章高亮映射（highlightRange 置空，避免错误高亮）。
    func speakSelection(_ text: String) {
        isReadingSelection = true
        enqueue(text, buildHighlight: false)
    }

    private func enqueue(_ text: String, buildHighlight: Bool) {
        let paragraphs = text.components(separatedBy: "\n").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        guard !paragraphs.isEmpty else { return }
        texts = paragraphs
        if buildHighlight {
            segments = ReadAloudMapper.segments(for: text)
            highlightParagraph = nil
            highlightRange = nil
        } else {
            segments = nil
            highlightRange = nil
            highlightParagraph = nil
        }
        controller.rate = rate
        controller.pitch = pitch
        controller.start(texts)
    }

    /// 取消「朗读选中」标记（读完或手动停止后调用）。
    func clearSelectionReading() {
        isReadingSelection = false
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

    /// 当前朗读段数
    var segmentCount: Int { texts.count }

    /// 当前朗读段下标（整章段落序列下标；供高亮定位）
    var currentParagraph: Int { controller.currentIndex }

    // MARK: - 朗读高亮映射（4.6）

    /// 随段切换更新「当前段落」级高亮（在 willSpeakRange 尚未给出的间隙按段渲染）。
    private func updateParagraphHighlight(_ index: Int) {
        guard let segments else { return }
        highlightParagraph = index
        highlightRange = segments.paragraphGlobalRange(index)
    }

    /// AVSpeech willSpeakRange：把段内范围映射为整章句子范围并发布。
    private func handleSpeakRange(_ range: NSRange) {
        guard !isReadingSelection, let segments else { return }
        guard let sentence = segments.sentence(forParagraph: controller.currentIndex, rangeInParagraph: range) else { return }
        highlightRange = sentence.globalRange
        highlightParagraph = sentence.paragraphIndex
    }

    /// 下一段（越界无操作）
    func nextSegment() {
        controller.jump(to: currentIndex + 1)
    }

    /// 上一段（越界无操作）
    func previousSegment() {
        controller.jump(to: currentIndex - 1)
    }

    /// 开启定时停止（分钟），超时自动停止；0 取消（P1-4）
    func startTimer(minutes: Int) {
        controller.startTimer(minutes * 60)
        updateRemaining()
        startTicking()
    }

    func cancelTimer() {
        controller.cancelTimer()
        timerRemaining = nil
        timerTask?.cancel()
        timerTask = nil
    }

    /// 每秒检查定时并刷新剩余时间
    private func startTicking() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self else { return }
                self.controller.tick()
                self.updateRemaining()
            }
        }
    }

    private func updateRemaining() {
        guard let deadline = controller.timerDeadline else {
            timerRemaining = nil
            return
        }
        let remain = Int(deadline.timeIntervalSince(Date()))
        timerRemaining = max(remain, 0)
    }

    var isActive: Bool { controller.isActive }
    /// 自然完成保持身份；停止、重启、跳段或换引擎使等待中的自动续章失效。
    var sessionID: UUID { controller.sessionID }
}

/// 非隔离的登录 Cookie 读取盒：网络线程从 cookies 表按书源 URL 读取 Cookie。
/// （GRDB DatabaseQueue 线程安全；避免 @MainActor AppContainer 被跨线程访问）
final class CookieProviderBox {
    private let repo: CacheRepository

    init(repo: CacheRepository) {
        self.repo = repo
    }

    func cookie(for url: String) -> String? {
        try? repo.getCookie(url: url)
    }
}
