import SwiftUI
import LegadoCore

/// 书籍详情页（等价 Android BookInfoActivity）：简介 + 加入书架 + 开始阅读 + 多源切换
struct BookDetailView: View {
    @EnvironmentObject private var container: AppContainer
    let item: SearchBook
    /// 同名同作者其它源（含当前）；仅 1 个时不展示源列表
    var alternateSources: [SearchBook] = []
    @State private var selected: SearchBook
    @State private var isOnShelf = false
    /// 目录（懒加载，展示前 5 章）
    @State private var chapters: [Chapter] = []
    @State private var showAllChapters = false
    @State private var showSourceSheet = false
    @State private var showCoverFullscreen = false

    init(item: SearchBook, alternateSources: [SearchBook] = []) {
        self.item = item
        self.alternateSources = alternateSources.isEmpty ? [item] : alternateSources
        _selected = State(initialValue: item)
    }

    var body: some View {
        ZStack {
            coverBlurBackground
            ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    AsyncImage(url: selected.coverUrl.flatMap { URL(string: $0) }) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        case .failure:
                            Color.secondary.opacity(0.15)
                                .overlay(Image(systemName: "book").foregroundStyle(.secondary))
                        default:
                            Color.secondary.opacity(0.15)
                                .overlay(ProgressView())
                        }
                    }
                    .frame(width: 84, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("封面原图")
                    .accessibilityIdentifier("封面原图")
                    .onLongPressGesture { showCoverFullscreen = true }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(selected.name)
                            .font(.title3)
                            .bold()
                            .lineLimit(2)
                        if !selected.author.isEmpty {
                            Text(selected.author).font(.subheadline).foregroundStyle(.secondary)
                        }
                        if let kind = selected.kind, !kind.isEmpty {
                            Text(kind).font(.caption).foregroundStyle(.secondary)
                        }
                        if !selected.originName.isEmpty {
                            Text("书源：\(selected.originName)")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        if let latest = selected.latestChapterTitle, !latest.isEmpty {
                            Text("最新章节：\(latest)")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal)

                if alternateSources.count > 1 {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("可用书源（\(alternateSources.count)）")
                            .font(.headline)
                        ForEach(alternateSources, id: \.bookUrl) { src in
                            Button {
                                selected = src
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(src.originName.isEmpty ? src.origin : src.originName)
                                            .font(.subheadline)
                                            .foregroundStyle(.primary)
                                        if let latest = src.latestChapterTitle, !latest.isEmpty {
                                            Text(latest)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    if src.bookUrl == selected.bookUrl {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }

                if let intro = selected.intro, !intro.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("简介").font(.headline)
                        Text(intro)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    .padding(.horizontal)
                }

                if !chapters.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("目录（前 \(min(chapters.count, 5)) 章）").font(.headline)
                        ForEach(chapters.prefix(5), id: \.url) { chapter in
                            Text(chapter.title)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Button("查看全部") { showAllChapters = true }
                            .font(.subheadline)
                            .accessibilityLabel("查看全部目录")
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.vertical)
            }
        }
        .safeAreaInset(edge: .bottom) { bottomActionBar }
        .onAppear { refreshShelf() }
        .onChange(of: selected) { _ in refreshShelf(); Task { await loadChapters() } }
        .task { await loadChapters() }
        .sheet(isPresented: $showAllChapters) { allChaptersSheet }
        .sheet(isPresented: $showSourceSheet) { sourceSheet }
        .fullScreenCover(isPresented: $showCoverFullscreen) { coverFullscreenView }
        .navigationTitle(selected.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// SearchBook → Book（加入书架 / 阅读共用）
    private func makeBook() -> Book {
        var book = Book()
        book.bookUrl = selected.bookUrl
        book.name = selected.name
        book.author = selected.author
        book.kind = selected.kind
        book.coverUrl = selected.coverUrl
        book.intro = selected.intro
        book.wordCount = selected.wordCount
        book.latestChapterTitle = selected.latestChapterTitle
        book.origin = selected.origin
        book.originName = selected.originName
        book.type = selected.type
        book.tocUrl = selected.tocUrl.isEmpty ? selected.bookUrl : selected.tocUrl
        return book
    }

    /// 加入/移出书架（详情页按钮，可在「已在书架」状态再次点击移除）
    private func toggleShelf() {
        if isOnShelf {
            container.deleteBookCascading(selected.bookUrl)
            isOnShelf = false
        } else {
            try? container.books.saveBook(makeBook())
            isOnShelf = true
        }
        Haptics.success()
    }

    /// 同步当前源在书架中的实际状态（进入详情页/切换源时刷新）
    private func refreshShelf() {
        isOnShelf = (try? container.books.getBook(selected.bookUrl)) != nil
    }

    /// 加载目录（优先缓存；网络书按 ReaderContainerView 流程先取详情再取目录）
    private func loadChapters() async {
        let cached = (try? container.books.chapters(bookUrl: selected.bookUrl)) ?? []
        if !cached.isEmpty {
            chapters = cached
            return
        }
        guard let source = try? container.sources.getSource(selected.origin) else { return }
        do {
            let infoBook = try await WebBook.getBookInfoAwait(
                bookSource: source, book: makeBook(), context: container.webBookContext())
            let list = try await WebBook.getChapterListAwait(
                bookSource: source, book: infoBook, context: container.webBookContext())
            if !list.isEmpty {
                chapters = list
                try? container.books.saveChapters(list)
            }
        } catch {
            // 目录拉取失败保持空态（详情页仍可用，目录区不展示）
        }
    }

    /// 封面模糊背景
    private var coverBlurBackground: some View {
        ZStack {
            Color(uiColor: .systemBackground)
            if let url = selected.coverUrl.flatMap({ URL(string: $0) }) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        Color.clear
                    }
                }
                .blur(radius: 30)
                .overlay(Color.black.opacity(0.15))
            }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("封面模糊背景")
    }

    /// 全屏查看原图（长按封面进入）
    private var coverFullscreenView: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let url = selected.coverUrl.flatMap({ URL(string: $0) }) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit()
                    default:
                        ProgressView().tint(.white)
                    }
                }
            }
            VStack {
                HStack {
                    Spacer()
                    Button {
                        showCoverFullscreen = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    .accessibilityLabel("关闭原图")
                    .padding()
                }
                Spacer()
            }
        }
    }

    /// 底部操作菜单
    private var bottomActionBar: some View {
        HStack(spacing: 10) {
            if alternateSources.count > 1 {
                Button { showSourceSheet = true } label: {
                    Label("换源", systemImage: "arrow.triangle.2.circlepath")
                }
                .accessibilityLabel("换源")
            }
            Button { toggleShelf() } label: {
                Label(isOnShelf ? String(localized: "已在书架") : String(localized: "加入书架"), systemImage: isOnShelf ? "checkmark" : "plus")
            }
            .accessibilityLabel(isOnShelf ? String(localized: "已在书架") : String(localized: "加入书架"))
            NavigationLink {
                ReaderDestinationView(book: makeBook())
            } label: {
                Label("开始阅读", systemImage: "book")
            }
            .accessibilityLabel("开始阅读")
            ShareLink(item: shareText) {
                Label("分享", systemImage: "square.and.arrow.up")
            }
            .accessibilityLabel("分享")
            Button { Task { await loadChapters() } } label: {
                Label("刷新", systemImage: "arrow.clockwise")
            }
            .accessibilityLabel("刷新")
        }
        .labelStyle(.titleAndIcon)
        .font(.subheadline)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    /// 全部目录 sheet
    private var allChaptersSheet: some View {
        NavigationStack {
            List(chapters, id: \.url) { chapter in
                Text(chapter.title)
            }
            .navigationTitle("目录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { showAllChapters = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// 换源 sheet
    private var sourceSheet: some View {
        NavigationStack {
            List(alternateSources, id: \.bookUrl) { src in
                Button {
                    selected = src
                    showSourceSheet = false
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(src.originName.isEmpty ? src.origin : src.originName)
                            if let latest = src.latestChapterTitle, !latest.isEmpty {
                                Text(latest).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer()
                        if src.bookUrl == selected.bookUrl {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
            .navigationTitle("换源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { showSourceSheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// 分享文本
    private var shareText: String {
        "\(selected.name) - \(selected.author)\n\(selected.bookUrl)"
    }
}
