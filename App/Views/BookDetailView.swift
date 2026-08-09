import SwiftUI
import LegadoCore

/// 书籍详情页（等价 Android BookInfoActivity）：简介 + 加入书架 + 开始阅读
struct BookDetailView: View {
    @EnvironmentObject private var container: AppContainer
    let item: SearchBook
    @State private var added = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    AsyncImage(url: item.coverUrl.flatMap { URL(string: $0) }) { phase in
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

                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.name)
                            .font(.title3)
                            .bold()
                            .lineLimit(2)
                        if !item.author.isEmpty {
                            Text(item.author).font(.subheadline).foregroundStyle(.secondary)
                        }
                        if let kind = item.kind, !kind.isEmpty {
                            Text(kind).font(.caption).foregroundStyle(.secondary)
                        }
                        if let latest = item.latestChapterTitle, !latest.isEmpty {
                            Text("最新章节：\(latest)")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        HStack(spacing: 12) {
                            Button {
                                addToShelf()
                            } label: {
                                Label(added ? "已在书架" : "加入书架", systemImage: added ? "checkmark" : "plus")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(added)
                            // 显式 destination：不依赖 navigationDestination 注册，杜绝"点击无反应"
                            NavigationLink {
                                ReaderDestinationView(book: makeBook())
                            } label: {
                                Text("开始阅读")
                            }
                            .buttonStyle(.bordered)
                        }
                        .font(.subheadline)
                    }
                }
                .padding(.horizontal)

                if let intro = item.intro, !intro.isEmpty {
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
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// SearchBook → Book（加入书架 / 阅读共用）
    private func makeBook() -> Book {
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
        return book
    }

    private func addToShelf() {
        try? container.books.saveBook(makeBook())
        added = true
        Haptics.success()
    }
}
