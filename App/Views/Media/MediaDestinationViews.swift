import SwiftUI
import AVKit
import LegadoCore

/// 阅读器分发：按书类型路由到文本阅读器 / 音频 / 漫画 / 视频（等价 Android ReadBookActivity 分发）
struct ReaderDestinationView: View {
    let book: Book

    var body: some View {
        switch book.type {
        case 1:
            MediaAudioBookView(book: book)
        case 2:
            MediaMangaView(book: book)
        case 3:
            MediaVideoView(book: book)
        default:
            ReaderContainerView(book: book)
        }
    }
}

/// 音频书（等价 Android AudioPlayActivity，书源接线）
struct MediaAudioBookView: View {
    @EnvironmentObject private var container: AppContainer
    let book: Book
    @StateObject private var model = AudioBookViewModel()
    @State private var loaded = false

    var body: some View {
        VStack(spacing: 20) {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.accentColor.opacity(0.15))
                .frame(width: 120, height: 160)
                .overlay(Image(systemName: "headphones").font(.system(size: 48)).foregroundStyle(Color.accentColor))
            Text(model.title.isEmpty ? "音频书" : model.title)
                .font(.headline)
            Text(model.currentTitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(spacing: 40) {
                Button { model.previous() } label: { Image(systemName: "backward.fill").font(.title2) }
                Button { model.playPause() } label: {
                    Image(systemName: model.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 56))
                }
                Button { model.next() } label: { Image(systemName: "forward.fill").font(.title2) }
            }
            List(model.items, id: \.self) { url in
                Button {
                    model.playIndex(url)
                } label: {
                    HStack {
                        Text(URL(string: url)?.lastPathComponent ?? url)
                            .lineLimit(1)
                        Spacer()
                        if model.currentURL == url {
                            Image(systemName: "speaker.wave.2.fill").foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
            .listStyle(.plain)
        }
        .padding()
        .navigationTitle(book.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        guard !loaded else { return }
        loaded = true
        let chapters = await loadChapters()
        model.load(items: chapters.map { $0.url }, titles: chapters.map { $0.title }, title: book.name)
    }

    private func loadChapters() async -> [Chapter] {
        let local = (try? container.books.chapters(bookUrl: book.bookUrl)) ?? []
        guard local.isEmpty, let source = try? container.sources.getSource(book.origin) else { return local }
        return (try? await WebBook.getChapterListAwait(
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

    private var currentChapter: Chapter? {
        chapters.indices.contains(currentIndex) ? chapters[currentIndex] : nil
    }

    var body: some View {
        Group {
            if loaded && chapters.isEmpty {
                PlaceholderView(title: "暂无章节", systemImage: "photo", message: "无法获取漫画目录")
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
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(imageURLs.enumerated()), id: \.offset) { _, url in
                                if let u = URL(string: url) {
                                    // P2-13：带缓存加载；打磨2：单图失败可点击重试、点击图片放大查看
                                    CachedRemoteImage(url: u) { phase, retry in
                                        switch phase {
                                        case .success(let ui):
                                            Image(uiImage: ui).resizable().scaledToFit()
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
                                } else {
                                    Color.gray.frame(height: 120)
                                        .overlay(Image(systemName: "photo").foregroundStyle(.white))
                                }
                            }
                        }
                    }
                    .background(Color.black)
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
                }
            }
        }
        .sheet(isPresented: $showTOC) {
            MangaTOCView(chapters: chapters, currentIndex: currentIndex) { index in
                goChapter(index)
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { viewerURL != nil },
            set: { if !$0 { viewerURL = nil } }
        )) {
            if let viewerURL, let url = URL(string: viewerURL) {
                MangaImageViewer(url: url) { self.viewerURL = nil }
            }
        }
        .task {
            await load()
        }
    }

    private func load() async {
        guard !loaded else { return }
        loaded = true
        chapters = (try? container.books.chapters(bookUrl: book.bookUrl)) ?? []
        if chapters.isEmpty, let source = try? container.sources.getSource(book.origin) {
            chapters = (try? await WebBook.getChapterListAwait(
                bookSource: source, book: book, context: container.webBookContext())) ?? []
        }
        currentIndex = min(Int(book.durChapterIndex), max(chapters.count - 1, 0))
        if let first = chapters.indices.contains(currentIndex) ? chapters[currentIndex] : chapters.first,
           let idx = chapters.firstIndex(where: { $0.url == first.url }) {
            await loadImages(for: first, at: idx)
        }
    }

    private func goChapter(_ index: Int) {
        guard index >= 0 && index < chapters.count, index != currentIndex else { return }
        Task {
            await loadImages(for: chapters[index], at: index)
        }
    }

    /// 解析章节图片地址并加载：优先缓存，网络书缓存缺失时拉取章节内容（图片地址文本）兜底
    private func loadImages(for chapter: Chapter, at index: Int) async {
        chapterLoading = true
        defer { chapterLoading = false }
        currentIndex = index
        var content = container.contentStore.load(bookUrl: book.bookUrl, chapterUrl: chapter.url)
        if (content ?? "").isEmpty, !book.origin.hasPrefix("loc_"),
           let source = try? container.sources.getSource(book.origin) {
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
                context: container.webBookContext()) {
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

/// 视频（等价 Android VideoPlayerActivity，书源接线：播放首章）
struct MediaVideoView: View {
    @EnvironmentObject private var container: AppContainer
    let book: Book
    @State private var url: String?
    @State private var loaded = false

    var body: some View {
        Group {
            if let url, let videoURL = URL(string: url) {
                VideoPlayer(player: AVPlayer(url: videoURL))
                    .ignoresSafeArea()
            } else {
                VStack(spacing: 12) {
                    if loaded {
                        Image(systemName: "video.slash").font(.largeTitle).foregroundStyle(.secondary)
                        Text("暂无视频地址").foregroundStyle(.secondary)
                    } else {
                        ProgressView("加载中…")
                    }
                }
            }
        }
        .navigationTitle(book.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        guard !loaded else { return }
        loaded = true
        var chapters = (try? container.books.chapters(bookUrl: book.bookUrl)) ?? []
        if chapters.isEmpty, let source = try? container.sources.getSource(book.origin) {
            chapters = (try? await WebBook.getChapterListAwait(
                bookSource: source, book: book, context: container.webBookContext())) ?? []
        }
        url = chapters.first?.url
    }
}
