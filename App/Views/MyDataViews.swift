import SwiftUI
import LegadoCore

// MARK: - 替换规则

/// 替换净化规则列表（等价 Android ReplaceRuleActivity）
struct ReplaceRulesView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var rules: [ReplaceRule] = []
    @State private var editing: ReplaceRule?
    @State private var showEditor = false

    var body: some View {
        List {
            Section("替换规则（\(rules.count)）") {
                ForEach(rules, id: \.id) { rule in
                    Button {
                        editing = rule
                        showEditor = true
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.name.isEmpty ? rule.pattern : rule.name)
                                    .font(.body)
                                    .lineLimit(1)
                                Text("\(rule.pattern) → \(rule.replacement)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                if let mark = ruleMark(rule) {
                                    Text(mark)
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { rule.isEnabled },
                                set: { on in toggle(rule, enabled: on) }
                            ))
                            .labelsHidden()
                        }
                    }
                }
                .onDelete { offsets in
                    for i in offsets {
                        if let id = rules[i].id {
                            try? container.search.deleteReplaceRule(id: id)
                        }
                    }
                }
            }
        }
        .listTransparentBackground()
        .navigationTitle("替换规则")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("添加") {
                    editing = nil
                    showEditor = true
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            ReplaceRuleEditorView(rule: editing) { saved in
                try? container.search.saveReplaceRule(saved)
            }
        }
        .task {
            for await list in container.search.flowReplaceRules() {
                rules = list
            }
        }
    }

    private func toggle(_ rule: ReplaceRule, enabled: Bool) {
        var r = rule
        r.isEnabled = enabled
        try? container.search.saveReplaceRule(r)
    }

    /// 列表行标记：命中作用范围/排除范围或 JS 替换时给出提示标识。
    private func ruleMark(_ rule: ReplaceRule) -> String? {
        var marks: [String] = []
        let t = rule.replacement.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("@js:") || (t.hasPrefix("{{") && t.hasSuffix("}}")) {
            marks.append("JS")
        }
        if let scope = rule.scope, !scope.isEmpty {
            marks.append("\(String(localized: "范围")): \(scope)")
        }
        if let exclude = rule.excludeScope, !exclude.isEmpty {
            marks.append("\(String(localized: "排除")): \(exclude)")
        }
        return marks.isEmpty ? nil : marks.joined(separator: " · ")
    }
}

/// 替换规则编辑（等价 Android ReplaceEditActivity）
struct ReplaceRuleEditorView: View {
    let rule: ReplaceRule?
    let onSave: (ReplaceRule) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var pattern = ""
    @State private var replacement = ""
    @State private var isEnabled = true
    @State private var isRegex = true
    @State private var scopeTitle = false
    @State private var scopeContent = true
    @State private var scope = ""
    @State private var excludeScope = ""
    @State private var timeoutMs = 3000
    @State private var timeoutMsText = "3000"

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("规则名称", text: $name)
                    TextField("匹配模式", text: $pattern)
                        .textInputAutocapitalization(.never)
                    TextField("替换为", text: $replacement)
                        .textInputAutocapitalization(.never)
                }
                Section("选项") {
                    Toggle("启用", isOn: $isEnabled)
                    Toggle("正则表达式", isOn: $isRegex)
                    Toggle("作用于标题", isOn: $scopeTitle)
                    Toggle("作用于正文", isOn: $scopeContent)
                }
                Section {
                    TextField("作用范围", text: $scope, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("排除范围", text: $excludeScope, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("超时（毫秒）", text: $timeoutMsText)
                        .keyboardType(.numberPad)
                } header: {
                    Text("作用范围/排除范围")
                } footer: {
                    Text("按书名 / 书URL / 书源URL / 书源名限定（分号分隔，前缀匹配）。排除范围 优先于 作用范围。替换规则若为 JS 表达式（@js: 或 {{...}}），超过超时时间则跳过该规则。")
                }
            }
            .navigationTitle(rule == nil ? String(localized: "添加规则") : String(localized: "编辑规则"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.large])
        .onAppear {
            if let rule {
                name = rule.name
                pattern = rule.pattern
                replacement = rule.replacement
                isEnabled = rule.isEnabled
                isRegex = rule.isRegex
                scopeTitle = rule.scopeTitle
                scopeContent = rule.scopeContent
                scope = rule.scope ?? ""
                excludeScope = rule.excludeScope ?? ""
                timeoutMs = Int(rule.timeoutMillisecond)
                timeoutMsText = "\(rule.timeoutMillisecond)"
            }
        }
    }

    private func save() {
        var r = rule ?? ReplaceRule()
        r.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        r.pattern = pattern
        r.replacement = replacement
        r.isEnabled = isEnabled
        r.isRegex = isRegex
        r.scopeTitle = scopeTitle
        r.scopeContent = scopeContent
        r.scope = scope.trimmingCharacters(in: .whitespacesAndNewlines)
        r.excludeScope = excludeScope.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedTimeout = Int(timeoutMsText) ?? timeoutMs
        r.timeoutMillisecond = parsedTimeout > 0 ? Int64(parsedTimeout) : ContentProcessor.defaultTimeoutMs
        onSave(r)
        dismiss()
    }
}

// MARK: - 全部书签

/// 全部书签列表（等价 Android AllBookmarkActivity）
/// P0：点击书签跳转到对应书籍章节（书已删除则仅展示）；P2：导出 JSON/Markdown
struct BookmarksView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var bookmarks: [Bookmark] = []
    @State private var booksByUrl: [String: Book] = [:]
    @State private var booksByName: [String: Book] = [:]
    @State private var exportMessage: String?

    private var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }

    var body: some View {
        List {
            Section("书签（\(bookmarks.count)）") {
                ForEach(bookmarks, id: \.time) { bookmark in
                    if let book = targetBook(bookmark) {
                        NavigationLink {
                            ReaderDestinationView(book: book, initialChapterIndex: bookmark.chapterIndex)
                        } label: {
                            bookmarkRow(bookmark)
                        }
                    } else {
                        bookmarkRow(bookmark)
                    }
                }
                .onDelete { offsets in
                    for i in offsets {
                        try? container.bookmarks.deleteBookmark(time: bookmarks[i].time)
                    }
                }
            }
        }
        .listTransparentBackground()
        .navigationTitle("全部书签")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("导出 JSON") { export(.json) }
                    Button("导出 Markdown") { export(.markdown) }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("导出书签")
            }
        }
        .toast(exportMessage)
        .task {
            for await list in container.bookmarks.flowAllBookmarks() {
                bookmarks = list
                let all = (try? container.books.allBooks()) ?? []
                booksByUrl = Dictionary(uniqueKeysWithValues: all.map { ($0.bookUrl, $0) })
                booksByName = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })
            }
        }
    }

    private func export(_ format: Format) {
        guard !bookmarks.isEmpty else {
            exportMessage = String(localized: "没有可导出的书签")
            return
        }
        do {
            let url: URL
            switch format {
            case .json:
                url = documents.appendingPathComponent("bookmarks_\(Int(Date().timeIntervalSince1970)).json")
                try BookmarkExporter.json(bookmarks).write(to: url)
            case .markdown:
                url = documents.appendingPathComponent("bookmarks_\(Int(Date().timeIntervalSince1970)).md")
                try BookmarkExporter.markdown(bookmarks).write(to: url, atomically: true, encoding: .utf8)
            }
            exportMessage = String(localized: "已导出 \(bookmarks.count) 条书签到 Documents/\(url.lastPathComponent)")
        } catch {
            exportMessage = String(localized: "导出失败: \(error.localizedDescription)")
        }
    }

    private enum Format {
        case json, markdown
    }

    /// 定位书签所属书籍：优先 bookUrl，回退书名匹配
    private func targetBook(_ bookmark: Bookmark) -> Book? {
        if let url = bookmark.bookUrl, !url.isEmpty, let book = booksByUrl[url] {
            return book
        }
        return booksByName[bookmark.bookName]
    }

    private func bookmarkRow(_ bookmark: Bookmark) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(bookmark.bookName)
                .font(.body)
                .lineLimit(1)
            Text("\(bookmark.chapterName) · \(bookmark.content)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }
}

// MARK: - 阅读记录

/// 最近阅读记录（等价 Android ReadRecordActivity）
/// P0：点击记录跳转书籍（书架无此书时提示）
struct ReadRecordView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var records: [ReadRecord] = []
    @State private var booksByName: [String: Book] = [:]
    @State private var missingBook: String?

    var body: some View {
        List {
            Section("阅读记录（\(records.count)）") {
                ForEach(records, id: \.bookName) { record in
                    if let book = booksByName[record.bookName] {
                        NavigationLink {
                            ReaderDestinationView(book: book)
                        } label: {
                            recordRow(record)
                        }
                    } else {
                        Button {
                            missingBook = record.bookName
                        } label: {
                            recordRow(record)
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
        }
        .listTransparentBackground()
        .navigationTitle("阅读记录")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            for await list in container.system.flowReadRecords() {
                records = list
            }
        }
        .task {
            // 记录表只有书名；按名建立书架索引用于跳转
            let all = (try? container.books.allBooks()) ?? []
            booksByName = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })
        }
        .alert("书籍不在书架", isPresented: Binding(
            get: { missingBook != nil },
            set: { if !$0 { missingBook = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text("《\(missingBook ?? "")》已不在书架，无法打开。")
        }
    }

    private func recordRow(_ record: ReadRecord) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(record.bookName).font(.body).lineLimit(1)
            Text("累计 \(secondsText(record.readTime)) · 最近 \(timeText(record.lastRead))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func secondsText(_ s: Int64) -> String {
        let minutes = Int(s) / 60
        if minutes < 60 { return String(format: NSLocalizedString("%lld 分钟", comment: ""), minutes) }
        return String(format: NSLocalizedString("%lld 小时 %lld 分钟", comment: ""), minutes / 60, minutes % 60)
    }

    private func timeText(_ millis: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000)
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - 缓存管理

/// 缓存与 Cookie 管理（等价 Android CacheActivity）+ 导出书籍（P2）
struct CacheSettingsView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var message: String?
    @State private var cookies: [(url: String, cookie: String)] = []
    @State private var showCookies = false
    @State private var showRangeExport = false
    @AppStorage("book_export_file_name") private var exportFileNameJS = ""

    private var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }

    var body: some View {
        List {
            Section("章节缓存") {
                Button("清除过期缓存") {
                    let count = (try? container.cache.cleanupExpired()) ?? 0
                    message = String(localized: "已清除 \(count) 条过期缓存")
                }
                Button("查看 Cookie") { showCookies.toggle() }
            }
            Section {
                Menu("导出全部书籍") {
                    Menu("导出为 TXT") {
                        Button("到本机") { exportAll(.txt) }
                        Button("到 WebDAV") { exportToWebDav(.txt) }
                    }
                    Menu("导出为 EPUB") {
                        Button("到本机") { exportAll(.epub) }
                        Button("到 WebDAV") { exportToWebDav(.epub) }
                    }
                }
                Button("导出单本（自定义章节范围）") { showRangeExport = true }
                TextField("导出文件名 JS（留空用默认：书名）", text: $exportFileNameJS, axis: .vertical)
                    .autocorrectionDisabled()
            } header: {
                Text("导出")
            } footer: {
                Text("遍历书架书籍，取本地/已缓存正文按所选格式写入本机或上传 WebDAV；或单本导出指定章节范围。")
            }
            if showCookies {
                Section("Cookie（\(cookies.count)）") {
                    ForEach(cookies, id: \.url) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.url).font(.caption).lineLimit(1)
                            Text(item.cookie).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .swipeActions {
                            Button("删除", role: .destructive) {
                                try? container.cache.deleteCookie(url: item.url)
                                loadCookies()
                            }
                        }
                    }
                }
            }
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .listTransparentBackground()
        .navigationTitle("缓存管理")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: loadCookies)
        .sheet(isPresented: $showRangeExport) {
            BookRangeExportView()
        }
    }

    private func loadCookies() {
        cookies = (try? container.cache.allCookies()) ?? []
    }

    /// 生成全部书籍的导出文件（文件名 + 数据），无可用内容跳过。
    private func generateExports(_ format: ExportFormat) -> [(name: String, data: Data)] {
        let books = (try? container.books.allBooks()) ?? []
        var result: [(String, Data)] = []
        for book in books {
            let chapters = (try? container.books.chapters(bookUrl: book.bookUrl)) ?? []
            let rules = (try? container.search.enabledReplaceRules()) ?? []
            let contentProvider: (Chapter) -> String? = { chapter in
                container.contentStore.load(bookUrl: book.bookUrl, chapterUrl: chapter.url)
            }
            switch format {
            case .txt:
                let text = BookExporter.exportTxt(
                    book: book, chapters: chapters, contentProvider: contentProvider,
                    replaceRules: rules, useReplaceRule: book.useReplaceRule)
                guard !text.isEmpty else { continue }
                let fileName = ExportFileName.apply(js: exportFileNameJS, name: book.name, author: book.author, suffix: "txt")
                result.append((fileName, Data(text.utf8)))
            case .epub:
                guard let data = try? BookExporter.exportEpub(
                    book: book, chapters: chapters, contentProvider: contentProvider,
                    replaceRules: rules, useReplaceRule: book.useReplaceRule),
                    !data.isEmpty else { continue }
                let fileName = ExportFileName.apply(js: exportFileNameJS, name: book.name, author: book.author, suffix: "epub")
                result.append((fileName, data))
            }
        }
        return result
    }

    /// 导出全部书籍到本机 Documents
    private func exportAll(_ format: ExportFormat) {
        let files = generateExports(format)
        guard !files.isEmpty else {
            message = String(localized: "书架为空或无可用内容")
            return
        }
        do {
            for (name, data) in files {
                try data.write(to: documents.appendingPathComponent(name), options: .atomic)
            }
            message = String(localized: "已导出 \(files.count) 个文件到 Documents")
        } catch {
            message = String(localized: "导出失败: \(error.localizedDescription)")
        }
    }

    /// 导出全部书籍并上传到 WebDAV `/legado-export/`
    private func exportToWebDav(_ format: ExportFormat) {
        let base = UserDefaults.standard.string(forKey: "webdav_url") ?? ""
        guard !base.isEmpty else {
            message = String(localized: "请先在「WebDAV 同步」配置地址")
            return
        }
        let files = generateExports(format)
        guard !files.isEmpty else {
            message = String(localized: "书架为空或无可用内容")
            return
        }
        let user = UserDefaults.standard.string(forKey: "webdav_user") ?? ""
        let pass = UserDefaults.standard.string(forKey: "webdav_pass") ?? ""
        // 导出同走备份通道：标准 TLS，默认拒绝明文 HTTP（见 WebDavClient）
        let client = WebDavClient(
            config: WebDavConfig(
                baseURL: base, username: user, password: pass,
                allowInsecureHTTP: UserDefaults.standard.bool(forKey: "webdav_allow_insecure")))
        Task {
            do {
                try await client.mkdir("/legado-export/")
                for (name, data) in files {
                    try await client.put("/legado-export/\(name)", data: data)
                }
                message = String(localized: "已上传 \(files.count) 个文件到 WebDAV /legado-export/")
            } catch {
                message = String(localized: "上传失败: \(error.localizedDescription)")
            }
        }
    }

    private enum ExportFormat {
        case txt, epub
    }
}

/// 导出单本（自定义章节范围）：选书 → 起止章节 → TXT/EPUB → 写 Documents。
struct BookRangeExportView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.dismiss) private var dismiss
    @State private var books: [Book] = []
    @State private var selectedBookUrl = ""
    @State private var chapters: [Chapter] = []
    @State private var startIndex = 0
    @State private var endIndex = 0
    @State private var format = 0 // 0 TXT / 1 EPUB
    @State private var message: String?
    @State private var loaded = false
    @AppStorage("book_export_file_name") private var exportFileNameJS = ""

    private var selectedBook: Book? {
        books.first { $0.bookUrl == selectedBookUrl }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("书籍") {
                    Picker("选择书籍", selection: $selectedBookUrl) {
                        ForEach(books, id: \.bookUrl) { b in
                            Text(b.name).tag(b.bookUrl)
                        }
                    }
                    .onChange(of: selectedBookUrl) { url in
                        reloadChapters(for: url)
                    }
                }
                Section("章节范围") {
                    Picker("起始", selection: $startIndex) {
                        ForEach(0..<max(chapters.count, 1), id: \.self) { i in
                            Text(chapterLabel(i)).tag(i)
                        }
                    }
                    Picker("结束", selection: $endIndex) {
                        ForEach(0..<max(chapters.count, 1), id: \.self) { i in
                            Text(chapterLabel(i)).tag(i)
                        }
                    }
                }
                Section("格式") {
                    Picker("格式", selection: $format) {
                        Text("TXT").tag(0)
                        Text("EPUB").tag(1)
                    }
                    .pickerStyle(.segmented)
                }
                if let message {
                    Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("导出章节范围")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导出") { export() }
                        .disabled(chapters.isEmpty || startIndex > endIndex || selectedBook == nil)
                    .accessibilityLabel("导出")
                }
            }
        }
        .presentationDetents([.large])
        .onAppear {
            guard !loaded else { return }
            loaded = true
            books = (try? container.books.allBooks()) ?? []
            if let first = books.first {
                selectedBookUrl = first.bookUrl
                reloadChapters(for: first.bookUrl)
            }
        }
    }

    private func reloadChapters(for bookUrl: String) {
        chapters = (try? container.books.chapters(bookUrl: bookUrl)) ?? []
        startIndex = 0
        endIndex = max(chapters.count - 1, 0)
    }

    private func chapterLabel(_ i: Int) -> String {
        guard i < chapters.count else { return String(format: NSLocalizedString("第%lld章", comment: ""), i + 1) }
        let title = chapters[i].title
        return title.isEmpty ? String(format: NSLocalizedString("第%lld章", comment: ""), i + 1) : String(format: NSLocalizedString("第%lld章 %@", comment: ""), i + 1, title)
    }

    private func export() {
        guard let book = selectedBook, startIndex <= endIndex, !chapters.isEmpty else { return }
        let lo = min(startIndex, chapters.count - 1)
        let hi = min(endIndex, chapters.count - 1)
        guard lo <= hi else { return }
        let range = Array(chapters[lo...hi])
        let rules = (try? container.search.enabledReplaceRules()) ?? []
        let stem = ExportFileName.apply(js: exportFileNameJS, name: book.name, author: book.author, suffix: "")
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let contentProvider: (Chapter) -> String? = { chapter in
            container.contentStore.load(bookUrl: book.bookUrl, chapterUrl: chapter.url)
        }
        do {
            if format == 0 {
                let text = BookExporter.exportTxt(
                    book: book, chapters: range, contentProvider: contentProvider,
                    replaceRules: rules, useReplaceRule: book.useReplaceRule)
                guard !text.isEmpty else { message = String(localized: "所选章节无可用内容"); return }
                let url = docs.appendingPathComponent("\(stem)-第\(lo + 1)-\(hi + 1)章.txt")
                try text.write(to: url, atomically: true, encoding: .utf8)
            } else {
                let data = try BookExporter.exportEpub(
                    book: book, chapters: range, contentProvider: contentProvider,
                    replaceRules: rules, useReplaceRule: book.useReplaceRule)
                guard !data.isEmpty else { message = String(localized: "所选章节无可用内容"); return }
                let url = docs.appendingPathComponent("\(stem)-第\(lo + 1)-\(hi + 1)章.epub")
                try data.write(to: url)
            }
            message = String(localized: "已导出 \(range.count) 章到 Documents")
        } catch {
            message = String(localized: "导出失败: \(error.localizedDescription)")
        }
    }
}
