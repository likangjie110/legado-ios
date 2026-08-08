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
struct MediaMangaView: View {
    @EnvironmentObject private var container: AppContainer
    let book: Book
    @State private var chapters: [Chapter] = []
    @State private var imageURLs: [String] = []
    @State private var loaded = false

    var body: some View {
        Group {
            if imageURLs.isEmpty {
                List(chapters, id: \.url) { chapter in
                    Button {
                        loadImages(for: chapter)
                    } label: {
                        Text(chapter.title).lineLimit(1)
                    }
                }
                .overlay {
                    if chapters.isEmpty && loaded {
                        PlaceholderView(title: "暂无章节", systemImage: "photo", message: "无法获取漫画目录")
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(imageURLs.enumerated()), id: \.offset) { _, url in
                            if let u = URL(string: url) {
                                // P2-13：带缓存加载，避免翻页时重复请求
                                CachedRemoteImage(url: u) { phase in
                                    switch phase {
                                    case .success(let ui):
                                        Image(uiImage: ui).resizable().scaledToFit()
                                    case .failure:
                                        Color.gray.frame(height: 120)
                                            .overlay(Image(systemName: "photo").foregroundStyle(.white))
                                    case .empty:
                                        ProgressView().frame(height: 120)
                                    }
                                }
                            } else {
                                Color.gray.frame(height: 120)
                                    .overlay(Image(systemName: "photo").foregroundStyle(.white))
                            }
                        }
                    }
                }
                .background(Color.black)
            }
        }
        .navigationTitle(book.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await load()
            loaded = true
        }
    }

    private func load() async {
        chapters = (try? container.books.chapters(bookUrl: book.bookUrl)) ?? []
        if chapters.isEmpty, let source = try? container.sources.getSource(book.origin) {
            chapters = (try? await WebBook.getChapterListAwait(
                bookSource: source, book: book, context: container.webBookContext())) ?? []
        }
        if let first = chapters.first {
            loadImages(for: first)
        }
    }

    private func loadImages(for chapter: Chapter) {
        let content = container.contentStore.load(bookUrl: book.bookUrl, chapterUrl: chapter.url) ?? ""
        let lines = content.split(separator: "\n").map(String.init).filter { $0.hasPrefix("http") }
        imageURLs = lines.isEmpty ? (chapter.url.hasPrefix("http") ? [chapter.url] : []) : lines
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
