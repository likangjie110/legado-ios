import SwiftUI
import LegadoCore

// MARK: - 书籍信息编辑（等价 Android BookInfoEditActivity）

/// 书籍元数据编辑：书名/作者/简介/标签
struct BookEditView: View {
    let book: Book
    let onSave: (Book) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var author = ""
    @State private var kind = ""
    @State private var intro = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("信息") {
                    TextField("书名", text: $name)
                    TextField("作者", text: $author)
                    TextField("类型", text: $kind)
                }
                Section("简介") {
                    TextEditor(text: $intro)
                        .frame(minHeight: 120)
                }
            }
            .navigationTitle("编辑书籍")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.large])
        .onAppear {
            name = book.name
            author = book.author
            kind = book.kind ?? ""
            intro = book.intro ?? ""
        }
    }

    private func save() {
        var b = book
        b.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        b.author = author.trimmingCharacters(in: .whitespacesAndNewlines)
        b.kind = kind.isEmpty ? nil : kind
        b.intro = intro.isEmpty ? nil : intro
        onSave(b)
        dismiss()
    }
}

// MARK: - 书架管理（等价 Android BookshelfManageActivity：多选删除）

/// 书架管理：编辑模式多选删除
struct BookshelfManageView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var books: [Book] = []
    @State private var selection = Set<String>()
    @State private var editing = false
    @State private var showDeleteConfirm = false

    var body: some View {
        List(selection: $selection) {
            Section("书籍（\(books.count)）") {
                ForEach(books, id: \.bookUrl) { book in
                    HStack {
                        Text(book.name).lineLimit(1)
                        Spacer()
                        if let chapter = book.durChapterTitle, !chapter.isEmpty {
                            Text(chapter).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }
        }
        .navigationTitle("书架管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(editing ? "完成" : "选择") {
                    editing.toggle()
                    selection = []
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if editing {
                    Button("删除所选（\(selection.count)）", role: .destructive) {
                        showDeleteConfirm = true
                    }
                    .disabled(selection.isEmpty)
                }
            }
        }
        .confirmationDialog(
            "删除所选 \(selection.count) 本书？",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                for url in selection {
                    container.deleteBookCascading(url)
                }
                selection = []
                editing = false
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将从书架移除，并清理所选书籍的章节缓存与书签。")
        }
        .environment(\.editMode, editing ? .constant(.active) : .constant(.inactive))
        .task {
            for await list in container.books.flowBooks() {
                books = list
            }
        }
    }
}

// MARK: - 远程导入书籍（等价 Android RemoteBookActivity）

/// 远程导入：输入 URL 拉取 TXT/EPUB 入库
struct RemoteImportView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var url = ""
    @State private var importing = false
    @State private var message: String?

    var body: some View {
        Form {
            Section("远程地址") {
                TextField("https://…/book.txt 或 .epub", text: $url)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
            }
            Section {
                Button {
                    importBook()
                } label: {
                    HStack {
                        Text("导入书籍")
                        if importing { Spacer(); ProgressView() }
                    }
                }
                .disabled(importing || !BookSourceImporter.isImportURL(url))
            }
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("远程导入")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func importBook() {
        let urlText = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard BookSourceImporter.isImportURL(urlText) else { return }
        importing = true
        message = nil
        Task {
            do {
                let rules = (try? container.system.allTxtTocRules()) ?? []
                let imported = try await RemoteBookImporter.fetchAndImport(
                    url: urlText, client: container.httpClient, tocRules: rules)
                try? container.books.saveBook(imported.book)
                try? container.books.saveChapters(imported.chapters)
                for (i, chapter) in imported.chapters.enumerated() {
                    try? container.contentStore.save(
                        bookUrl: imported.book.bookUrl, chapterUrl: chapter.url,
                        content: i < imported.contents.count ? imported.contents[i] : "")
                }
                message = "已导入《\(imported.book.name)》\(imported.chapters.count) 章"
            } catch {
                message = "导入失败: \(error.localizedDescription)"
            }
            importing = false
        }
    }
}
