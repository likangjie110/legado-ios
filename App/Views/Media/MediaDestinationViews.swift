import AVKit
import LegadoCore
import SwiftUI

/// 阅读器分发：按书类型路由到文本阅读器 / 音频 / 漫画 / 视频（等价 Android ReadBookActivity 分发）
struct ReaderDestinationView: View {
    let book: Book
    /// 进入时定位的章节（书签/全文搜索跳转用）
    var initialChapterIndex: Int64?

    init(book: Book, initialChapterIndex: Int64? = nil) {
        self.book = book
        self.initialChapterIndex = initialChapterIndex
    }

    var body: some View {
        switch book.type {
        case 1:
            MediaAudioBookView(book: book)
        case 2:
            MediaMangaView(book: book)
        case 3, 4:
            // case 3 = iOS 路由视频；case 4 = legacy 未映射的 Android 原始视频值
            MediaVideoView(book: book)
        default:
            ReaderContainerView(book: book, initialChapterIndex: initialChapterIndex)
        }
    }
}

/// 音频书（等价 Android AudioPlayActivity，书源接线）
struct MediaAudioBookView: View {
    @EnvironmentObject private var container: AppContainer
    let book: Book
    @StateObject private var model = AudioBookViewModel()
    @State private var loaded = false
    // 1.3：懒解析状态。resolvedPlayUrls[i]==nil 表示该章尚未按 content rule 解析（占位为 chapter.url）。
    @State private var chapters: [Chapter] = []
    @State private var resolvedPlayUrls: [String?] = []
    @State private var lyrics: [String?] = []

    var body: some View {
        VStack(spacing: 20) {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.accentColor.opacity(0.15))
                .frame(width: 120, height: 160)
                .overlay(Image(systemName: "headphones").font(.system(size: 48)).foregroundStyle(Color.accentColor))
            Text(model.title.isEmpty ? String(localized: "音频书") : model.title)
                .font(.headline)
            Text(model.currentTitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(spacing: 40) {
                Button {
                    model.previous()
                } label: {
                    Image(systemName: "backward.fill").font(.title2)
                }
                Button {
                    model.playPause()
                } label: {
                    Image(systemName: model.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 56))
                }
                Button {
                    model.next()
                } label: {
                    Image(systemName: "forward.fill").font(.title2)
                }
            }
            HStack(spacing: 16) {
                AudioSleepTimerBar(model: model)
                AudioRateMenu(model: model)
                AudioPlayModeMenu(model: model)
                // B15-f：后台下载（前台并发；非 BGTaskScheduler 真后台调度）
                Button {
                    model.downloadAll()
                } label: {
                    Image(systemName: model.isDownloading ? "arrow.down.circle.fill" : "arrow.down.circle")
                }
                .accessibilityLabel("后台下载")
                .disabled(model.isDownloading || !model.canDownload)
            }
            // 歌词区（1.3）：内容 rule 的 subContent（歌词）平铺展示；逐行同步高亮后续增强。
            if let lyric = currentLyric, !lyric.isEmpty {
                ScrollView {
                    Text(lyric)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
                .frame(maxHeight: 140)
                .padding(.horizontal)
            }
            List(Array(model.items.enumerated()), id: \.offset) { index, url in
                Button {
                    Task { await playChapter(at: index) }
                } label: {
                    HStack {
                        Text(URL(string: url)?.lastPathComponent ?? url)
                            .lineLimit(1)
                        Spacer()
                        if let idx = model.items.firstIndex(of: url), model.downloaded.contains(idx) {
                            Image(systemName: "arrow.down.circle.fill")
                                .foregroundStyle(.green)
                        }
                        if model.currentURL == url {
                            Image(systemName: "speaker.wave.2.fill").foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
            .listStyle(.plain)
            // B15-f：下载状态
            if model.canDownload || model.isDownloading {
                HStack(spacing: 6) {
                    if model.isDownloading { ProgressView().controlSize(.small) }
                    Text(
                        model.isDownloading
                            ? String(localized: "后台下载中 \(model.downloadProgress)")
                            : String(localized: "已下载 \(model.downloaded.count)/\(model.items.count) 章")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding()
        .navigationTitle(book.name)
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in model.tick() }
        .toast(model.downloadMessage)
        .task { await load() }
        // 1.3：切章（next/prev/自动播完）后对未解析的当前章做 content rule 懒解析。
        .onChange(of: model.currentIndex) { _ in
            Task { await resolveChapter(at: model.currentIndex) }
        }
    }

    /// 当前章节歌词（1.3）。
    private var currentLyric: String? {
        let i = model.currentIndex
        guard i >= 0 && i < lyrics.count else { return nil }
        return lyrics[i]
    }

    /// 1.3：音频书源策略——不捆绑来源不明的音频书源（defaultBookSources.json 现有「消消乐听书」保留不动）；
    /// 无网络书源或解析失败时，列表保持 chapter.url 占位/空态（延续既有行为），用户可自行导入 bookSourceType=1 音频书源。
    private func load() async {
        guard !loaded else { return }
        loaded = true
        let chapters = await loadChapters()
        self.chapters = chapters
        resolvedPlayUrls = Array(repeating: nil, count: chapters.count)
        lyrics = Array(repeating: nil, count: chapters.count)
        // 播放 URL 懒解析：仅以 chapter.url 占位加载，播放到某章时再按 content rule 取真实地址（见 playChapter/resolveChapter）。
        model.load(items: chapters.map { $0.url }, titles: chapters.map { $0.title }, title: book.name)
        // 下载同样逐章解析真实地址（解析失败的章跳过并计数），避免把占位 URL 当媒体地址下载。
        let snapshot = chapters
        model.configureDownload(
            client: container.httpClient,
            bookName: book.name,
            resolvePlayUrl: { index in
                guard snapshot.indices.contains(index) else { return nil }
                return await Self.fetchMediaContent(
                    container: container, book: book, chapter: snapshot[index]
                )?.playUrl
            }
        )
        // 解析当前章（默认第 0 章），避免首次直接点播放落空。
        await resolveChapter(at: model.currentIndex)
    }

    /// 播放指定章节：未解析的网络章先按 content rule 取真实媒体地址并更新，再播放。
    private func playChapter(at index: Int) async {
        guard index >= 0 && index < chapters.count else { return }
        await resolveChapter(at: index)
        model.play(at: index)
    }

    /// 懒解析某一章：网络书在未解析时按 content rule 取真实播放地址与歌词；本地书/失败保持占位。
    /// - Returns: 该章真实播放地址（本地书 / 解析失败为 nil）。
    @discardableResult
    private func resolveChapter(at index: Int) async -> String? {
        guard chapters.indices.contains(index), resolvedPlayUrls.indices.contains(index) else { return nil }
        if let resolved = resolvedPlayUrls[index] { return resolved }
        guard
            let mc = await Self.fetchMediaContent(
                container: container, book: book, chapter: chapters[index]
            )
        else { return nil }
        resolvedPlayUrls[index] = mc.playUrl
        if lyrics.indices.contains(index) { lyrics[index] = mc.lyric }
        model.updateNetworkUrl(at: index, to: mc.playUrl)
        return mc.playUrl
    }

    /// 按书源 content rule 取真实媒体内容（播放与下载共用；本地书 / 无书源 / 解析失败返回 nil）。
    private static func fetchMediaContent(
        container: AppContainer, book: Book, chapter: Chapter
    ) async -> WebBook.MediaContent? {
        guard !book.origin.hasPrefix("loc_"),
            let source = try? container.sources.getSource(book.origin)
        else { return nil }
        return try? await WebBook.getMediaContentAwait(
            bookSource: source, book: book, chapter: chapter, context: container.webBookContext())
    }

    private func loadChapters() async -> [Chapter] {
        let local = (try? container.books.chapters(bookUrl: book.bookUrl)) ?? []
        guard local.isEmpty, let source = try? container.sources.getSource(book.origin) else { return local }
        return
            (try? await WebBook.getChapterListAwait(
                bookSource: source, book: book, context: container.webBookContext())) ?? []
    }
}

/// 漫画（等价 Android ReadMangaActivity，书源接线：章节内容按行视为图片地址）
/// P1-D：目录弹层 + 上一章/下一章 + 章节标题 + 加载态 + 网络章节内容兜底
struct MediaMangaView: View {
    @EnvironmentObject private var container: AppContainer
    let book: Book
    @State private var chapters: [Chapter] = []
    @State private var imageURLs: [String] = []
    @State private var currentIndex = 0
    @State private var loaded = false
    @State private var showTOC = false
    @State private var chapterLoading = false
    /// 打磨2：图片放大查看器当前 URL
    @State private var viewerURL: String?
    /// B9：漫画自动滚动 —— 间隔（AppStorage 记忆）/ 开关 / 滚动任务 / 当前滚动下标
    @AppStorage("comic_auto_scroll_interval") private var autoScrollInterval = 4.0
    /// B9 漫画横向分页：0 竖向（自动滚动）/ 1 横向（左右翻页）
    @AppStorage("manga_page_mode") private var pageMode = 0
    /// B9：漫画色彩滤镜：0 正常 / 1 灰度 / 2 EInk / 3 护眼
    @AppStorage("manga_color_filter") private var colorFilter = 0
    @State private var autoScroll = false
    @State private var autoScrollTask: Task<Void, Never>?
    @State private var scrollIndex = 0
    /// ScrollViewReader 代理，供工具栏起停按钮定位滚动
    @State private var scrollProxy: ScrollViewProxy?

    private var currentChapter: Chapter? {
        chapters.indices.contains(currentIndex) ? chapters[currentIndex] : nil
    }

    var body: some View {
        Group {
            if loaded && chapters.isEmpty {
                PlaceholderView(title: String(localized: "暂无章节"), systemImage: "photo", message: String(localized: "无法获取漫画目录"))
            } else if imageURLs.isEmpty {
                // 章节列表（首次加载/重试态；网络书首次拉取图片地址前也停留在此）
                List(chapters, id: \.url) { chapter in
                    Button {
                        if let index = chapters.firstIndex(where: { $0.url == chapter.url }) {
                            goChapter(index)
                        }
                    } label: {
                        HStack {
                            Text(chapter.title).lineLimit(1)
                            Spacer()
                            if chapter.url == currentChapter?.url {
                                Image(systemName: "bookmark.fill")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
                .overlay {
                    if chapterLoading {
                        ProgressView("加载章节…")
                    }
                }
            } else {
                ZStack(alignment: .top) {
                    // B9 漫画：竖向（自动滚动）与横向（左右翻页）并存，默认竖向
                    if pageMode == 1 {
                        horizontalPager
                    } else {
                        verticalScroll
                    }
                    // P1-D：章节标题条
                    if let title = currentChapter?.title {
                        Text(title)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.9))
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.black.opacity(0.5), in: Capsule())
                            .padding(.top, 8)
                    }
                }
            }
        }
        .navigationTitle(book.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // P1-D：图片浏览态提供目录/章节导航
            if !chapters.isEmpty && !imageURLs.isEmpty {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showTOC = true
                    } label: {
                        Image(systemName: "list.bullet")
                    }
                    .accessibilityLabel("目录")
                    Button {
                        goChapter(currentIndex - 1)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel("上一章")
                    .disabled(currentIndex <= 0)
                    Button {
                        goChapter(currentIndex + 1)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .accessibilityLabel("下一章")
                    .disabled(currentIndex >= chapters.count - 1)
                    // B9：自动滚动开关（横向模式禁用）
                    Button {
                        autoScroll ? stopAutoScroll() : startAutoScroll()
                    } label: {
                        Image(systemName: autoScroll ? "pause.fill" : "play.fill")
                    }
                    .accessibilityLabel("自动滚动")
                    .disabled(pageMode == 1)
                    // B9：自动滚动间隔（AppStorage 记忆；仅竖向使用）
                    Stepper(
                        "间隔 \(Int(autoScrollInterval))s",
                        value: $autoScrollInterval,
                        in: 2...20,
                        step: 1)
                    // B9 漫画：阅读方向 0 竖向（自动滚动）/ 1 横向（左右翻页）
                    Picker("阅读方向", selection: $pageMode) {
                        Text("竖向").tag(0)
                        Text("横向").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("阅读方向")
                    // B9：漫画色彩滤镜：0 正常 / 1 灰度 / 2 EInk / 3 护眼
                    Menu {
                        Picker("色彩滤镜", selection: $colorFilter) {
                            Text("正常").tag(0)
                            Text("灰度").tag(1)
                            Text("EInk").tag(2)
                            Text("护眼").tag(3)
                        }
                    } label: {
                        Image(systemName: "camera.filters")
                    }
                    .accessibilityLabel("色彩滤镜")
                }
            }
        }
        .sheet(isPresented: $showTOC) {
            MangaTOCView(chapters: chapters, currentIndex: currentIndex) { index in
                goChapter(index)
            }
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { viewerURL != nil },
                set: { if !$0 { viewerURL = nil } }
            )
        ) {
            if let viewerURL, let url = URL(string: viewerURL) {
                MangaImageViewer(url: url) { self.viewerURL = nil }
            }
        }
        .task {
            await load()
        }
        // 切到横向时停掉竖向自动滚动，避免任务在已隐藏的竖向视图上继续下滚
        .onChange(of: pageMode) { mode in
            if mode == 1 { stopAutoScroll() }
        }
        .onDisappear {
            stopAutoScroll()
        }
    }

    /// B9 漫画：既有竖向阅读（ScrollView + 自动滚动）
    private var verticalScroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(imageURLs.enumerated()), id: \.offset) { index, url in
                        if let u = URL(string: url) {
                            // P2-13：带缓存加载；打磨2：单图失败可点击重试、点击图片放大查看
                            CachedRemoteImage(url: u) { phase, retry in
                                switch phase {
                                case .success(let ui):
                                    Image(uiImage: ComicFilter.apply(ui, mode: colorFilter)).resizable().scaledToFit()
                                case .failure:
                                    Button {
                                        retry()
                                    } label: {
                                        Color.gray.frame(height: 120)
                                            .overlay(
                                                VStack(spacing: 4) {
                                                    Image(systemName: "arrow.clockwise")
                                                    Text("加载失败，点击重试")
                                                        .font(.caption2)
                                                }
                                                .foregroundStyle(.white)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                case .empty:
                                    ProgressView().frame(height: 120)
                                }
                            }
                            .onTapGesture { viewerURL = url }
                            .id(index)
                        } else {
                            Color.gray.frame(height: 120)
                                .overlay(Image(systemName: "photo").foregroundStyle(.white))
                                .id(index)
                        }
                    }
                }
            }
            .background(Color.black)
            .onAppear { scrollProxy = proxy }
        }
    }

    /// B9 漫画：横向左右翻页。scrollIndex 在横向模式下作为当前页码；.tag(index) 打在每页根视图（CachedRemoteImage / Color）上，供 TabView selection 匹配。
    private var horizontalPager: some View {
        TabView(selection: $scrollIndex) {
            ForEach(Array(imageURLs.enumerated()), id: \.offset) { index, url in
                if let u = URL(string: url) {
                    CachedRemoteImage(url: u) { phase, retry in
                        switch phase {
                        case .success(let ui):
                            Image(uiImage: ComicFilter.apply(ui, mode: colorFilter)).resizable().scaledToFit().onTapGesture {
                                viewerURL = url
                            }
                        case .failure:
                            Button {
                                retry()
                            } label: {
                                Color.gray.frame(height: 120)
                                    .overlay(
                                        VStack(spacing: 4) {
                                            Image(systemName: "arrow.clockwise")
                                            Text("加载失败，点击重试")
                                                .font(.caption2)
                                        }
                                        .foregroundStyle(.white)
                                    )
                            }
                            .buttonStyle(.plain)
                        case .empty:
                            ProgressView().frame(maxWidth: .infinity, minHeight: 400)
                        }
                    }
                    .tag(index)
                } else {
                    Color.gray.frame(height: 120).tag(index)
                }
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .background(Color.black)
    }

    private func load() async {
        guard !loaded else { return }
        loaded = true
        chapters = (try? container.books.chapters(bookUrl: book.bookUrl)) ?? []
        if chapters.isEmpty, let source = try? container.sources.getSource(book.origin) {
            chapters =
                (try? await WebBook.getChapterListAwait(
                    bookSource: source, book: book, context: container.webBookContext())) ?? []
        }
        currentIndex = min(Int(book.durChapterIndex), max(chapters.count - 1, 0))
        if let first = chapters.indices.contains(currentIndex) ? chapters[currentIndex] : chapters.first,
            let idx = chapters.firstIndex(where: { $0.url == first.url })
        {
            await loadImages(for: first, at: idx)
        }
    }

    private func goChapter(_ index: Int) {
        guard index >= 0 && index < chapters.count, index != currentIndex else { return }
        stopAutoScroll()
        // B9 漫画：切章横向应回到章首；stopAutoScroll 亦已复位 scrollIndex，此处显式声明
        scrollIndex = 0
        Task {
            await loadImages(for: chapters[index], at: index)
        }
    }

    /// B9：开始自动滚动。先停旧任务，再逐张定时下滚，滚到章末自动停。
    private func startAutoScroll() {
        // B9 漫画：仅竖向（自动滚动）模式可启用
        guard pageMode == 0 else { return }
        stopAutoScroll()
        autoScroll = true
        autoScrollTask = Task { @MainActor in
            while !Task.isCancelled && autoScroll {
                try? await Task.sleep(nanoseconds: UInt64(autoScrollInterval * 1_000_000_000))
                guard !Task.isCancelled, autoScroll else { break }
                if scrollIndex < imageURLs.count - 1 {
                    scrollIndex += 1
                    withAnimation { scrollProxy?.scrollTo(scrollIndex, anchor: .top) }
                } else {
                    stopAutoScroll()
                    return
                }
            }
        }
    }

    /// B9：停止自动滚动并复位滚动下标。
    private func stopAutoScroll() {
        autoScroll = false
        autoScrollTask?.cancel()
        autoScrollTask = nil
        scrollIndex = 0
    }

    /// 解析章节图片地址并加载：优先缓存，网络书缓存缺失时拉取章节内容（图片地址文本）兜底
    private func loadImages(for chapter: Chapter, at index: Int) async {
        chapterLoading = true
        defer { chapterLoading = false }
        currentIndex = index
        var content = container.contentStore.load(bookUrl: book.bookUrl, chapterUrl: chapter.url)
        if (content ?? "").isEmpty, !book.origin.hasPrefix("loc_"),
            let source = try? container.sources.getSource(book.origin)
        {
            content = try? await WebBook.getContentAwait(
                bookSource: source, book: book, chapter: chapter,
                context: container.webBookContext())
            if let content {
                try? container.contentStore.save(bookUrl: book.bookUrl, chapterUrl: chapter.url, content: content)
            }
        }
        let lines = (content ?? "").split(separator: "\n").map(String.init).filter { $0.hasPrefix("http") }
        imageURLs = lines.isEmpty ? (chapter.url.hasPrefix("http") ? [chapter.url] : []) : lines
        // 保存章节进度（等价 ReaderContainerView.saveProgress）
        var b = book
        b.durChapterIndex = Int64(index)
        b.durChapterTitle = chapter.title
        try? container.books.saveBook(b)
        // 打磨2：预取下一章内容（图片地址），连续阅读不等待
        prefetchNextChapterImages()
    }

    /// 预取下一章内容（网络书、缓存缺失时）
    private func prefetchNextChapterImages() {
        guard currentIndex + 1 < chapters.count else { return }
        let next = chapters[currentIndex + 1]
        guard container.contentStore.load(bookUrl: book.bookUrl, chapterUrl: next.url) == nil else { return }
        Task {
            guard let source = try? container.sources.getSource(book.origin) else { return }
            if let content = try? await WebBook.getContentAwait(
                bookSource: source, book: book, chapter: next,
                context: container.webBookContext())
            {
                try? container.contentStore.save(bookUrl: book.bookUrl, chapterUrl: next.url, content: content)
            }
        }
    }
}

/// 漫画图片放大查看器（打磨2）：全屏黑底 + 双指缩放 + 双击缩放 + 关闭
private struct MangaImageViewer: View {
    let url: URL
    let onClose: () -> Void
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            CachedRemoteImage(url: url) { phase, retry in
                switch phase {
                case .success(let ui):
                    Image(uiImage: ui)
                        .resizable()
                        .scaledToFit()
                case .failure:
                    VStack(spacing: 8) {
                        Image(systemName: "photo")
                            .foregroundStyle(.white)
                        Button("重试", action: retry)
                            .buttonStyle(.borderedProminent)
                    }
                case .empty:
                    ProgressView()
                        .tint(.white)
                }
            }
            .scaleEffect(scale)
            .gesture(
                MagnificationGesture()
                    .onChanged { value in
                        scale = max(1, lastScale * value)
                    }
                    .onEnded { _ in
                        lastScale = scale
                    }
            )
            .onTapGesture(count: 2) {
                withAnimation {
                    scale = scale > 1 ? 1 : 2
                    lastScale = scale
                }
            }
            Button {
                onClose()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title)
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(16)
            }
            .accessibilityLabel("关闭")
        }
    }
}

/// 漫画目录弹层（P1-D）
private struct MangaTOCView: View {
    let chapters: [Chapter]
    let currentIndex: Int
    let onSelect: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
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
            }
            .navigationTitle("目录")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

/// 视频（等价 Android VideoPlayerActivity；B15 后选集/简介交由 VideoBookPlayerView 处理）
struct MediaVideoView: View {
    let book: Book

    var body: some View {
        VideoBookPlayerView(book: book)
    }
}
