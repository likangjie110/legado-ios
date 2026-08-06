import SwiftUI
import UniformTypeIdentifiers
import LegadoCore

/// 书架（P0 占位 → P3 收尾接真实数据）：flowBooks 响应式列表 + 本地书籍导入 + 进入阅读器
struct BookshelfView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var books: [Book] = []
    @State private var showImporter = false
    @State private var path: [Book] = []
    @State private var importError: String?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if books.isEmpty {
                    Section {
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
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    }
                }
                ForEach(books, id: \.bookUrl) { book in
                    NavigationLink(value: book) {
                        BookRowView(book: book)
                    }
                }
            }
            .navigationTitle("书架")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showImporter = true
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .accessibilityLabel("导入本地书籍")
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: Self.importTypes,
                allowsMultipleSelection: true
            ) { result in
                importFiles(result)
            }
            .navigationDestination(for: Book.self) { book in
                ReaderContainerView(book: book)
            }
            .task {
                // 响应式书架数据（等价 Android Flow）
                for await list in container.books.flowBooks() {
                    books = list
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
        }
    }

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

/// 书架行
private struct BookRowView: View {
    let book: Book

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.accentColor.opacity(0.15))
                .frame(width: 36, height: 48)
                .overlay(
                    Text(String(book.name.prefix(1)))
                        .font(.headline)
                        .foregroundStyle(Color.accentColor)
                )
            VStack(alignment: .leading, spacing: 3) {
                Text(book.name.isEmpty ? "未命名" : book.name)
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
}
