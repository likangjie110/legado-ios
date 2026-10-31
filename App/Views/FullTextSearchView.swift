import LegadoCore
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - 全文搜索（等价 Android SearchContentActivity）

/// 全文搜索：检索书架书籍的缓存/本地章节内容
struct FullTextSearchView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var keyword = ""
    @State private var results: [FullTextHit] = []
    @State private var searching = false
    @State private var done = false
    // P1-12：进度与取消
    @State private var totalBooks = 0
    @State private var scannedBooks = 0
    @State private var cancelRequested = false

    /// 全文命中项
    struct FullTextHit: Identifiable {
        let id: String
        let bookUrl: String
        let bookName: String
        let chapterTitle: String
        let snippet: String
        var chapterIndex: Int64
    }

    var body: some View {
        List {
            if searching {
                Section {
                    VStack(spacing: 8) {
                        ProgressView("搜索中…")
                        Text("已扫描 \(scannedBooks)/\(totalBooks) 本")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("取消") { cancelRequested = true }
                            .font(.footnote)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
            } else if done {
                Section("结果（\(results.count)）") {
                    ForEach(results) { hit in
                        if let book = (try? container.books.getBook(hit.bookUrl)) {
                            NavigationLink {
                                ReaderDestinationView(book: book, initialChapterIndex: hit.chapterIndex)
                            } label: {
                                hitRow(hit)
                            }
                        } else {
                            hitRow(hit)
                        }
                    }
                }
                if results.isEmpty {
                    Section { Text("无匹配内容").font(.footnote).foregroundStyle(.secondary) }
                }
            }
        }
        .listTransparentBackground()
        .navigationTitle("全文搜索")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $keyword, prompt: "搜索书架书籍内容")
        .onSubmit(of: .search) { runSearch() }
    }

    private func runSearch() {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        searching = true
        done = false
        totalBooks = 0
        scannedBooks = 0
        cancelRequested = false
        Task.detached { [weak container] in
            guard let container else { return }
            var hits: [FullTextHit] = []
            let books = (try? container.books.allBooks()) ?? []
            let total = books.count
            await MainActor.run { totalBooks = total }
            for book in books {
                // P1-12：取消检查（任务内轮询标志）
                let shouldCancel = await MainActor.run { cancelRequested }
                if shouldCancel { break }
                let chapters = (try? container.books.chapters(bookUrl: book.bookUrl)) ?? []
                for chapter in chapters {
                    guard let content = container.contentStore.load(bookUrl: book.bookUrl, chapterUrl: chapter.url) else { continue }
                    // 有边界的前后截取（命中靠近章末也不会越界）；无命中返回 nil
                    guard let snippet = FullTextSearchSnippet.make(content: content, keyword: key) else { continue }
                    hits.append(
                        FullTextHit(
                            id: "\(book.bookUrl)#\(chapter.url)",
                            bookUrl: book.bookUrl,
                            bookName: book.name,
                            chapterTitle: chapter.title,
                            snippet: snippet,
                            chapterIndex: chapter.index
                        ))
                    if hits.count >= 200 { break }
                }
                if hits.count >= 200 { break }
                await MainActor.run { scannedBooks += 1 }
            }
            await MainActor.run {
                results = hits
                searching = false
                done = true
            }
        }
    }

    private func hitRow(_ hit: FullTextHit) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(hit.bookName).font(.body).lineLimit(1)
            Text(hit.chapterTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(hit.snippet).font(.caption).foregroundStyle(.tertiary).lineLimit(2)
        }
    }
}
