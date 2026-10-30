import SwiftUI
import WidgetKit
import LegadoCore

/// 阅读器容器：章节加载（本地/网络）、正文获取、目录、进度保存、TTS 接线
struct ReaderContainerView: View {
    @EnvironmentObject private var container: AppContainer
    /// 当前书籍（换源后可变）
    @State private var book: Book
    /// 进入时定位的章节（书签/全文搜索跳转用；nil 时用书内进度 durChapterIndex）
    let initialChapterIndex: Int64?
    /// 替换净化开关（init 时从 book.readConfig 读取；切换后立即重载正文）
    @State private var replaceEnabled: Bool
    /// 阅读时长统计（进入时启动、切章/离开结算）
    @State private var readTracker: ReadRecordTracker?
    /// 下载全书进度与结果提示
    @State private var downloadAllProgress: (done: Int, total: Int)?
    @State private var downloadMessage: String?
    /// 启用中的替换规则（懒加载缓存；toggle 时失效重取）
    @State private var cachedReplaceRules: [ReplaceRule]?
    /// 换源 sheet
    @State private var showChangeSource = false
    /// 已预取的章节与可见章分离；请求代次由 Core 状态模型管理。
    @State private var scrollFeed = ReaderChapterFeed()
    @State private var scrollFeedTask: Task<Void, Never>?
    @State private var ttsContinuationGate = ReaderTTSContinuationGate()
    @State private var ttsContinuationTask: Task<Void, Never>?
    @State private var isReaderVisible = false
    @AppStorage("reader_page_mode") private var readerPageMode = 0
    /// 正文加载请求身份门：切章/重载时失效旧请求，慢请求回写前必须校验，避免旧章正文写入当前章
    @State private var contentGate = ChapterContentRequestGate()

    private var isScrollMode: Bool { readerPageMode == 1 }
    /// 与 ReaderView 高亮坐标系一致的正文字本（繁简转换后）。
    /// TTS 朗读文本须与高亮/utf16Prefix/scrollParagraphs 基于同一文本，
    /// 否则开启繁简转换时自动切章朗读的是原文而高亮在转换后文本上 → 错位（P2-TTS 修复）。
    private var displayContent: String {
        let mode = ChineseConvertMode(rawValue: UserDefaults.standard.integer(forKey: "reader_chinese_mode")) ?? .none
        return ChineseConverter.convert(chapterContent, mode: mode)
    }

    init(book: Book, initialChapterIndex: Int64? = nil) {
        _book = State(initialValue: book)
        self.initialChapterIndex = initialChapterIndex
        _replaceEnabled = State(initialValue: book.useReplaceRule)
        _titleText = State(initialValue: book.name)
    }

    @State private var chapters: [Chapter] = []
    /// 各章分页数（已加载章节记录实际值；0 表示未知，用当前章估算）
    @State private var chapterPageCounts: [Int] = []
    @State private var chapterContent = ""
    /// 章节标题（替换净化后；后台求值回主线程写缓存，body 渲染期不阻塞）。
    /// 初始为书名，加载/切章后由 `updateTitle()` 异步更新。
    @State private var titleText = ""
    @State private var currentIndex = 0
    @State private var loading = true
    @State private var showTOC = false
    @State private var loadError: String?
    /// 正文加载失败（区别于 loadError：不混入正文流，独立错误态展示）
    @State private var contentError: String?
    /// 切章时正文加载中（ReaderView 显示遮罩，保留旧正文避免闪空）
    @State private var loadingContent = false
    /// 长按选词 → 查词（sheet 展示词典查询结果）
    @State private var lookupWord: LookupWordEntry?
    /// 当前章书签（time 非 nil 表示已添加；切章复位）
    @State private var bookmarkTime: Int64?
    /// B7：添加书签时弹编辑框（待编辑的新书签；保存才入库）
    @State private var addBookmark: Bookmark?
    /// B8：横竖屏锁定（0 自动 / 1..5 见 LegadoOrientation.mask）
    @AppStorage("reader_orientation") private var readerOrientation = 0
    @State private var isBookmarked = false
    /// P2-F：页内位置（当前页码）与本章起始页（进入恢复用）
    @State private var currentPage = 0
    @State private var initialPage = 0

    private var currentChapter: Chapter? {
        chapters.indices.contains(currentIndex) ? chapters[currentIndex] : nil
    }

    private func chapterID(at index: Int) -> ReaderChapterFeed.ChapterID? {
        guard chapters.indices.contains(index) else { return nil }
        return .init(index: index, url: chapters[index].url)
    }

    /// 未知章节页数的估算值（以当前章实际页数为代表；无数据时按 1 页）
    private var estimatedPageCount: Int {
        let known = chapterPageCounts.indices.contains(currentIndex) ? chapterPageCounts[currentIndex] : 0
        return max(known, 1)
    }

    private func pageCount(for index: Int) -> Int {
        guard chapterPageCounts.indices.contains(index) else { return estimatedPageCount }
        let count = chapterPageCounts[index]
        return count > 0 ? count : estimatedPageCount
    }

    private var totalBookPages: Int {
        chapters.indices.reduce(0) { $0 + pageCount(for: $1) }
    }

    private var globalPageOffset: Int {
        chapters.indices.filter { $0 < currentIndex }.reduce(0) { $0 + pageCount(for: $1) }
    }

    /// 全书页索引 → (章节, 章内页)：按已加载实际页数 + 未知章估算页数定位
    private func jumpToGlobalPage(_ global: Int) {
        guard !chapters.isEmpty else { return }
        var acc = 0
        for index in chapters.indices {
            let count = pageCount(for: index)
            if global < acc + count {
                goChapter(index, page: max(global - acc, 0))
                return
            }
            acc += count
        }
        if let last = chapters.indices.last {
            goChapter(last, page: max(pageCount(for: last) - 1, 0))
        }
    }

    var body: some View {
        Group {
            if loading {
                VStack(spacing: 10) {
                    ProgressView("加载章节…")
                }
            } else if let loadError, chapters.isEmpty {
                // 目录加载失败：错误 + 重试 + 加入书架（避免"转圈/占位"死胡同）
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title)
                        .foregroundStyle(.secondary)
                    Text(loadError)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Text("可能原因：书源无法访问、目录规则不完整或网络异常。可将书籍加入书架，稍后在书架上重试。")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    HStack(spacing: 12) {
                        Button("重试") { retryLoad() }
                            .buttonStyle(.borderedProminent)
                        if !isOnShelf {
                            Button("加入书架") { addToShelf() }
                                .buttonStyle(.bordered)
                        }
                    }
                }
            } else if chapters.isEmpty {
                PlaceholderView(title: String(localized: "暂无章节"), systemImage: "list.bullet", message: String(localized: "无法获取目录"))
                    .overlay(alignment: .bottom) {
                        VStack(spacing: 8) {
                            if !isOnShelf {
                                Button("加入书架") { addToShelf() }
                                    .buttonStyle(.bordered)
                            }
                            Button("重新加载") { retryLoad() }
                                .buttonStyle(.bordered)
                        }
                        .padding(.bottom, 32)
                    }
            } else {
                ReaderView(
                    title: titleText,
                    content: chapterContent,
                    contentError: contentError,
                    onRetryContent: { retryContent() },
                    loadingContent: loadingContent || ttsContinuationGate.request != nil,
                    canStartTTS: !loadingContent && contentError == nil,
                    isBookmarked: isBookmarked,
                    onToggleBookmark: { toggleBookmark() },
                    initialPage: initialPage,
                    onPageChange: { currentPage = $0 },
                    tts: container.tts,
                    onPrevChapter: { goChapter(currentIndex - 1) },
                    onNextChapter: { goChapter(currentIndex + 1) },
                    onOpenTOC: { showTOC = true },
                    onDownload: book.origin.hasPrefix("loc_") ? nil : { downloadCurrentChapter() },
                    replaceEnabled: replaceEnabled,
                    onToggleReplace: { toggleReplace() },
                    onDownloadAll: book.origin.hasPrefix("loc_") ? nil : { downloadAllBook() },
                    onChangeSource: book.origin.hasPrefix("loc_") ? nil : { showChangeSource = true },
                    chapterIndex: currentIndex,
                    chapterCount: max(chapters.count, 1),
                    onJumpChapter: { goChapter($0) },
                    globalPageOffset: globalPageOffset,
                    totalBookPages: max(totalBookPages, 1),
                    onJumpToGlobalPage: { jumpToGlobalPage($0) },
                    onPageCountChange: { count in
                        if chapterPageCounts.indices.contains(currentIndex) {
                            chapterPageCounts[currentIndex] = count
                        }
                    },
                    scrollFeed: scrollFeed.entries,
                    scrollFeedGeneration: scrollFeed.generation,
                    hasMoreFeed: (scrollFeed.entries.last?.id.index ?? currentIndex) + 1 < chapters.count,
                    onVisibleChapterChange: { [generation = scrollFeed.generation] chapter in
                        showFeedChapter(chapter, generation: generation)
                    },
                    onFeedEnd: { loadNextIntoFeed() },
                    onLookup: { word in lookupWord = LookupWordEntry(word: word) }
                )
            }
        }
        .navigationTitle(book.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .sheet(item: $addBookmark) { bm in
            NavigationStack {
                BookmarkEditView(bookmark: bm, allowDelete: false) { saved in
                    saveNewBookmark(saved)
                    addBookmark = nil
                } onDelete: {
                    addBookmark = nil
                }
            }
        }
        .onAppear {
            isReaderVisible = true
            LegadoOrientation.current = LegadoOrientation.mask(for: readerOrientation)
        }
        .onChange(of: currentChapter?.title ?? book.name) { _ in
            updateTitle()
        }
        .onDisappear { LegadoOrientation.current = .allButUpsideDown }
        .onChange(of: readerPageMode) { _ in
            cancelTTSContinuation()
            resetFeedToCurrentChapter()
        }
        .onReceive(container.tts.$state) { _ in
            // stop（包括 idle 时定时停止）、新起播和 jump 都更换 session。
            if let request = ttsContinuationGate.request,
               request.sessionID != container.tts.sessionID {
                cancelTTSContinuation()
            }
        }
        .task {
            container.tts.onFinished = { session in
                self.scheduleTTSContinuation(completedSessionID: session)
            }
            await load()
        }
        // P0：阅读时长统计——进入启动，每 30s 结算一次（离开自动取消）
        .task {
            let tracker = ReadRecordTracker(repo: container.system)
            tracker.start(bookName: book.name)
            readTracker = tracker
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                tracker.flush()
            }
        }
        .onDisappear {
            isReaderVisible = false
            cancelTTSContinuation()
            resetFeed()
            contentGate.invalidate()
            container.tts.onFinished = nil
            readTracker?.stop()
            saveProgress() // P2-F：离开阅读器保存页内位置
        }
        .sheet(isPresented: $showTOC) {
            TOCView(
                chapters: chapters,
                currentIndex: currentIndex,
                book: book,
                bookmarks: (try? container.bookmarks.bookmarks(
                    bookUrl: book.bookUrl, bookName: book.name, bookAuthor: book.author)) ?? []
            ) { index in
                goChapter(index)
            } onSelectBookmark: { bm in
                let page = Int(bm.chapterPos)
                let idx = Int(bm.chapterIndex)
                if chapters.indices.contains(idx) {
                    goChapter(idx, page: page)
                } else if let found = chapters.firstIndex(where: { $0.title == bm.chapterName }) {
                    goChapter(found, page: page)
                }
            } onSaveBookmark: { updated in
                try? container.bookmarks.saveBookmark(updated)
                if bookmarkTime == updated.time {
                    bookmarkTime = updated.time
                }
            } onDeleteBookmark: { time in
                try? container.bookmarks.deleteBookmark(time: time)
                if bookmarkTime == time {
                    bookmarkTime = nil
                    isBookmarked = false
                }
            }
        }
        .sheet(isPresented: $showChangeSource) {
            ChangeSourceView(book: book) { next in
                applyChangedSource(next)
            }
            .environmentObject(container)
        }
        .sheet(item: $lookupWord) { entry in
            DictLookupView(word: entry.word)
                .environmentObject(container)
        }
        .overlay {
            // P0：下载全书进度遮罩
            if let downloadAllProgress {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView("下载 \(downloadAllProgress.done)/\(downloadAllProgress.total) 章")
                            .tint(.white)
                        Text("已跳过已缓存章节")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .toast(downloadMessage)
    }

    // MARK: - 数据流

    private func load() async {
        if book.origin.hasPrefix("loc_") {
            // 本地书：章节在导入时已入库
            chapters = (try? container.books.chapters(bookUrl: book.bookUrl)) ?? []
        } else {
            // 网络书：先拉取书籍详情（应用 ruleBookInfo.tocUrl），再获取目录
            // （对齐 Android 打开书籍流程；部分 API 书源的目录 URL 与详情页不同）
            if let source = try? container.sources.getSource(book.origin) {
                do {
                    let infoBook = try await WebBook.getBookInfoAwait(
                        bookSource: source, book: book, context: container.webBookContext()
                    )
                    let result = try await WebBook.getChapterListResultAwait(
                        bookSource: source, book: infoBook, context: container.webBookContext()
                    )
                    try? container.books.saveChapters(result.chapters)
                    chapters = result.chapters
                    if result.truncated {
                        downloadMessage = String(
                            localized: "目录页数超过上限，已截断（\(result.chapters.count) 章）")
                    }
                } catch {
                    loadError = error.localizedDescription
                }
            } else {
                loadError = String(localized: "未找到书源 \(book.origin)")
            }
        }
        currentIndex = min(Int(initialChapterIndex ?? book.durChapterIndex), max(chapters.count - 1, 0))
        // P2-F：恢复上次页内位置（ReaderView 用 initialPage 定位）
        initialPage = Int(book.durChapterPos)
        chapterPageCounts = Array(repeating: 0, count: chapters.count)
        // 修复网络书首次打开首页空白：正文就绪后再结束 loading，避免 ReaderView 先以空内容出现、
        // 网络正文晚到后动态插入 TabView 触发 UIPageViewController 首屏懒加载缺陷。
        if !chapters.isEmpty {
            await loadContent()
        }
        updateTitle() // 首次进入/重载后异步刷新标题（body 渲染期不阻塞）
        loading = false
        // B13：打开书/重新加载后刷新 Widget「最近阅读」
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// 加载当前章正文。返回是否仍对应当前章（false = 已被切章/重载取代，调用方不得继续消费文本）。
    @discardableResult
    private func loadContent() async -> Bool {
        guard let chapter = currentChapter else {
            loadingContent = false
            return false
        }
        let index = currentIndex
        let token = contentGate.begin(chapterIndex: index, chapterURL: chapter.url)
        let outcome = await fetchChapterText(chapter)
        // 慢请求回写前校验身份：章节未切换、请求未被更新请求取代
        guard !Task.isCancelled,
              contentGate.accepts(token, currentIndex: currentIndex, currentURL: currentChapter?.url) else {
            return false
        }
        chapterContent = outcome.text ?? ""
        contentError = outcome.error
        loadingContent = false
        resetFeedToCurrentChapter()
        return true
    }

    /// 取章节正文（本地文件 / 缓存 / 网络），替换净化后返回；
    /// 错误以返回值携带，由调用方在确认章节身份后写入状态（避免慢请求污染当前章）。
    private func fetchChapterText(_ chapter: Chapter) async -> (text: String?, error: String?) {
        if book.origin == "loc_book" {
            // 本地 TXT：按字节偏移从文件读取（大文件友好）
            if let fileURL = URL(string: book.bookUrl) {
                let text = TextFileReader.read(
                    url: fileURL, charset: book.charset,
                    startByte: chapter.start ?? 0,
                    endByte: chapter.url == chapters.last?.url ? nil : chapter.end
                )
                return (await processed(text.isEmpty ? String(localized: "（本章暂无内容）") : text), nil)
            }
            return (String(localized: "（本章暂无内容）"), nil)
        }
        // 内容缓存（本地 EPUB 导入时写入；网络书首次读取后写入）
        if let cached = container.contentStore.load(bookUrl: book.bookUrl, chapterUrl: chapter.url) {
            return (await processed(cached), nil)
        }
        if book.origin.hasPrefix("loc_") {
            return (String(localized: "（本章暂无内容）"), nil)
        }
        guard let source = try? container.sources.getSource(book.origin) else {
            return (nil, String(localized: "未找到书源 \(book.origin)"))
        }
        do {
            let content = try await WebBook.getContentAwait(
                bookSource: source, book: book, chapter: chapter,
                context: container.webBookContext()
            )
            // 缓存原始正文（替换净化属于展示层，不影响缓存）
            try? container.contentStore.save(
                bookUrl: book.bookUrl, chapterUrl: chapter.url, content: content
            )
            prefetchNextChapter() // P2-F：预取下一章，连续阅读不卡顿
            return (await processed(content), nil)
        } catch {
            return (nil, String(localized: "正文加载失败: \(error.localizedDescription)"))
        }
    }

    /// 滚动模式：只追加尾章的下一章；预取成功不改变可见正文与进度。
    private func loadNextIntoFeed() {
        guard isReaderVisible, isScrollMode, !loadingContent,
              let tail = scrollFeed.entries.last,
              let target = chapterID(at: tail.id.index + 1),
              let request = scrollFeed.beginAppend(target) else { return }
        let next = chapters[target.index]
        scrollFeedTask = Task { @MainActor in
            defer {
                if scrollFeed.request == request {
                    scrollFeed.completeAppend(request, text: nil)
                    scrollFeedTask = nil
                }
            }
            let outcome = await fetchChapterText(next)
            guard !Task.isCancelled, isReaderVisible, isScrollMode,
                  chapterID(at: target.index) == target else { return }
            if scrollFeed.completeAppend(request, text: outcome.text) {
                scrollFeedTask = nil
                if let error = outcome.error { downloadMessage = error }
            }
        }
    }

    private func resetFeed(to entry: ReaderChapterFeed.Entry? = nil) {
        scrollFeedTask?.cancel()
        scrollFeedTask = nil
        scrollFeed.reset(to: entry)
    }

    private func resetFeedToCurrentChapter() {
        let entry = chapterID(at: currentIndex).flatMap { id in
            contentError == nil && !chapterContent.isEmpty
                ? ReaderChapterFeed.Entry(id: id, text: chapterContent) : nil
        }
        resetFeed(to: entry)
    }

    /// PreferenceKey 报告视口首章后，同步章节身份、正文及进度；旧 feed 回调由代次拒绝。
    private func showFeedChapter(_ chapter: ReaderChapterFeed.ChapterID, generation: UUID) {
        guard isReaderVisible, isScrollMode, !loadingContent,
              chapterID(at: chapter.index) == chapter,
              let entry = scrollFeed.selectVisible(chapter, generation: generation) else { return }
        saveProgress()
        cancelTTSContinuation()
        if container.tts.isActive { container.tts.stop() }
        contentGate.invalidate()
        currentIndex = entry.id.index
        chapterContent = entry.text
        contentError = nil
        currentPage = 0
        initialPage = 0
        bookmarkTime = nil
        isBookmarked = false
        saveProgress()
    }

    /// 启用中的替换规则（懒加载缓存，避免 body 频繁 DB 读）
    private func currentReplaceRules() -> [ReplaceRule] {
        if let cachedReplaceRules { return cachedReplaceRules }
        let rules = (try? container.search.enabledReplaceRules()) ?? []
        cachedReplaceRules = rules
        return rules
    }

    /// 应用替换净化到正文（按书开关 + 启用中的规则；scopeContent）。
    /// 有 JS executor 时在后台求值（主线程 await，不阻塞）；无 JS executor 时同步字面/正则替代（成本低，行为不变）。
    /// 注意：本方法并非 @MainActor；避免与 `discardReplaceRuleJsExecutor` 并发访问 `_replaceRuleJsExecutors` 竞态的是
    /// AppContainer 的 `replaceJsExecutorLock`（读写 `_replaceRuleJsExecutors` / `_replaceJsExecutorDiscardCount` 均加锁）。
    /// 此处 `replaceJSExecutor()` 在派发后台任务前已同步解析完成；后台任务只接收已解析的 `executor`，不再回调容器的缓存。
    private func processed(_ raw: String) async -> String {
        guard replaceEnabled else { return raw }
        let rules = currentReplaceRules()
        guard !rules.isEmpty else { return raw }
        let executor = replaceJSExecutor()
        if let executor {
            // JS 求值走后台，避免主线程被 JS 卡到超时；结果经 await 返回给调用方。
            // executor 已在主线程解析（见注释）；后台任务不回调容器缓存。
            return await Task.detached(priority: .userInitiated) { [raw, rules, book, executor] in
                ContentProcessor.applySkippingJS(raw, rules: rules, isTitle: false, book: book, jsExecutor: executor)
            }.value
        }
        // 无 executor（无 JS 规则，或 JS 规则被重试上限禁用）：跳过 JS 规则、仅应用非 JS 规则
        // —— 避免把 @js:/{{}} 表达式当字面替换写进正文（保留原文，不污染）。
        return ContentProcessor.applySkippingJS(raw, rules: rules, isTitle: false, book: book, jsExecutor: nil)
    }

    /// 应用替换净化到章节标题（scopeTitle），结果回主线程写 `titleText` 缓存（body 渲染期不阻塞）。
    /// 无 JS executor 时同步字面/正则替代（成本低，行为不变）。
    /// 注意：本方法并非 @MainActor；`replaceJSExecutor()` 经 AppContainer 的 `replaceJsExecutorLock` 加锁，
    /// 在派发后台任务前已在主线程解析完成（见 `processed` 注释）。
    private func updateTitle() {
        let raw = currentChapter?.title ?? book.name
        guard replaceEnabled else { titleText = raw; return }
        let rules = currentReplaceRules()
        guard !rules.isEmpty else { titleText = raw; return }
        let executor = replaceJSExecutor()
        // 无 executor（无 JS 规则，或 JS 规则被重试上限禁用）：跳过 JS 规则、仅应用非 JS 规则
        // —— 避免把 @js:/{{}} 表达式当字面替换写进标题（保留原文，不污染）。
        guard let executor else {
            titleText = ContentProcessor.applySkippingJS(raw, rules: rules, isTitle: true, book: book, jsExecutor: nil)
            return
        }
        // 有 JS executor：后台求值，回主线程写缓存标题（渲染期不阻塞）
        Task.detached(priority: .userInitiated) { [raw, rules, book, executor] in
            let result = ContentProcessor.applySkippingJS(raw, rules: rules, isTitle: true, book: book, jsExecutor: executor)
            await MainActor.run { self.titleText = result }
        }
    }

    /// 替换规则 JS 执行器（由 AppContainer 懒创建并缓存）。
    /// 仅当存在 JS 替换规则（@js: / {{...}}）时才触发创建，避免每章新建 JSContext。
    private func replaceJSExecutor() -> (any JSScriptExecutor)? {
        let usesJS = currentReplaceRules().contains { rule in
            let t = rule.replacement.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.hasPrefix("@js:") || (t.hasPrefix("{{") && t.hasSuffix("}}"))
        }
        guard usesJS else { return nil }
        return container.replaceRuleJsExecutor(sourceKey: book.origin)
    }

    /// P0：切换替换净化开关（写 book.readConfig 并重载当前章）
    private func toggleReplace() {
        cancelTTSContinuation()
        resetFeed()
        contentGate.invalidate()
        var b = book
        b.setUseReplaceRule(!replaceEnabled)
        replaceEnabled.toggle()
        cachedReplaceRules = nil
        try? container.books.saveBook(b)
        contentError = nil
        loadingContent = true
        updateTitle() // 切换替换开关后同步刷新标题缓存
        Task { await loadContent() }
    }

    /// P0：下载全书（跳过已有缓存），进度遮罩 + 结果 toast
    private func downloadAllBook() {
        guard !book.origin.hasPrefix("loc_") else {
            downloadMessage = String(localized: "本地书无需下载")
            return
        }
        guard downloadAllProgress == nil,
              let source = try? container.sources.getSource(book.origin) else { return }
        let downloader = ChapterDownloader(contentStore: container.contentStore, context: container.webBookContext())
        Task {
            do {
                let count = try await downloader.downloadAll(
                    book: book, source: source, chapters: chapters
                ) { done, total in
                    DispatchQueue.main.async { downloadAllProgress = (done, total) }
                }
                downloadAllProgress = nil
                downloadMessage = String(localized: "已下载 \(count) 章")
            } catch {
                downloadAllProgress = nil
                downloadMessage = String(localized: "下载失败: \(error.localizedDescription)")
            }
        }
    }

    /// 登记时先验证完成事件携带的 session；迟到回调不得取消/取代新会话的续章。
    private func scheduleTTSContinuation(completedSessionID: UUID) {
        guard isReaderVisible, completedSessionID == container.tts.sessionID else { return }
        if container.tts.isReadingSelection {
            container.tts.clearSelectionReading()
            return
        }
        guard !container.tts.isActive, !loadingContent,
              let chapter = chapterID(at: currentIndex),
              let target = chapterID(at: currentIndex + 1) else { return }
        cancelTTSContinuation()
        guard ttsContinuationGate.begin(completedSessionID: completedSessionID, sessionID: container.tts.sessionID,
                                        chapter: chapter, target: target) != nil else { return }
        ttsContinuationTask = Task { @MainActor in
            await self.advanceForTTS(completedSessionID: completedSessionID)
        }
    }

    /// 主线程任务起步及每次 await 后均核对完成者，正文到达后才提交下一章。
    @MainActor private func advanceForTTS(completedSessionID: UUID) async {
        guard !Task.isCancelled, completedSessionID == container.tts.sessionID,
              let request = ttsContinuationGate.request, request.sessionID == completedSessionID else { return }
        defer {
            if ttsContinuationGate.finish(request) { ttsContinuationTask = nil }
        }
        let target = request.target
        guard ttsContinuationGate.accepts(request, sessionID: container.tts.sessionID,
                                          chapter: chapterID(at: currentIndex), isVisible: isReaderVisible),
              chapterID(at: target.index) == target, !container.tts.isActive, !loadingContent else { return }
        let outcome: (text: String?, error: String?)
        if let prefetched = scrollFeed.entries.first(where: { $0.id == target }) {
            outcome = (prefetched.text, nil)
        } else {
            outcome = await fetchChapterText(chapters[target.index])
        }
        guard !Task.isCancelled,
              ttsContinuationGate.accepts(request, sessionID: container.tts.sessionID,
                                          chapter: chapterID(at: currentIndex), isVisible: isReaderVisible),
              chapterID(at: target.index) == target, !container.tts.isActive else { return }
        guard let text = outcome.text, !text.isEmpty else {
            downloadMessage = outcome.error
            return
        }
        // 先结束自己的许可/任务，再起播新会话；新 session 的状态通知不会取消新正文。
        ttsContinuationGate.finish(request)
        ttsContinuationTask = nil
        saveProgress()
        contentGate.invalidate()
        resetFeed(to: .init(id: target, text: text))
        currentIndex = target.index
        chapterContent = text
        contentError = nil
        bookmarkTime = nil
        isBookmarked = false
        currentPage = 0
        initialPage = 0
        saveProgress()
        container.tts.speak(displayContent)
    }

    /// 取消持有的等待任务；离开阅读器只调用这里，已有后台朗读继续播放。
    private func cancelTTSContinuation() {
        ttsContinuationGate.invalidate()
        ttsContinuationTask?.cancel()
        ttsContinuationTask = nil
    }

    /// 下载当前章（网络书缓存到本地）
    private func downloadCurrentChapter() {
        guard let chapter = currentChapter,
              let source = try? container.sources.getSource(book.origin) else { return }
        Task {
            do {
                let content = try await WebBook.getContentAwait(
                    bookSource: source, book: book, chapter: chapter,
                    context: container.webBookContext()
                )
                // 慢请求返回时已切章：只写缓存，不改当前正文
                try container.contentStore.save(bookUrl: book.bookUrl, chapterUrl: chapter.url, content: content)
                guard currentChapter?.url == chapter.url else { return }
                await loadContent()
            } catch {
                guard currentChapter?.url == chapter.url else { return }
                contentError = String(localized: "下载失败: \(error.localizedDescription)")
            }
        }
    }

    private func goChapter(_ index: Int, page: Int? = nil) {
        guard index >= 0 && index < chapters.count else { return }
        let wasWaitingForTTS = ttsContinuationGate.request != nil
        cancelTTSContinuation()
        let targetPage = page ?? 0
        if index == currentIndex {
            if wasWaitingForTTS { container.tts.stop() }
            // 同章仅跳页（书签定位）
            if let page {
                initialPage = page
                currentPage = page
            }
            return
        }
        saveProgress() // P2-F：切章前保存旧章进度（含页内位置）
        // 使在途正文请求失效：旧请求返回后不再回写
        contentGate.invalidate()
        currentIndex = index
        // 切章重置滚动续读 feed，避免旧章拼接内容残留
        resetFeed()
        // 手动切章时停止朗读，避免 TTS 继续朗读旧章（自动续章走 advanceForTTS，不受影响）
        container.tts.stop()
        // P1-11：保留旧正文直到新章加载完成（ReaderView 显示遮罩），避免闪"暂无内容"
        contentError = nil
        bookmarkTime = nil
        isBookmarked = false
        loadingContent = true
        currentPage = targetPage
        initialPage = targetPage
        Task { await loadContent() }
    }

    /// 添加/移除当前章书签（B7：新增走编辑框，保存才入库）
    private func toggleBookmark() {
        guard let chapter = currentChapter else { return }
        if let bookmarkTime {
            try? container.bookmarks.deleteBookmark(time: bookmarkTime)
            self.bookmarkTime = nil
            isBookmarked = false
            Haptics.success()
        } else {
            var bm = Bookmark()
            bm.time = Int64(Date().timeIntervalSince1970 * 1000)
            bm.bookUrl = book.bookUrl
            bm.bookName = book.name
            bm.bookAuthor = book.author
            bm.chapterIndex = Int64(currentIndex)
            bm.chapterPos = 0
            bm.chapterName = chapter.title
            bm.bookText = chapterContent
            bm.content = String(chapterContent.prefix(60))
            addBookmark = bm
        }
    }

    /// B7：保存新书签（编辑框「保存」）
    private func saveNewBookmark(_ saved: Bookmark) {
        try? container.bookmarks.saveBookmark(saved)
        bookmarkTime = saved.time
        isBookmarked = true
        Haptics.success()
    }

    /// 目录加载失败后重试（P0-1：失败态可重试，不再死胡同）
    private func retryLoad() {
        cancelTTSContinuation()
        container.tts.stop()
        loadError = nil
        contentError = nil
        loading = true
        chapters = []
        chapterPageCounts = []
        chapterContent = ""
        contentGate.invalidate()
        resetFeed()
        Task { await load() }
    }

    /// 换源成功：替换当前书并整本重载
    private func applyChangedSource(_ next: Book) {
        cancelTTSContinuation()
        container.tts.stop()
        book = next
        replaceEnabled = next.useReplaceRule
        cachedReplaceRules = nil
        currentIndex = 0
        initialPage = 0
        currentPage = 0
        chapters = []
        chapterPageCounts = []
        chapterContent = ""
        contentGate.invalidate()
        resetFeed()
        contentError = nil
        loadError = nil
        loading = true
        bookmarkTime = nil
        isBookmarked = false
        downloadMessage = String(localized: "已切换到 \(next.originName.isEmpty ? next.origin : next.originName)")
        Task { await load() }
    }

    /// 该书是否已在书架（错误/空态据此隐藏"加入书架"）
    private var isOnShelf: Bool {
        (try? container.books.getBook(book.bookUrl)) != nil
    }

    /// 加载失败时把书保留到书架，稍后重试
    private func addToShelf() {
        try? container.books.saveBook(book)
        Haptics.success()
    }

    /// 正文加载失败后重试当前章（P0-2）
    private func retryContent() {
        cancelTTSContinuation()
        resetFeed()
        contentGate.invalidate()
        contentError = nil
        loadingContent = true
        Task { await loadContent() }
    }

    /// 保存阅读进度（等价 Android book.save()）；P2-F：含页内位置
    private func saveProgress() {
        guard let chapter = currentChapter else { return }
        readTracker?.flush() // P0：切章/离开时结算阅读时长
        var b = book
        b.durChapterIndex = Int64(currentIndex)
        b.durChapterTitle = chapter.title
        b.durChapterPos = Int64(currentPage)
        // 真实阅读时间（进度同步按此判定新旧；不能用查更时间 lastCheckTime）
        b.durChapterTime = Int64(Date().timeIntervalSince1970 * 1000)
        try? container.books.saveBook(b)
        // B13：阅读进度落库（切章/离开时）刷新 Widget「最近阅读」
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// P2-F + S3：预取接下来 N 章正文写入缓存（网络书、缓存缺失时），N 由 `pre_download_chapter_count` 控制。
    private func prefetchNextChapter() {
        guard !book.origin.hasPrefix("loc_") else { return }
        let stored = UserDefaults.standard.integer(forKey: "pre_download_chapter_count")
        let count = stored > 0 ? stored : PreDownloadPolicy.defaultCount
        let indices = PreDownloadPolicy.nextIndices(
            currentIndex: currentIndex, chapterCount: chapters.count, count: count)
        for index in indices {
            let chapter = chapters[index]
            guard container.contentStore.load(bookUrl: book.bookUrl, chapterUrl: chapter.url) == nil else { continue }
            prefetch(chapter)
        }
    }

    /// S3：拉下载并写缓存单章正文
    private func prefetch(_ chapter: Chapter) {
        Task {
            guard let source = try? container.sources.getSource(book.origin) else { return }
            if let content = try? await WebBook.getContentAwait(
                bookSource: source, book: book, chapter: chapter,
                context: container.webBookContext()) {
                try? container.contentStore.save(bookUrl: book.bookUrl, chapterUrl: chapter.url, content: content)
            }
        }
    }
}

/// 目录弹层：章节/书签双 Tab + 搜索过滤 + 反转目录
private struct TOCView: View {
    let chapters: [Chapter]
    let currentIndex: Int
    let book: Book
    let bookmarks: [Bookmark]
    let onSelect: (Int) -> Void
    var onSelectBookmark: ((Bookmark) -> Void)?
    /// 书签编辑/删除回写（容器持久化）
    var onSaveBookmark: ((Bookmark) -> Void)?
    var onDeleteBookmark: ((Int64) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var scrollTarget: Int?
    @State private var keyword = ""
    @State private var tab = 0 // 0 章节 / 1 书签
    @State private var reversed = false
    /// 书签列表内部快照（编辑/删除后更新）
    @State private var bookmarkState: [Bookmark] = []
    /// 正在编辑的书签
    @State private var editingBookmark: Bookmark?

    private var chapterItems: [(index: Int, chapter: Chapter)] {
        let filtered = ChapterListFilter.filter(chapters, keyword: keyword)
        return reversed ? ChapterListFilter.reversed(filtered) : filtered
    }

    private var bookmarkItems: [Bookmark] {
        ChapterListFilter.filterBookmarks(bookmarkState, keyword: keyword)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("目录", selection: $tab) {
                    Text("章节（\(chapters.count)）").tag(0)
                    Text("书签（\(bookmarkState.count)）").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                if tab == 0 {
                    chapterList
                } else {
                    bookmarkList
                }
            }
            .navigationTitle("目录")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $keyword, prompt: tab == 0 ? String(localized: "搜索章节") : String(localized: "搜索书签"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if tab == 0 {
                        Button {
                            reversed.toggle()
                        } label: {
                            Image(systemName: reversed ? "arrow.up.arrow.down.circle.fill" : "arrow.up.arrow.down.circle")
                        }
                        .accessibilityLabel(reversed ? String(localized: "恢复正序") : String(localized: "反转目录"))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if tab == 0 {
                        Button("定位") { scrollTarget = currentIndex }
                            .accessibilityLabel("定位当前章")
                    }
                }
            }
            .sheet(item: $editingBookmark) { bm in
                BookmarkEditView(bookmark: bm) { updated in
                    onSaveBookmark?(updated)
                    if let idx = bookmarkState.firstIndex(where: { $0.time == updated.time }) {
                        bookmarkState[idx] = updated
                    }
                } onDelete: {
                    onDeleteBookmark?(bm.time)
                    bookmarkState.removeAll { $0.time == bm.time }
                }
            }
            .onAppear {
                bookmarkState = bookmarks
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var chapterList: some View {
        ScrollViewReader { proxy in
            List {
                if chapterItems.isEmpty {
                    Text(keyword.isEmpty ? String(localized: "暂无章节") : String(localized: "无匹配章节"))
                        .foregroundStyle(.secondary)
                        .font(.footnote)
                } else {
                    ForEach(chapterItems, id: \.index) { item in
                        Button {
                            onSelect(item.index)
                            dismiss()
                        } label: {
                            HStack {
                                Text(item.chapter.title)
                                    .foregroundStyle(item.index == currentIndex ? Color.accentColor : .primary)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                if item.index == currentIndex {
                                    Image(systemName: "bookmark.fill")
                                        .foregroundStyle(Color.accentColor)
                                        .font(.caption)
                                }
                            }
                        }
                        .id(item.index)
                    }
                }
            }
            .onAppear { scrollTarget = currentIndex }
            .onChange(of: scrollTarget) { target in
                if let target {
                    withAnimation { proxy.scrollTo(target, anchor: .center) }
                }
            }
        }
    }

    private var bookmarkList: some View {
        List {
            if bookmarkItems.isEmpty {
                Text(keyword.isEmpty ? String(localized: "暂无书签，可在阅读时添加") : String(localized: "无匹配书签"))
                    .foregroundStyle(.secondary)
                    .font(.footnote)
            } else {
                ForEach(bookmarkItems, id: \.time) { bm in
                    Button {
                        onSelectBookmark?(bm)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(bm.chapterName.isEmpty ? String(localized: "第 \(bm.chapterIndex + 1) 章") : bm.chapterName)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            if !bm.content.isEmpty {
                                Text(bm.content)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contextMenu {
                        Button {
                            editingBookmark = bm
                        } label: {
                            Label("编辑书签", systemImage: "pencil")
                        }
                        Button("删除", role: .destructive) {
                            onDeleteBookmark?(bm.time)
                            bookmarkState.removeAll { $0.time == bm.time }
                        }
                    }
                }
            }
        }
    }
}

/// 书签编辑对话框（对齐 Android BookmarkDialog：改章节名/摘要）
private struct BookmarkEditView: View {
    @Environment(\.dismiss) private var dismiss
    let bookmark: Bookmark
    var onSave: (Bookmark) -> Void
    var onDelete: () -> Void
    let allowDelete: Bool

    @State private var chapterName: String
    @State private var content: String
    @State private var bookText: String

    init(bookmark: Bookmark, allowDelete: Bool = true, onSave: @escaping (Bookmark) -> Void, onDelete: @escaping () -> Void) {
        self.bookmark = bookmark
        self.onSave = onSave
        self.onDelete = onDelete
        self.allowDelete = allowDelete
        _chapterName = State(initialValue: bookmark.chapterName)
        _content = State(initialValue: bookmark.content)
        _bookText = State(initialValue: bookmark.bookText)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("章节名") {
                    TextField("章节名", text: $chapterName)
                }
                Section("书签原文") {
                    TextEditor(text: $bookText)
                        .frame(minHeight: 90)
                }
                Section("摘要") {
                    TextEditor(text: $content)
                        .frame(minHeight: 60)
                }
            }
            .navigationTitle("编辑书签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .destructiveAction) {
                    if allowDelete {
                        Button("删除", role: .destructive) {
                            onDelete()
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        var updated = bookmark
                        updated.chapterName = chapterName
                        updated.content = content
                        updated.bookText = bookText
                        onSave(updated)
                        dismiss()
                    }
                }
            }
        }
    }
}

/// 查词 sheet 的 Identifiable 包装。
struct LookupWordEntry: Identifiable, Equatable {
    let id = UUID()
    let word: String
}
