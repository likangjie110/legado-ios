import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import LegadoCore

/// 书架（P3 收尾接真实数据 + P1-1 分组/排序/布局）：
/// 分组 chips 切换 + 排序/布局菜单 + 网格视图 + 本地导入 + 进入阅读器
struct BookshelfView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var books: [Book] = []
    @State private var groups: [BookGroup] = []
    @State private var showImporter = false
    @State private var showJSONImporter = false
    @State private var showUrlImport = false
    @State private var exportedJSONURL: URL?
    @State private var editingBook: Book?
    @State private var showEdit = false
    @State private var pendingDelete: Book?
    @State private var path: [Book] = []
    @State private var importError: String?
    @State private var noticeMessage: String?
    @State private var isRefreshing = false
    @State private var detailBook: Book?
    // P1-1：分组 / 排序 / 布局
    @State private var selectedGroupId: Int64 = BookshelfGroup.idAll
    @AppStorage("bookshelf_sort") private var sortRaw = 0
    @AppStorage("bookshelf_layout") private var layoutRaw = 0 // 0 列表 / 2 两列网格 / 3 三列网格
    @AppStorage("bookshelf_show_names") private var showNames = true
    /// 书架内搜索关键字
    @State private var searchText = ""

    private var sort: BookshelfSort { BookshelfSort(rawValue: Int64(sortRaw)) ?? .recentRead }

    /// 当前分组 + 排序 + 搜索过滤后的可见书籍
    private var visibleBooks: [Book] {
        let sorted = sort.apply(BookshelfGroup.filter(books, groupId: selectedGroupId))
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return sorted }
        return sorted.filter {
            $0.name.localizedCaseInsensitiveContains(q)
                || $0.author.localizedCaseInsensitiveContains(q)
        }
    }

    /// chips 展示的自定义分组（show == true）
    private var visibleGroups: [BookGroup] {
        groups.filter { $0.show && $0.groupId > 0 }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if books.isEmpty && selectedGroupId == BookshelfGroup.idAll {
                    emptyState
                } else if visibleBooks.isEmpty {
                    PlaceholderView(title: String(localized: "本组暂无书籍"), systemImage: "books.vertical",
                                    message: String(localized: "切换分组或导入书籍"))
                } else if layoutRaw >= 2 {
                    gridList
                } else {
                    list
                }
            }
            .navigationTitle("书架")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "搜索书架")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    groupPickerMenu
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if isRefreshing {
                        ProgressView()
                    }
                    sortMenu
                    layoutMenu
                    importMenu
                }
            }
            .safeAreaInset(edge: .top) { groupChips }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: Self.importTypes,
                allowsMultipleSelection: true
            ) { result in
                importFiles(result)
            }
            .fileImporter(
                isPresented: $showJSONImporter,
                allowedContentTypes: [.json, .plainText],
                allowsMultipleSelection: false
            ) { result in
                importBookshelfJSON(result)
            }
            .sheet(isPresented: $showUrlImport) {
                UrlImportView()
                    .environmentObject(container)
            }
            .sheet(item: $detailBook) { book in
                BookshelfBookDetailView(book: book)
                    .environmentObject(container)
            }
            .sheet(isPresented: $showEdit) {
                if let editingBook {
                    BookEditView(book: editingBook) { saved in
                        try? container.books.saveBook(saved)
                    }
                }
            }
            .toast(noticeMessage)
            .navigationDestination(for: Book.self) { book in
                ReaderDestinationView(book: book)
            }
            .task {
                // 响应式书架数据（等价 Android Flow）
                for await list in container.books.flowBooks() {
                    books = list
                }
            }
            .task {
                for await list in container.sources.flowGroups() {
                    groups = list
                }
            }
            .alert("导入失败", isPresented: Binding(
                get: { importError != nil },
                set: { if !$0 { importError = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(importError ?? "")
            }
            .alert("删除《\(pendingDelete?.name ?? "")》？", isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            )) {
                Button("删除", role: .destructive) {
                    if let book = pendingDelete {
                        container.deleteBookCascading(book.bookUrl)
                    }
                    pendingDelete = nil
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将从书架移除，并清理该书章节缓存与书签。")
            }
        }
    }

    // MARK: - 列表 / 网格

    private var list: some View {
        List {
            ForEach(visibleBooks, id: \.bookUrl) { book in
                NavigationLink(value: book) {
                    BookRowView(book: book)
                }
                .contextMenu {
                    Button {
                        detailBook = book
                    } label: {
                        Label("查看详情", systemImage: "info.circle")
                    }
                    Button {
                        editingBook = book
                        showEdit = true
                    } label: {
                        Label("编辑", systemImage: "pencil")
                    }
                    Button("删除", role: .destructive) {
                        pendingDelete = book
                    }
                }
                .swipeActions(edge: .trailing) {
                    Button("删除", role: .destructive) {
                        pendingDelete = book
                    }
                    Button("编辑") {
                        editingBook = book
                        showEdit = true
                    }
                    .tint(.blue)
                }
            }
        }
        .listTransparentBackground()
        .refreshable { await refreshAllNetworkBooks() }
    }

    private var gridList: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12),
                            count: layoutRaw == 3 ? 3 : 2)
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(visibleBooks, id: \.bookUrl) { book in
                    NavigationLink(value: book) {
                        BookGridCell(book: book, showName: showNames)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            detailBook = book
                        } label: {
                            Label("查看详情", systemImage: "info.circle")
                        }
                        Button("编辑") {
                            editingBook = book
                            showEdit = true
                        }
                        Button("删除", role: .destructive) {
                            pendingDelete = book
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .refreshable { await refreshAllNetworkBooks() }
    }

    /// 下拉刷新：并行更新当前可见网络书目录（跳过本地书）
    private func refreshAllNetworkBooks() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        guard visibleBooks.contains(where: { BookshelfTocRefresher.canRefresh($0) }) else {
            noticeMessage = String(localized: "当前没有可更新的网络书")
            return
        }
        let result = await BookshelfRefresh.refreshAll(books: visibleBooks, container: container)
        if result.fail == 0 {
            noticeMessage = result.newChapters > 0
                ? String(localized: "已更新 \(result.ok) 本，新增 \(result.newChapters) 章")
                : String(localized: "已更新 \(result.ok) 本目录")
        } else {
            noticeMessage = String(localized: "更新完成：成功 \(result.ok)，失败 \(result.fail)")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "books.vertical")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("书架空空如也")
                .foregroundStyle(.secondary)
            Text("搜索书籍或导入本地 TXT/EPUB")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 工具栏

    /// 分组切换（下拉菜单：全部 + 内置筛选 + 自定义分组）
    private var groupPickerMenu: some View {
        Menu {
            Button {
                selectedGroupId = BookshelfGroup.idAll
            } label: {
                Label("全部", systemImage: selectedGroupId == BookshelfGroup.idAll ? "checkmark" : "books.vertical")
            }
            Divider()
            builtinFilter(id: BookshelfGroup.idLocal, name: String(localized: "本地书"), image: "internaldrive")
            builtinFilter(id: BookshelfGroup.idAudio, name: String(localized: "音频书"), image: "headphones")
            builtinFilter(id: BookshelfGroup.idVideo, name: String(localized: "视频书"), image: "video")
            Divider()
            ForEach(groups.filter { $0.groupId > 0 }, id: \.groupId) { group in
                Button {
                    selectedGroupId = group.groupId
                } label: {
                    Label(group.groupName, systemImage: selectedGroupId == group.groupId ? "checkmark" : "folder")
                }
            }
        } label: {
            Image(systemName: "folder")
        }
        .accessibilityLabel("分组")
    }

    private func builtinFilter(id: Int64, name: String, image: String) -> some View {
        Button {
            selectedGroupId = id
        } label: {
            Label(name, systemImage: selectedGroupId == id ? "checkmark" : image)
        }
    }

    /// 排序菜单（6 种，对齐 Android BookSort）
    private var sortMenu: some View {
        Menu {
            ForEach(BookshelfSort.allCases, id: \.rawValue) { s in
                Button {
                    sortRaw = Int(s.rawValue)
                } label: {
                    Label(sortName(s), systemImage: sort == s ? "checkmark" : "")
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .accessibilityLabel("排序")
    }

    private func sortName(_ s: BookshelfSort) -> String {
        switch s {
        case .recentRead: return String(localized: "最近阅读")
        case .recentUpdate: return String(localized: "最近更新")
        case .name: return String(localized: "书名")
        case .custom: return String(localized: "自定义")
        case .combined: return String(localized: "综合排序")
        case .author: return String(localized: "作者")
        }
    }

    /// 布局菜单（列表/两列/三列 + 书名显示）
    private var layoutMenu: some View {
        Menu {
            Button {
                layoutRaw = 0
            } label: {
                Label("列表", systemImage: layoutRaw == 0 ? "checkmark" : "list.bullet")
            }
            Button {
                layoutRaw = 2
            } label: {
                Label("两列网格", systemImage: layoutRaw == 2 ? "checkmark" : "square.grid.2x2")
            }
            Button {
                layoutRaw = 3
            } label: {
                Label("三列网格", systemImage: layoutRaw == 3 ? "checkmark" : "square.grid.3x3")
            }
            Divider()
            if layoutRaw >= 2 {
                Button {
                    showNames.toggle()
                } label: {
                    Label(showNames ? String(localized: "隐藏书名") : String(localized: "显示书名"),
                          systemImage: showNames ? "checkmark" : "textformat")
                }
            }
        } label: {
            Image(systemName: "square.grid.2x2")
        }
        .accessibilityLabel("布局")
    }

    /// 导入/管理菜单（保留既有「导入」入口与菜单项，UI 测试依赖）
    private var importMenu: some View {
        Menu {
            Button("本地导入") { showImporter = true }
            Button {
                showUrlImport = true
            } label: {
                Label("网址导入", systemImage: "link")
            }
            NavigationLink {
                RemoteImportView()
            } label: {
                Label("远程导入", systemImage: "icloud.and.arrow.down")
            }
            Divider()
            Button {
                exportBookshelfJSON()
            } label: {
                Label("导出书架 JSON", systemImage: "square.and.arrow.up")
            }
            if let exportedJSONURL {
                ShareLink(item: exportedJSONURL) {
                    Label("分享 \(exportedJSONURL.lastPathComponent)", systemImage: "square.and.arrow.up.on.square")
                }
            }
            Button {
                showJSONImporter = true
            } label: {
                Label("导入书架 JSON", systemImage: "doc.badge.arrow.up")
            }
            Divider()
            NavigationLink {
                BookshelfManageView()
            } label: {
                Label("书架管理", systemImage: "list.bullet")
            }
            NavigationLink {
                GroupManageView()
            } label: {
                Label("分组管理", systemImage: "folder.badge.gearshape")
            }
            Divider()
            Button("更新目录") {
                Task { await refreshAllNetworkBooks() }
            }
            NavigationLink {
                CacheSettingsView()
            } label: {
                Label("缓存管理", systemImage: "internaldrive")
            }
        } label: {
            Image(systemName: "square.and.arrow.down")
        }
        .accessibilityLabel("导入")
    }

    private func exportBookshelfJSON() {
        do {
            let data = try BookshelfJSON.encode(books)
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let url = docs.appendingPathComponent("legado-bookshelf-\(Int(Date().timeIntervalSince1970)).json")
            try data.write(to: url, options: .atomic)
            exportedJSONURL = url
            noticeMessage = String(localized: "已导出 \(books.count) 本书到 Documents")
            Haptics.success()
        } catch {
            importError = String(localized: "导出失败：\(error.localizedDescription)")
        }
    }

    private func importBookshelfJSON(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let err):
            importError = err.localizedDescription
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let imported = try BookshelfJSON.decode(data)
                for book in imported where !book.bookUrl.isEmpty {
                    try container.books.saveBook(book)
                }
                noticeMessage = String(localized: "已导入 \(imported.count) 本书（同 URL 覆盖）")
                Haptics.success()
            } catch {
                importError = String(localized: "JSON 导入失败：\(error.localizedDescription)")
            }
        }
    }

    /// 分组 chips（横向滚动：全部 + 自定义分组）
    private var groupChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(name: String(localized: "全部"), id: BookshelfGroup.idAll)
                ForEach(visibleGroups, id: \.groupId) { group in
                    chip(name: group.groupName, id: group.groupId)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .background(.bar)
    }

    private func chip(name: String, id: Int64) -> some View {
        Button {
            selectedGroupId = id
        } label: {
            Text(name)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(selectedGroupId == id ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12),
                            in: Capsule())
                .foregroundStyle(selectedGroupId == id ? Color.accentColor : .primary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 导入

    private static var importTypes: [UTType] {
        var types: [UTType] = [.plainText]
        if let epub = UTType(filenameExtension: "epub") {
            types.append(epub)
        }
        if let md = UTType(filenameExtension: "md") {
            types.append(md)
        }
        return types
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            for url in urls {
                importOne(url)
            }
        case .failure(let error):
            importError = error.localizedDescription
        }
    }

    private func importOne(_ url: URL) {
        Task {
            do {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let rules = (try? container.system.allTxtTocRules()) ?? []
                let imported = try LocalBookImporter.importFile(url: url, tocRules: rules)
                try container.books.saveBook(imported.book)
                try container.books.saveChapters(imported.chapters)
                for (i, chapter) in imported.chapters.enumerated() {
                    if i < imported.contents.count {
                        try container.contentStore.save(
                            bookUrl: imported.book.bookUrl,
                            chapterUrl: chapter.url,
                            content: imported.contents[i]
                        )
                    }
                }
            } catch {
                importError = "\(url.lastPathComponent): \(error.localizedDescription)"
            }
        }
    }
}

/// 书架长按 → 书籍详情（对齐 Android 书长按进详情）
struct BookshelfBookDetailView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.dismiss) private var dismiss
    let book: Book
    /// 当前书籍（自定义封面后立即更新并触发视图刷新）
    @State private var currentBook: Book
    @State private var chapterCount = 0
    /// 任务5：自定义封面（相册导入存 Documents/covers/<bookId>.jpg）
    @State private var showCoverPicker = false
    @State private var pickedCover: PhotosPickerItem?
    @State private var coverMessage: String?

    init(book: Book) {
        self.book = book
        _currentBook = State(initialValue: book)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 14) {
                        BookCoverView(name: book.name.isEmpty ? String(localized: "书") : book.name,
                                      coverUrl: book.coverUrl,
                                      customCoverUrl: currentBook.customCoverUrl,
                                      width: 84, height: 112)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(book.name.isEmpty ? String(localized: "未命名") : book.name)
                                .font(.title3).bold()
                                .lineLimit(2)
                            if !book.author.isEmpty {
                                Text(book.author).font(.subheadline).foregroundStyle(.secondary)
                            }
                            if !book.originName.isEmpty {
                                Text("书源：\(book.originName)")
                                    .font(.caption).foregroundStyle(.tertiary).lineLimit(1)
                            }
                            Text("共 \(chapterCount) 章")
                                .font(.caption).foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            HStack(spacing: 12) {
                                NavigationLink {
                                    ReaderDestinationView(book: book)
                                } label: {
                                    Text("继续阅读")
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            .font(.subheadline)
                        }
                    }
                    .padding(.horizontal)

                    if let intro = book.intro, !intro.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("简介").font(.headline)
                            Text(intro)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        .padding(.horizontal)
                    }
                }
                .padding(.vertical)
            }
            .navigationTitle(book.name.isEmpty ? String(localized: "详情") : book.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            showCoverPicker = true
                        } label: {
                            Label("从相册选择封面", systemImage: "photo")
                        }
                        Button("恢复默认封面", role: .destructive) {
                            restoreDefaultCover()
                        }
                    } label: {
                        Image(systemName: "photo.badge.plus")
                    }
                    .accessibilityLabel("自定义封面")
                }
            }
            .photosPicker(isPresented: $showCoverPicker, selection: $pickedCover, matching: .images)
            .onChange(of: pickedCover) { newItem in
                Task { await saveCover(from: newItem) }
            }
            .toast(coverMessage)
            .task {
                chapterCount = (try? container.books.chapters(bookUrl: book.bookUrl).count) ?? 0
            }
        }
    }

    /// 任务5：自定义封面目录 Documents/covers/。
    private static func coversDirectory() -> URL? {
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let covers = dir.appendingPathComponent("covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: covers, withIntermediateDirectories: true)
        return covers
    }

    /// 稳定文件名校：以 bookUrl 为依据（URL 编码），保证同书每次保存落在同一路径。
    private static func coverFileName(for bookUrl: String) -> String {
        let encoded = bookUrl.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "book"
        return encoded.isEmpty ? "book.jpg" : "\(encoded).jpg"
    }

    /// 当前书的封面文件路径（未设置自定义封面时也返回路径，供恢复默认删除用）。
    private static func coverFileURL(for bookUrl: String) -> URL? {
        coversDirectory()?.appendingPathComponent(coverFileName(for: bookUrl))
    }

    /// 保存相册选中的封面：压缩写 Documents/covers/<bookId>.jpg，并写 Book.customCoverUrl。
    private func saveCover(from item: PhotosPickerItem?) async {
        guard let item else { return }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data),
              let jpg = image.jpegData(compressionQuality: 0.85),
              let url = Self.coverFileURL(for: book.bookUrl) else {
            coverMessage = String(localized: "选择或处理图片失败")
            return
        }
        do {
            try jpg.write(to: url, options: .atomic)
            var updated = currentBook
            updated.customCoverUrl = url.path
            try? container.books.saveBook(updated)
            currentBook = updated
            coverMessage = String(localized: "已设置自定义封面")
            Haptics.success()
        } catch {
            coverMessage = String(localized: "保存封面失败")
        }
    }

    /// 恢复默认封面：删除本地封面文件并清除 customCoverUrl。
    private func restoreDefaultCover() {
        if let url = Self.coverFileURL(for: book.bookUrl) {
            try? FileManager.default.removeItem(at: url)
        }
        var updated = currentBook
        updated.customCoverUrl = nil
        try? container.books.saveBook(updated)
        currentBook = updated
        coverMessage = String(localized: "已恢复默认封面")
        Haptics.success()
    }
}

/// 书架行（列表布局）
private struct BookRowView: View {
    let book: Book

    var body: some View {
        HStack(spacing: 12) {
            BookCoverView(
                name: book.name.isEmpty ? String(localized: "书") : book.name,
                coverUrl: book.coverUrl,
                customCoverUrl: book.customCoverUrl,
                width: 36,
                height: 48
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(book.name.isEmpty ? String(localized: "未命名") : book.name)
                    .font(.body)
                    .lineLimit(1)
                if let chapter = book.durChapterTitle, !chapter.isEmpty {
                    Text(chapter)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if unreadCount > 0 {
                Text("\(unreadCount)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor, in: Capsule())
                    .accessibilityLabel("未读 \(unreadCount)")
            }
            if book.origin.hasPrefix("loc_") {
                Text("本地")
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.15), in: Capsule())
            }
        }
        .padding(.vertical, 2)
    }

    private var unreadCount: Int {
        max(Int(book.totalChapterNum - book.durChapterIndex - 1), 0)
    }
}

/// 书架网格单元（P1-1：大封面 + 可选书名）
private struct BookGridCell: View {
    let book: Book
    let showName: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            BookCoverView(name: book.name.isEmpty ? String(localized: "书") : book.name,
                          coverUrl: book.coverUrl,
                          customCoverUrl: book.customCoverUrl,
                          width: 90, height: 120)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .topTrailing) {
                    if unreadCount > 0 {
                        Text("\(unreadCount)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.accentColor, in: Capsule())
                            .accessibilityLabel("未读 \(unreadCount)")
                    }
                }
            if showName {
                Text(book.name.isEmpty ? String(localized: "未命名") : book.name)
                    .font(.caption)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var unreadCount: Int {
        max(Int(book.totalChapterNum - book.durChapterIndex - 1), 0)
    }
}
