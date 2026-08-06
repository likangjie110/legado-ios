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

    private var currentChapter: Chapter? {
        chapters.indices.contains(currentIndex) ? chapters[currentIndex] : nil
    }

    var body: some View {
        Group {
            if loading {
                VStack(spacing: 10) {
                    ProgressView("加载章节…")
                    if let loadError {
                        Text(loadError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            } else if chapters.isEmpty {
                PlaceholderView(title: "暂无章节", systemImage: "list.bullet", message: "无法获取目录")
            } else {
                ReaderView(
                    title: currentChapter?.title ?? book.name,
                    content: chapterContent,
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
            // 网络书：拉取目录
            if let source = try? container.sources.getSource(book.origin) {
                do {
                    let list = try await WebBook.getChapterListAwait(
                        bookSource: source, book: book, context: container.webBookContext()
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
        loading = false
        if !chapters.isEmpty {
            await loadContent()
        }
    }

    private func loadContent() async {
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
                try? container.contentStore.save(
                    bookUrl: book.bookUrl, chapterUrl: chapter.url, content: content
                )
            } catch {
                chapterContent = "正文加载失败: \(error.localizedDescription)"
            }
        }
    }

    /// TTS 读完当前章 → 自动切下一章继续朗读
    private func advanceForTTS() {
        guard container.tts.isActive == false,
              currentIndex + 1 < chapters.count else { return }
        goChapter(currentIndex + 1)
        Task { @MainActor in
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
            } catch {
                loadError = "下载失败: \(error.localizedDescription)"
            }
        }
    }

    private func goChapter(_ index: Int) {
        guard index >= 0 && index < chapters.count else { return }
        guard index != currentIndex else { return }
        currentIndex = index
        saveProgress()
        chapterContent = ""
        Task { await loadContent() }
    }

    /// 保存阅读进度（等价 Android book.save()）
    private func saveProgress() {
        guard let chapter = currentChapter else { return }
        var b = book
        b.durChapterIndex = Int64(currentIndex)
        b.durChapterTitle = chapter.title
        try? container.books.saveBook(b)
    }
}

/// 目录弹层
private struct TOCView: View {
    let chapters: [Chapter]
    let currentIndex: Int
    let onSelect: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(Array(chapters.enumerated()), id: \.element.url) { index, chapter in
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
