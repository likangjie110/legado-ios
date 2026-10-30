import Foundation

/// WebBook 调度层（移植 Android `WebBook.kt` + `BookList`/`BookInfo`/`BookChapterList`/`BookContent`）。
///
/// 每次调用按书源创建独立 bridge + JS 引擎（等价 Android 按 BaseSource 注入）。
public enum WebBook {

    // MARK: - 上下文

    public struct Context {
        public var client: HttpClient
        public var onLog: ((String) -> Void)?
        /// webJs 执行器（webView/webJs 选项用；App 内传 WKWebViewJsExecutor）
        public var webJsExecutor: (any WebJsExecutor)?
        /// 登录 Cookie 提供者：按书源 URL 返回 Cookie 字符串（有值时注入请求头）。
        /// 由 App 注入（读 cookies 表），Core 保持纯净。
        public var cookieProvider: ((String) -> String?)?
        public init(client: HttpClient = HttpClient(),
                    onLog: ((String) -> Void)? = nil,
                    webJsExecutor: (any WebJsExecutor)? = nil,
                    cookieProvider: ((String) -> String?)? = nil) {
            self.client = client
            self.onLog = onLog
            self.webJsExecutor = webJsExecutor
            self.cookieProvider = cookieProvider
        }
    }

    public enum WebBookError: Error {
        case searchUrlEmpty
    }

    /// 媒体书源正文结果（视频/音频）。
    ///
    /// - `playUrl`：真实媒体播放地址（content rule 解析；JSON 数组源已取首项）。
    /// - `danmaku`：视频弹幕数据（\(subContent, http 开头已拉取)，nil 表示无）。
    /// - `lyric`：音频歌词文本（\(subContent, http 开头已拉取)，nil 表示无）。
    public struct MediaContent {
        public var playUrl: String
        public var danmaku: String?
        public var lyric: String?

        public init(playUrl: String, danmaku: String? = nil, lyric: String? = nil) {
            self.playUrl = playUrl
            self.danmaku = danmaku
            self.lyric = lyric
        }
    }

    /// 内部：正文分析原始结果（含请求后 baseUrl，供 subContent 拉取用）。
    private struct RawContent {
        var content: String
        var subContent: String?
        var baseUrl: String
    }

    // MARK: - 书源匹配（bookUrlPattern）

    /// 按 `bookUrlPattern` 正则匹配 URL 对应的书源（多个 pattern 以 `|` 分隔；未配置 pattern 不匹配）。
    public static func matchSource(url: String, sources: [BookSource]) -> BookSource? {
        sources.first { source in
            guard let pattern = source.bookUrlPattern, !pattern.isEmpty else { return false }
            return url.range(of: pattern, options: .regularExpression) != nil
        }
    }

    // MARK: - 搜索

    public static func searchBookAwait(
        bookSource: BookSource,
        key: String,
        page: Int = 1,
        context: Context = .init()
    ) async throws -> [SearchBook] {
        guard let searchUrl = bookSource.searchUrl, !searchUrl.isEmpty else {
            throw WebBookError.searchUrlEmpty
        }
        await prepareRemoteJsLib(bookSource, context: context)
        let (bridge, engine) = makeEngine(bookSource: bookSource, context: context)
        let analyzeUrl = makeAnalyzeUrl(
            mUrl: searchUrl, key: key, page: page,
            baseUrl: bookSource.bookSourceUrl, bridge: bridge, engine: engine, context: context, sourceUrl: bookSource.bookSourceUrl, sourceHeader: bookSource.header
        )
        analyzeUrl.initUrl()
        let res = try await analyzeUrl.getStrResponse()
        let finalRes = try await runLoginCheckJs(bookSource, analyzeUrl: analyzeUrl, response: res)
        return try analyzeBookList(
            bookSource: bookSource, analyzeUrl: analyzeUrl,
            baseUrl: finalRes.url, body: finalRes.body, isSearch: true,
            bridge: bridge, engine: engine
        )
    }

    // MARK: - 发现

    public static func exploreBookAwait(
        bookSource: BookSource,
        url: String,
        page: Int = 1,
        context: Context = .init()
    ) async throws -> [SearchBook] {
        await prepareRemoteJsLib(bookSource, context: context)
        let (bridge, engine) = makeEngine(bookSource: bookSource, context: context)
        let analyzeUrl = makeAnalyzeUrl(
            mUrl: url, page: page,
            baseUrl: bookSource.bookSourceUrl, bridge: bridge, engine: engine, context: context, sourceUrl: bookSource.bookSourceUrl, sourceHeader: bookSource.header
        )
        analyzeUrl.initUrl()
        let res = try await analyzeUrl.getStrResponse()
        let finalRes = try await runLoginCheckJs(bookSource, analyzeUrl: analyzeUrl, response: res)
        return try analyzeBookList(
            bookSource: bookSource, analyzeUrl: analyzeUrl,
            baseUrl: finalRes.url, body: finalRes.body, isSearch: false,
            bridge: bridge, engine: engine
        )
    }

    // MARK: - 书籍详情

    public static func getBookInfoAwait(
        bookSource: BookSource,
        book: Book,
        canReName: Bool = true,
        context: Context = .init()
    ) async throws -> Book {
        await prepareRemoteJsLib(bookSource, context: context)
        let (bridge, engine) = makeEngine(bookSource: bookSource, context: context)
        let analyzeUrl = makeAnalyzeUrl(
            mUrl: book.bookUrl, baseUrl: bookSource.bookSourceUrl,
            bridge: bridge, engine: engine, context: context, sourceUrl: bookSource.bookSourceUrl, sourceHeader: bookSource.header
        )
        analyzeUrl.initUrl()
        let res = try await analyzeUrl.getStrResponse()
        let finalRes = try await runLoginCheckJs(bookSource, analyzeUrl: analyzeUrl, response: res)
        return analyzeBookInfo(
            bookSource: bookSource, book: book,
            baseUrl: finalRes.url, body: finalRes.body, canReName: canReName,
            bridge: bridge, engine: engine
        )
    }

    // MARK: - 目录

    /// 目录分页抓取页数上限（达到上限且仍有下一页时标记 truncated）。
    public static let maxTocPages = 20

    /// 目录抓取结果：合并后的章节（index 连续）与页数截断标记。
    public struct ChapterListResult: Equatable {
        public var chapters: [Chapter]
        public var truncated: Bool

        public init(chapters: [Chapter], truncated: Bool = false) {
            self.chapters = chapters
            self.truncated = truncated
        }
    }

    /// 拉取目录：多页合并后统一重新编号、按 URL 去重、nextTocUrl 循环时停止；
    /// 达到 `maxTocPages` 仍有下一页时返回 `truncated = true`。
    public static func getChapterListResultAwait(
        bookSource: BookSource,
        book: Book,
        context: Context = .init()
    ) async throws -> ChapterListResult {
        await prepareRemoteJsLib(bookSource, context: context)
        let (bridge, engine) = makeEngine(bookSource: bookSource, context: context)
        // preUpdateJs
        if let preUpdateJs = bookSource.getTocRule()?.preUpdateJs, !preUpdateJs.isEmpty {
            let rule = AnalyzeRule(variables: [:], source: bridge, engine: engine)
            _ = rule.evalJS(preUpdateJs)
        }
        var chapters: [Chapter] = []
        var seenChapterURLs = Set<String>()
        var visitedTocURLs = Set<String>()
        var tocUrl = book.tocUrl.isEmpty ? book.bookUrl : book.tocUrl
        var page = 0
        var truncated = false
        while true {
            guard page < maxTocPages else {
                truncated = true
                break
            }
            // nextTocUrl 指向已抓取过的页 → 站点分页成环，停止（不算页数截断）
            guard visitedTocURLs.insert(tocUrl).inserted else { break }
            let analyzeUrl = makeAnalyzeUrl(
                mUrl: tocUrl, baseUrl: bookSource.bookSourceUrl,
                bridge: bridge, engine: engine, context: context, sourceUrl: bookSource.bookSourceUrl, sourceHeader: bookSource.header
            )
            analyzeUrl.initUrl()
            let res = try await analyzeUrl.getStrResponse()
            let result = analyzeChapterList(
                bookSource: bookSource, book: book,
                baseUrl: res.url, body: res.body,
                bridge: bridge, engine: engine
            )
            for var chapter in result.chapters {
                let url = chapter.url
                guard !url.isEmpty, seenChapterURLs.insert(url).inserted else { continue }
                // 每页 analyzeChapterList 的 index 都从 0 开始：合并后按最终位置重排
                chapter.index = Int64(chapters.count)
                chapters.append(chapter)
            }
            guard let next = result.nextTocUrl, !next.isEmpty else { break }
            tocUrl = next
            page += 1
        }
        return ChapterListResult(chapters: chapters, truncated: truncated)
    }

    public static func getChapterListAwait(
        bookSource: BookSource,
        book: Book,
        context: Context = .init()
    ) async throws -> [Chapter] {
        try await getChapterListResultAwait(
            bookSource: bookSource, book: book, context: context
        ).chapters
    }

    // MARK: - 正文

    public static func getContentAwait(
        bookSource: BookSource,
        book: Book,
        chapter: Chapter,
        context: Context = .init()
    ) async throws -> String {
        try await analyzeContentAwait(
            bookSource: bookSource, book: book, chapter: chapter, context: context
        ).content
    }

    /// 媒体书源正文/媒体地址与弹幕/歌词（对齐 Android `BookContent` 的媒体分支）。
    ///
    /// - 视频书：`content` 为播放地址（ruleContent.content，若为 JSON 数组取首项）；
    ///   `subContent`（ruleContent.subContent，以 http 开头时先拉取）作为弹幕数据。
    /// - 音频书：`content` 为音频地址；`subContent` 作为歌词。
    /// - 播放地址为空或解析失败时回退 `chapter.url`（保留现有降级）。
    /// - 若 `chapter.url` 扩展名是直链媒体（mp3/m4a/mp4/m3u8/flac/wav/aac 等）且 content rule 无有效
    ///   播放地址选择器，则直接返回 `chapter.url`，不发起 GET（避免对整段媒体文件发请求）。
    public static func getMediaContentAwait(
        bookSource: BookSource,
        book: Book,
        chapter: Chapter,
        context: Context = .init()
    ) async throws -> MediaContent {
        let rule = bookSource.getContentRule()
        // 直链媒体地址（chapter.url 为媒体文件）且 content rule 无有效播放地址选择器：
        // chapter.url 本身就是媒体，直接返回，不发起 GET。
        if isDirectMediaURL(chapter.url) && (rule?.content ?? "").isEmpty {
            return MediaContent(playUrl: chapter.url)
        }
        // 无正文规则（目录直出媒体地址）直接回退，避免对二进制媒体文件做无意义请求。
        if (rule?.content ?? "").isEmpty && (rule?.subContent ?? "").isEmpty {
            return MediaContent(playUrl: chapter.url)
        }
        let raw = try await analyzeContentAwait(
            bookSource: bookSource, book: book, chapter: chapter, context: context
        )

        // 播放地址：content，若是 JSON 数组取首项、多行 URL 取首行；为空回退 chapter.url
        var playUrl = raw.content
        if let data = playUrl.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: data) as? [String],
           let first = arr.first {
            playUrl = first
        } else if playUrl.contains("\n"),
                  let first = playUrl.split(separator: "\n").first.map({ $0.trimmingCharacters(in: .whitespaces) }),
                  !first.isEmpty {
            playUrl = first
        }
        if playUrl.isEmpty { playUrl = chapter.url }

        var danmaku: String?
        var lyric: String?
        if let sub = raw.subContent, !sub.isEmpty {
            if sub.hasPrefix("http://") || sub.hasPrefix("https://") {
                // subContent 为 URL：先拉取（弹幕 XML / 歌词文本）
                let (bridge, engine) = makeEngine(bookSource: bookSource, context: context)
                let subUrl = AnalyzeUrl(
                    mUrl: sub,
                    baseUrl: raw.baseUrl,
                    source: bridge, engine: engine, client: context.client,
                    webJsExecutor: context.webJsExecutor
                )
                applySourceHeader(bookSource.header, to: subUrl)
                subUrl.initUrl()
                // 拉取失败或空内容 → 置 nil（与文档「nil 表示无」一致）
                if let subBody = (try? await subUrl.getStrResponse())?.body, !subBody.isEmpty {
                    if book.isAudio { lyric = subBody } else { danmaku = subBody }
                }
            } else {
                if book.isAudio { lyric = sub } else { danmaku = sub }
            }
        }
        return MediaContent(playUrl: playUrl, danmaku: danmaku, lyric: lyric)
    }

    /// 拉取章节正文（共用入口）：返回正文内容与媒体分支的 subContent（弹幕/歌词原样）。
    private static func analyzeContentAwait(
        bookSource: BookSource,
        book: Book,
        chapter: Chapter,
        context: Context
    ) async throws -> RawContent {
        await prepareRemoteJsLib(bookSource, context: context)
        let (bridge, engine) = makeEngine(bookSource: bookSource, context: context)
        let analyzeUrl = makeAnalyzeUrl(
            mUrl: chapter.url,
            baseUrl: chapter.baseUrl.isEmpty ? bookSource.bookSourceUrl : chapter.baseUrl,
            bridge: bridge, engine: engine, context: context, sourceUrl: bookSource.bookSourceUrl, sourceHeader: bookSource.header
        )
        analyzeUrl.initUrl()
        let res = try await analyzeUrl.getStrResponse()
        let analyzed = analyzeContent(
            bookSource: bookSource, book: book, chapter: chapter,
            baseUrl: res.url, body: res.body,
            bridge: bridge, engine: engine
        )
        return RawContent(
            content: analyzed.content, subContent: analyzed.subContent,
            baseUrl: res.url
        )
    }

    // MARK: - 引擎

    private static func makeEngine(bookSource: BookSource, context: Context) -> (DefaultJavaSourceBridge, LegadoScriptEngine) {
        let bridge = SourceBridgeRegistry.bridge(for: bookSource.bookSourceUrl, client: context.client)
        if let onLog = context.onLog {
            bridge.onLog = onLog
        }
        // 书源 header 同步到 java 桥：java.ajax/connect 与 AnalyzeUrl 使用同一组默认请求头
        bridge.defaultHeaders = parseSourceHeader(bookSource.header)
        let engine = LegadoScriptEngine(bridge: bridge)
        // jsLib：书源共用脚本库，须在任意规则 JS 之前求值（Android JSEngine 语义）。
        // 支持内联脚本与 http(s) 远程脚本（经 java 桥同步抓取，携带 source.header）；抓取/求值失败静默跳过。
        if let rawJsLib = bookSource.jsLib?.trimmingCharacters(in: .whitespacesAndNewlines), !rawJsLib.isEmpty {
            let script: String
            if rawJsLib.lowercased().hasPrefix("http://") || rawJsLib.lowercased().hasPrefix("https://") {
                // 远程脚本由 prepareRemoteJsLib 异步预取并缓存；未缓存（抓取失败）则跳过
                script = cachedRemoteJsLib(sourceURL: bookSource.bookSourceUrl, jsLibURL: rawJsLib) ?? ""
            } else {
                script = rawJsLib
            }
            if !script.isEmpty {
                _ = engine.evaluate(script, bindings: [:])
            }
        }
        return (bridge, engine)
    }

    /// 构建 AnalyzeUrl（统一注入源请求头、webJsExecutor 与登录 Cookie）
    private static func makeAnalyzeUrl(
        mUrl: String, key: String? = nil, page: Int? = nil,
        baseUrl: String?, bridge: DefaultJavaSourceBridge, engine: LegadoScriptEngine,
        context: Context, sourceUrl: String? = nil, sourceHeader: String? = nil
    ) -> AnalyzeUrl {
        let analyzeUrl = AnalyzeUrl(
            mUrl: mUrl, key: key, page: page, baseUrl: baseUrl,
            source: bridge, engine: engine, client: context.client,
            webJsExecutor: context.webJsExecutor
        )
        applySourceHeader(sourceHeader, to: analyzeUrl)
        // 登录 Cookie 注入（书源登录后持久化的 cookie）；优先于源 header 中的 Cookie
        if let sourceUrl, let provider = context.cookieProvider,
           let cookie = provider(sourceUrl), !cookie.isEmpty {
            analyzeUrl.addHeader("Cookie", cookie)
        }
        return analyzeUrl
    }

    /// 远程 jsLib 预取：在各异步入口先抓取并写入缓存，避免 `makeEngine` 用同步桥阻塞调用线程。
    /// 内联脚本无需预取；失败/空响应不缓存，下次调用重试。
    private static func prepareRemoteJsLib(_ bookSource: BookSource, context: Context) async {
        guard let raw = bookSource.jsLib?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.lowercased().hasPrefix("http://") || raw.lowercased().hasPrefix("https://") else { return }
        guard cachedRemoteJsLib(sourceURL: bookSource.bookSourceUrl, jsLibURL: raw) == nil else { return }
        var headers = parseSourceHeader(bookSource.header)
        if let provider = context.cookieProvider,
           let cookie = provider(bookSource.bookSourceUrl), !cookie.isEmpty {
            headers["Cookie"] = cookie
        }
        if let res = try? await context.client.request(url: raw, headers: headers),
           (200...299).contains(res.code), !res.body.isEmpty {
            storeRemoteJsLib(res.body, sourceURL: bookSource.bookSourceUrl, jsLibURL: raw)
        }
    }

    // MARK: - 远程 jsLib 缓存（按 源URL + 脚本URL，与 bridge 生命周期解耦）

    private static let remoteJsLibLock = NSLock()
    private static var remoteJsLibCache: [String: String] = [:]

    private static func remoteJsLibKey(sourceURL: String, jsLibURL: String) -> String {
        sourceURL + "|" + jsLibURL
    }

    private static func cachedRemoteJsLib(sourceURL: String, jsLibURL: String) -> String? {
        remoteJsLibLock.lock()
        defer { remoteJsLibLock.unlock() }
        return remoteJsLibCache[remoteJsLibKey(sourceURL: sourceURL, jsLibURL: jsLibURL)]
    }

    private static func storeRemoteJsLib(_ script: String, sourceURL: String, jsLibURL: String) {
        remoteJsLibLock.lock()
        defer { remoteJsLibLock.unlock() }
        if remoteJsLibCache.count >= 64 { remoteJsLibCache.removeAll() }
        remoteJsLibCache[remoteJsLibKey(sourceURL: sourceURL, jsLibURL: jsLibURL)] = script
    }

    /// 书源 `header`（JSON 字符串）→ 请求头字典。
    /// 非法 JSON 静默忽略（书源来自外部输入，不得因此崩溃）。
    private static func parseSourceHeader(_ header: String?) -> [String: String] {
        guard let header, !header.isEmpty,
              let data = header.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object.mapValues { "\($0)" }
    }

    /// 书源 `header` → 全部请求共用的请求头。
    private static func applySourceHeader(_ header: String?, to analyzeUrl: AnalyzeUrl) {
        for (key, value) in parseSourceHeader(header) {
            analyzeUrl.addHeader(key, value)
        }
    }

    /// loginCheckJs：请求后检测登录态（v1 部分实现：求值 JS，result=响应 body；
    /// Android 期望 JS 返回 StrResponse，这里忽略返回值但传播异常）
    private static func runLoginCheckJs(
        _ bookSource: BookSource,
        analyzeUrl: AnalyzeUrl,
        response: StrResponse
    ) async throws -> StrResponse {
        guard let checkJs = bookSource.loginCheckJs, !checkJs.isEmpty else { return response }
        if let result = analyzeUrl.evalJS(checkJs, result: response.body) as? StrResponse {
            return result
        }
        return response
    }

    // MARK: - 列表分析（BookList.analyzeBookList）

    private static func analyzeBookList(
        bookSource: BookSource,
        analyzeUrl: AnalyzeUrl,
        baseUrl: String,
        body: String,
        isSearch: Bool,
        bridge: JavaSourceBridge,
        engine: JSScriptExecutor
    ) throws -> [SearchBook] {
        let analyzeRule = AnalyzeRule(variables: [:], source: bridge, engine: engine)
        analyzeRule.setContent(body, baseUrl: baseUrl)

        var reverse = false
        let bookListRule: BookListRule
        if isSearch {
            bookListRule = bookSource.getSearchRule()?.asBookListRule ?? BookListRule()
        } else {
            let explore = bookSource.getExploreRule()
            if let bl = explore?.bookList, !bl.isEmpty {
                bookListRule = explore!
            } else {
                bookListRule = bookSource.getSearchRule()?.asBookListRule ?? BookListRule()
            }
        }
        var ruleList = bookListRule.bookList ?? ""
        if ruleList.hasPrefix("-") {
            reverse = true
            ruleList = String(ruleList.dropFirst())
        }
        if ruleList.hasPrefix("+") {
            ruleList = String(ruleList.dropFirst())
        }

        let collections = analyzeRule.getElements(ruleList)
        var books: [SearchBook] = []
        if collections.isEmpty && bookSource.bookUrlPattern == nil {
            // 列表为空，按详情页解析
            if let sb = getSearchItem(
                bookSource: bookSource, analyzeRule: analyzeRule,
                item: body, baseUrl: baseUrl, rule: bookListRule
            ) {
                books.append(sb)
            }
        } else {
            for item in collections {
                if let sb = getSearchItem(
                    bookSource: bookSource, analyzeRule: analyzeRule,
                    item: item, baseUrl: baseUrl, rule: bookListRule
                ) {
                    books.append(sb)
                }
            }
            // 去重
            var seen = Set<String>()
            books = books.filter { seen.insert($0.bookUrl).inserted }
            if reverse { books.reverse() }
        }
        return books
    }

    private static func getSearchItem(
        bookSource: BookSource,
        analyzeRule: AnalyzeRule,
        item: Any,
        baseUrl: String,
        rule: BookListRule
    ) -> SearchBook? {
        analyzeRule.setContent(item, baseUrl: baseUrl)
        let name = formatBookName(analyzeRule.getString(rule.name))
        guard !name.isEmpty else { return nil }
        var sb = SearchBook()
        sb.type = bookSource.getBookType()
        sb.origin = bookSource.bookSourceUrl
        sb.originName = bookSource.bookSourceName
        sb.originOrder = bookSource.customOrder
        sb.name = name
        sb.author = formatBookAuthor(analyzeRule.getString(rule.author))
        sb.kind = analyzeRule.getStringList(rule.kind)?.joined(separator: ",")
        sb.wordCount = analyzeRule.getString(rule.wordCount)
        sb.latestChapterTitle = analyzeRule.getString(rule.lastChapter)
        sb.intro = analyzeRule.getString(rule.intro)
        sb.bookUrl = analyzeRule.getString(rule.bookUrl, isUrl: true)
        sb.coverUrl = extractCoverUrl(
            standard: analyzeRule.getString(rule.coverUrl, isUrl: true),
            coverRule: bookSource.coverRule,
            analyzeRule: analyzeRule
        )
        sb.tocUrl = sb.bookUrl
        sb.time = Int64(Date().timeIntervalSince1970 * 1000)
        return sb
    }

    // MARK: - 详情分析（BookInfo.analyzeBookInfo）

    private static func analyzeBookInfo(
        bookSource: BookSource,
        book: Book,
        baseUrl: String,
        body: String,
        canReName: Bool,
        bridge: JavaSourceBridge,
        engine: JSScriptExecutor
    ) -> Book {
        let analyzeRule = AnalyzeRule(variables: [:], source: bridge, engine: engine)
        analyzeRule.setContent(body, baseUrl: baseUrl)
        let rule = bookSource.getBookInfoRule()
        // init 规则：从当前内容提取子元素后重新定位内容（对齐 analyzeRule.setContent(getElement(init))）
        if let initRule = rule?.initRule, !initRule.isEmpty {
            if let element = analyzeRule.getElement(initRule) {
                analyzeRule.setContent(element, baseUrl: baseUrl)
            }
        }
        let mCanReName = canReName && !(rule?.canReName ?? "").isEmpty
        var newBook = book
        if let name = rule?.name {
            let v = formatBookName(analyzeRule.getString(name))
            if !v.isEmpty && (mCanReName || newBook.name.isEmpty) { newBook.name = v }
        }
        if let author = rule?.author {
            let v = formatBookAuthor(analyzeRule.getString(author))
            if !v.isEmpty && (mCanReName || newBook.author.isEmpty) { newBook.author = v }
        }
        if let intro = rule?.intro {
            let v = analyzeRule.getString(intro)
            if !v.isEmpty { newBook.intro = v }
        }
        if let kind = rule?.kind {
            let v = analyzeRule.getStringList(kind)?.joined(separator: ",")
            if let v, !v.isEmpty { newBook.kind = v }
        }
        if let lastChapter = rule?.lastChapter {
            let v = analyzeRule.getString(lastChapter)
            if !v.isEmpty { newBook.latestChapterTitle = v }
        }
        // coverRule v2：封面规则优先于标准 coverUrl 规则（同源提取）。
        // 标准 coverUrl 规则缺失时，若 coverRule 提取成功同样生效。
        var coverCandidate: String?
        if let coverUrlRule = rule?.coverUrl {
            coverCandidate = analyzeRule.getString(coverUrlRule, isUrl: true)
        }
        let resolvedCover = extractCoverUrl(
            standard: coverCandidate ?? "",
            coverRule: bookSource.coverRule,
            analyzeRule: analyzeRule
        )
        if !resolvedCover.isEmpty { newBook.coverUrl = resolvedCover }
        if let tocUrl = rule?.tocUrl {
            let v = analyzeRule.getString(tocUrl, isUrl: true)
            if !v.isEmpty { newBook.tocUrl = v }
        }
        if let wordCount = rule?.wordCount {
            let v = analyzeRule.getString(wordCount)
            if !v.isEmpty { newBook.wordCount = v }
        }
        return newBook
    }

    // MARK: - 目录分析（BookChapterList.analyzeChapterList）

    private static func analyzeChapterList(
        bookSource: BookSource,
        book: Book,
        baseUrl: String,
        body: String,
        bridge: JavaSourceBridge,
        engine: JSScriptExecutor
    ) -> (chapters: [Chapter], nextTocUrl: String?) {
        let analyzeRule = AnalyzeRule(variables: [:], source: bridge, engine: engine)
        analyzeRule.setContent(body, baseUrl: baseUrl)
        let rule = bookSource.getTocRule()
        let collections = analyzeRule.getElements(rule?.chapterList ?? "")
        var chapters: [Chapter] = []
        for (index, item) in collections.enumerated() {
            analyzeRule.setContent(item, baseUrl: baseUrl)
            let url = analyzeRule.getString(rule?.chapterUrl, isUrl: true)
            if url.isEmpty { continue }
            var chapter = Chapter()
            chapter.url = url
            chapter.title = analyzeRule.getString(rule?.chapterName)
            chapter.baseUrl = baseUrl
            chapter.bookUrl = book.bookUrl
            chapter.index = Int64(index)
            chapter.isVip = analyzeRule.getString(rule?.isVip) == "1"
            chapter.isPay = analyzeRule.getString(rule?.isPay) == "1"
            chapter.isVolume = analyzeRule.getString(rule?.isVolume) == "1"
            chapters.append(chapter)
        }
        // formatJs：逐章节求值，绑定 gInt/index(1起)/chapter/title，结果作为标题
        if let formatJs = rule?.formatJs, !formatJs.isEmpty {
            for i in chapters.indices {
                var chapter = chapters[i]
                let bindings: [String: Any] = [
                    "gInt": 0,
                    "index": i + 1,
                    "title": chapter.title,
                ]
                if let v = engine.evaluate(formatJs, bindings: bindings) {
                    let s = "\(v)"
                    if !s.isEmpty { chapter.title = s }
                }
                chapters[i] = chapter
            }
        }
        var next: String?
        if let nextTocUrl = rule?.nextTocUrl, !nextTocUrl.isEmpty {
            analyzeRule.setContent(body, baseUrl: baseUrl)
            let n = analyzeRule.getString(nextTocUrl, isUrl: true)
            if !n.isEmpty { next = n }
        }
        return (chapters, next)
    }

    // MARK: - 正文分析（BookContent.analyzeContent）

    /// 正文分析结果：
    /// - `content`：正文（非媒体）或播放地址（媒体）。
    /// - `subContent`：媒体书源的弹幕数据（视频）或歌词（音频）；非媒体书源为 nil（已并入 `content`）。
    private typealias ContentResult = (content: String, subContent: String?)

    private static func analyzeContent(
        bookSource: BookSource,
        book: Book,
        chapter: Chapter,
        baseUrl: String,
        body: String,
        bridge: JavaSourceBridge,
        engine: JSScriptExecutor
    ) -> ContentResult {
        let analyzeRule = AnalyzeRule(variables: [:], source: bridge, engine: engine)
        analyzeRule.setContent(body, baseUrl: baseUrl)
        let rule = bookSource.getContentRule()
        let content = analyzeRule.getString(rule?.content)

        guard let subRule = rule?.subContent, !subRule.isEmpty else {
            return (content, nil)
        }
        let sub = analyzeRule.getString(subRule)
        guard !sub.isEmpty else {
            return (content, nil)
        }

        if book.isVideo || book.isAudio {
            // 媒体书源：subContent 为弹幕（视频）/歌词（音频），不拼入正文
            return (content, sub)
        }
        // 非媒体书源：保持原行为，拼接进正文
        return (content + "\n" + sub, nil)
    }

    // MARK: - 工具

    /// 封面 URL 提取（v2）：优先应用书源 `coverRule` 规则提取，成功则覆盖标准 coverUrl 提取。
    /// 空结果回退到标准提取；两者皆空返回 ""。委托 `CoverDisplayPolicy.resolveCoverUrl`（纯逻辑，保证与单测一致）。
    private static func extractCoverUrl(
        standard: String,
        coverRule: String?,
        analyzeRule: AnalyzeRule
    ) -> String {
        let ruleExtraction = coverRule.flatMap { !$0.isEmpty ? analyzeRule.getString($0, isUrl: true) : nil }
        return CoverDisplayPolicy.resolveCoverUrl(
            standardCoverUrl: standard.isEmpty ? nil : standard,
            coverRuleUrl: ruleExtraction
        ) ?? ""
    }

    /// 判断 URL 是否为直链媒体（按扩展名，大小写不敏感）。
    /// 用于媒体书源：当 chapter.url 本身就是可播放媒体文件时，免去对整段媒体发 GET 请求。
    private static func isDirectMediaURL(_ url: String) -> Bool {
        let ext = (url as NSString).pathExtension.lowercased()
        return ["mp3", "m4a", "mp4", "m3u8", "flac", "wav", "aac", "ogg", "opus", "m4v", "mov"].contains(ext)
    }

    /// 书名格式化（Android BookHelp.formatBookName 简化：去首尾空白与书名号）
    private static func formatBookName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func formatBookAuthor(_ author: String) -> String {
        author.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
