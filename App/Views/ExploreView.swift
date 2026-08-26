import SwiftUI
import LegadoCore

/// 发现页（P2 收尾）：按书源展示探索列表（exploreUrl + ExploreRule）
struct ExploreView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var sources: [BookSource] = []
    @State private var path: [Book] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section("发现频道") {
                    ForEach(sources, id: \.bookSourceUrl) { source in
                        NavigationLink(value: source) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(source.bookSourceName)
                                    .font(.body)
                                if let comment = source.bookSourceComment, !comment.isEmpty {
                                    Text(comment)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                        }
                    }
                }
            }
            .listTransparentBackground()
            .overlay {
                if sources.isEmpty {
                    PlaceholderView(
                        title: String(localized: "无书源"),
                        systemImage: "safari",
                        message: String(localized: "请先在「我的 → 书源管理」导入书源")
                    )
                }
            }
            .navigationTitle("发现")
            .navigationDestination(for: BookSource.self) { source in
                ExploreSourceView(source: source)
            }
            .navigationDestination(for: Book.self) { book in
                ReaderDestinationView(book: book)
            }
        }
        .task {
            for await list in container.sources.flowEnabled() {
                sources = list.filter { !($0.exploreUrl ?? "").isEmpty }
            }
        }
    }
}

/// 单个书源的探索列表
private struct ExploreSourceView: View {
    @EnvironmentObject private var container: AppContainer
    let source: BookSource

    @State private var books: [SearchBook] = []
    @State private var loading = true
    @State private var errorMessage: String?
    // B6：exploreKinds 分类（exploreUrl 解析；多个时渲染 chips 切换）
    @State private var kinds: [ExploreKind] = []
    @State private var selectedKindUrl: String?
    // B6-2：非 url 控件（text/select/toggle）的表单值（keyed by kind.title，对齐 infoMap）
    @State private var controlValues: [String: String] = [:]
    // 任务5：当前书架书籍（按 bookUrl 索引，用于结果行展示书架上已有的自定义封面）
    @State private var shelfBooks: [String: Book] = [:]
    // B6-3：探索分页（exploreBookAwait(page:)）
    @State private var currentPage = 1

    private var formKinds: [ExploreKind] {
        kinds.filter { $0.type != ExploreKind.TypeConst.url }
    }

    var body: some View {
        Group {
            if loading {
                ProgressView("加载中…")
            } else if let errorMessage {
                PlaceholderView(title: String(localized: "加载失败"), systemImage: "exclamationmark.triangle", message: errorMessage)
            } else if books.isEmpty {
                PlaceholderView(title: String(localized: "暂无内容"), systemImage: "tray", message: String(localized: "该书源没有发现内容"))
            } else {
                List(books, id: \.bookUrl) { item in
                    ExploreBookRow(item: item, customCoverUrl: shelfBooks[item.bookUrl]?.customCoverUrl) {
                        addToShelf(item)
                    }
                }
                .listTransparentBackground()
            }
        }
        .safeAreaInset(edge: .top) {
            VStack(spacing: 0) {
                if kinds.count > 1 {
                    kindChipsBar
                }
                if !formKinds.isEmpty {
                    controlForm
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !books.isEmpty && errorMessage == nil {
                paginationBar
            }
        }
        .navigationTitle(source.bookSourceName)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            for await books in container.books.flowBooks() {
                shelfBooks = Dictionary(uniqueKeysWithValues: books.map { ($0.bookUrl, $0) })
            }
        }
        .task {
            let client = container.httpClient
            let src = source
            let ctx = WebBook.Context(client: client)
            let resolved = await Task.detached {
                ExploreKindResolver.resolve(exploreUrl: src.exploreUrl, bookSource: src, context: ctx)
            }.value
            kinds = resolved.filter { $0.url != nil || $0.type != ExploreKind.TypeConst.url }
            currentPage = 1
            await load(url: selectedKindUrl ?? source.exploreUrl, page: 1)
        }
    }

    /// B6-3：上一页 / 页码 / 下一页
    private var paginationBar: some View {
        HStack {
            Button("上一页") { prevPage() }
                .disabled(currentPage <= 1)
            Spacer()
            Text("第 \(currentPage) 页")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("下一页") { nextPage() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .accessibilityLabel("探索分页")
    }

    private func prevPage() {
        guard currentPage > 1 else { return }
        currentPage -= 1
        reloadPage()
    }

    private func nextPage() {
        currentPage += 1
        reloadPage()
    }

    private func reloadPage() {
        loading = true
        errorMessage = nil
        Task { await load(url: selectedKindUrl ?? source.exploreUrl, page: currentPage) }
    }

    /// 非 url 控件表单（B6-2：text/select/toggle + 搜索）
    private var controlForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(formKinds, id: \.title) { kind in
                control(for: kind)
            }
            Button {
                searchByControls()
            } label: {
                Text("搜索")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel("搜索")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }

    @ViewBuilder
    private func control(for kind: ExploreKind) -> some View {
        switch kind.type {
        case ExploreKind.TypeConst.text:
            TextField(kind.title.isEmpty ? String(localized: "输入") : kind.title, text: Binding(
                get: { controlValues[kind.title] ?? "" },
                set: { controlValues[kind.title] = $0 }
            ))
            .textFieldStyle(.roundedBorder)
        case ExploreKind.TypeConst.select:
            Picker(kind.title, selection: Binding(
                get: { controlValues[kind.title] ?? (kind.default ?? kind.chars?.first ?? "") },
                set: { controlValues[kind.title] = $0 }
            )) {
                ForEach(kind.chars ?? [], id: \.self) { opt in
                    Text(opt ?? "").tag(opt ?? "")
                }
            }
        case ExploreKind.TypeConst.toggle:
            Toggle(kind.title, isOn: Binding(
                get: { controlValues[kind.title] == "1" },
                set: { controlValues[kind.title] = $0 ? "1" : "0" }
            ))
        default:
            EmptyView()
        }
    }

    /// B6-2：把控件值替换进 exploreUrl 模板，重新加载。
    private func searchByControls() {
        let template = source.exploreUrl ?? ""
        let url = ExploreUrlBuilder.build(template: template, values: controlValues)
        guard !url.isEmpty else { return }
        selectedKindUrl = url
        loading = true
        errorMessage = nil
        currentPage = 1
        Task { await load(url: url, page: 1) }
    }

    private var kindChipsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(kinds, id: \.title) { kind in
                    Button {
                        loadKind(kind)
                    } label: {
                        Text(kind.title)
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                selectedKindUrl == kind.url ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.1),
                                in: Capsule())
                            .foregroundStyle(selectedKindUrl == kind.url ? Color.accentColor : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(.ultraThinMaterial)
    }

    private func load(url: String?, page: Int) async {
        defer { loading = false }
        guard let url else { return }
        do {
            books = try await WebBook.exploreBookAwait(
                bookSource: source, url: url, page: page, context: container.webBookContext()
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadKind(_ kind: ExploreKind) {
        guard let url = kind.url else { return }
        selectedKindUrl = url
        loading = true
        errorMessage = nil
        currentPage = 1
        Task { await load(url: url, page: 1) }
    }

    private func addToShelf(_ item: SearchBook) {
        var book = Book()
        book.bookUrl = item.bookUrl
        book.name = item.name
        book.author = item.author
        book.kind = item.kind
        book.coverUrl = item.coverUrl
        book.intro = item.intro
        book.wordCount = item.wordCount
        book.latestChapterTitle = item.latestChapterTitle
        book.origin = item.origin
        book.originName = item.originName
        book.type = item.type
        book.tocUrl = item.tocUrl.isEmpty ? item.bookUrl : item.tocUrl
        try? container.books.saveBook(book)
    }
}

/// 探索结果行
private struct ExploreBookRow: View {
    let item: SearchBook
    /// 书架上对应书籍的自定义封面（任务5，与书架行为一致）
    let customCoverUrl: String?
    let onAdd: () -> Void
    @State private var added = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BookCoverView(name: item.name, coverUrl: item.coverUrl, customCoverUrl: customCoverUrl)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(item.author.isEmpty ? String(localized: "未知作者") : item.author)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let intro = item.intro, !intro.isEmpty {
                    Text(intro)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
            }
            Spacer()
            Button(added ? String(localized: "已加入") : String(localized: "加入书架")) {
                added = true
                Haptics.success()
                onAdd()
            }
            .buttonStyle(.bordered)
            .font(.caption)
            .disabled(added)
        }
        .padding(.vertical, 2)
    }
}
