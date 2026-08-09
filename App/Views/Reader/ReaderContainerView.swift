import SwiftUI
import LegadoCore

/// 阅读器容器：章节加载（本地/网络）、正文获取、目录、进度保存、TTS 接线
struct ReaderContainerView: View {
    @EnvironmentObject private var container: AppContainer
    let book: Book

    @State private var chapters: [Chapter] = []
    @State private var chapterContent = ""
    @State private var currentIndex = 0
    @State private var loading = true
    @State private var showTOC = false
    @State private var loadError: String?
    /// 正文加载失败（区别于 loadError：不混入正文流，独立错误态展示）
    @State private var contentError: String?
    /// 切章时正文加载中（ReaderView 显示遮罩，保留旧正文避免闪空）
    @State private var loadingContent = false
    /// 当前章书签（time 非 nil 表示已添加；切章复位）
    @State private var bookmarkTime: Int64?
    @State private var isBookmarked = false
    /// P2-F：页内位置（当前页码）与本章起始页（进入恢复用）
    @State private var currentPage = 0
    @State private var initialPage = 0

    private var currentChapter: Chapter? {
        chapters.indices.contains(currentIndex) ? chapters[currentIndex] : nil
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
                PlaceholderView(title: "暂无章节", systemImage: "list.bullet", message: "无法获取目录")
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
                    title: currentChapter?.title ?? book.name,
                    content: chapterContent,
                    contentError: contentError,
                    onRetryContent: { retryContent() },
                    loadingContent: loadingContent,
                    isBookmarked: isBookmarked,
                    onToggleBookmark: { toggleBookmark() },
                    initialPage: initialPage,
                    onPageChange: { currentPage = $0 },
                    tts: container.tts,
                    onPrevChapter: { goChapter(currentIndex - 1) },
                    onNextChapter: { goChapter(currentIndex + 1) },
                    onOpenTOC: { showTOC = true },
                    onDownload: book.origin.hasPrefix("loc_") ? nil : { downloadCurrentChapter() }
                )
            }
        }
        .navigationTitle(book.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            container.tts.onFinished = { [weak container] in
                guard let container else { return }
                Task { @MainActor in
                    self.advanceForTTS()
                }
            }
            await load()
        }
        .onDisappear {
            container.tts.onFinished = nil
            saveProgress() // P2-F：离开阅读器保存页内位置
        }
        .sheet(isPresented: $showTOC) {
            TOCView(chapters: chapters, currentIndex: currentIndex) { index in
                goChapter(index)
            }
        }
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
                    let list = try await WebBook.getChapterListAwait(
                        bookSource: source, book: infoBook, context: container.webBookContext()
                    )
                    try? container.books.saveChapters(list)
                    chapters = list
                } catch {
                    loadError = error.localizedDescription
                }
            } else {
                loadError = "未找到书源 \(book.origin)"
            }
        }
        currentIndex = min(Int(book.durChapterIndex), max(chapters.count - 1, 0))
        // P2-F：恢复上次页内位置（ReaderView 用 initialPage 定位）
        initialPage = Int(book.durChapterPos)
        loading = false
        if !chapters.isEmpty {
            await loadContent()
        }
    }

    private func loadContent() async {
        defer { loadingContent = false }
        guard let chapter = currentChapter else { return }
        if book.origin == "loc_book" {
            // 本地 TXT：按字节偏移从文件读取（大文件友好）
            if let fileURL = URL(string: book.bookUrl) {
                let text = TextFileReader.read(
                    url: fileURL, charset: book.charset,
                    startByte: chapter.start ?? 0, endByte: chapter.end ?? 0
                )
                chapterContent = text.isEmpty ? "（本章暂无内容）" : text
            }
            return
        }
        // 内容缓存（本地 EPUB 导入时写入；网络书首次读取后写入）
        if let cached = container.contentStore.load(bookUrl: book.bookUrl, chapterUrl: chapter.url) {
            chapterContent = cached
            return
        }
        if book.origin.hasPrefix("loc_") {
            chapterContent = "（本章暂无内容）"
            return
        }
        if let source = try? container.sources.getSource(book.origin) {
            do {
                let content = try await WebBook.getContentAwait(
                    bookSource: source, book: book, chapter: chapter,
                    context: container.webBookContext()
                )
                chapterContent = content
                contentError = nil
                try? container.contentStore.save(
                    bookUrl: book.bookUrl, chapterUrl: chapter.url, content: content
                )
                prefetchNextChapter() // P2-F：预取下一章，连续阅读不卡顿
            } catch {
                chapterContent = ""
                contentError = "正文加载失败: \(error.localizedDescription)"
            }
        } else {
            chapterContent = ""
            contentError = "未找到书源 \(book.origin)"
        }
    }

    /// TTS 读完当前章 → 自动切下一章继续朗读
    /// 注意：须等下一章正文加载完成再 speak（直接 speak 会读到旧章/空内容）
    private func advanceForTTS() {
        guard container.tts.isActive == false,
              currentIndex + 1 < chapters.count else { return }
        currentIndex += 1
        saveProgress()
        contentError = nil
        bookmarkTime = nil
        isBookmarked = false
        loadingContent = true
        Task {
            await loadContent()
            container.tts.speak(chapterContent)
        }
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
                try container.contentStore.save(bookUrl: book.bookUrl, chapterUrl: chapter.url, content: content)
                chapterContent = content
                contentError = nil
            } catch {
                contentError = "下载失败: \(error.localizedDescription)"
            }
        }
    }

    private func goChapter(_ index: Int) {
        guard index >= 0 && index < chapters.count else { return }
        guard index != currentIndex else { return }
        saveProgress() // P2-F：切章前保存旧章进度（含页内位置）
        currentIndex = index
        // P1-11：保留旧正文直到新章加载完成（ReaderView 显示遮罩），避免闪"暂无内容"
        contentError = nil
        bookmarkTime = nil
        isBookmarked = false
        loadingContent = true
        currentPage = 0
        initialPage = 0
        Task { await loadContent() }
    }

    /// 添加/移除当前章书签（P1-10）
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
            try? container.bookmarks.saveBookmark(bm)
            bookmarkTime = bm.time
            isBookmarked = true
            Haptics.success()
        }
    }

    /// 目录加载失败后重试（P0-1：失败态可重试，不再死胡同）
    private func retryLoad() {
        loadError = nil
        contentError = nil
        loading = true
        chapters = []
        chapterContent = ""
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
        contentError = nil
        Task { await loadContent() }
    }

    /// 保存阅读进度（等价 Android book.save()）；P2-F：含页内位置
    private func saveProgress() {
        guard let chapter = currentChapter else { return }
        var b = book
        b.durChapterIndex = Int64(currentIndex)
        b.durChapterTitle = chapter.title
        b.durChapterPos = Int64(currentPage)
        try? container.books.saveBook(b)
    }

    /// P2-F：预取下一章正文写入缓存（网络书、缓存缺失时）
    private func prefetchNextChapter() {
        guard !book.origin.hasPrefix("loc_"), currentIndex + 1 < chapters.count else { return }
        let next = chapters[currentIndex + 1]
        guard container.contentStore.load(bookUrl: book.bookUrl, chapterUrl: next.url) == nil else { return }
        Task {
            guard let source = try? container.sources.getSource(book.origin) else { return }
            if let content = try? await WebBook.getContentAwait(
                bookSource: source, book: book, chapter: next,
                context: container.webBookContext()) {
                try? container.contentStore.save(bookUrl: book.bookUrl, chapterUrl: next.url, content: content)
            }
        }
    }
}

/// 目录弹层
private struct TOCView: View {
    let chapters: [Chapter]
    let currentIndex: Int
    let onSelect: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var scrollTarget: Int?

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List(Array(chapters.enumerated()), id: \.offset) { index, chapter in
                    Button {
                        onSelect(index)
                        dismiss()
                    } label: {
                        HStack {
                            Text(chapter.title)
                                .foregroundStyle(index == currentIndex ? Color.accentColor : .primary)
                            Spacer()
                            if index == currentIndex {
                                Image(systemName: "bookmark.fill")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    .id(index)
                }
                .onAppear {
                    scrollTarget = currentIndex
                }
                .onChange(of: scrollTarget) { target in
                    if let target {
                        withAnimation { proxy.scrollTo(target, anchor: .center) }
                    }
                }
            }
            .navigationTitle("目录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // P2-16：打开目录后快速回到当前阅读章节
                ToolbarItem(placement: .topBarTrailing) {
                    Button("定位当前章") { scrollTarget = currentIndex }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
