import WidgetKit
import SwiftUI
import UIKit
import LegadoCore

/// 最近阅读条目（数据来自 App Group 共享数据库，经 Core `AppGroup.recentReading`）
struct BookshelfEntry: TimelineEntry {
    let date: Date
    let reading: RecentReading
    /// 最近阅读书籍的封面（加载失败/无图时为 nil，视图不显示，布局不塌陷）
    let coverImage: UIImage?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> BookshelfEntry {
        BookshelfEntry(date: Date(), reading: RecentReading(bookName: nil, chapterTitle: nil,
                                                            progressText: nil, bookUrl: nil),
                       coverImage: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (BookshelfEntry) -> Void) {
        Task { completion(await Self.loadWithCover()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BookshelfEntry>) -> Void) {
        Task {
            let entry = await Self.loadWithCover()
            completion(Timeline(entries: [entry], policy: .atEnd))
        }
    }

    /// 同步读取最近阅读 + 该书封面 URL（不发起网络请求；无封面/封面为空返回 nil）。
    private static func load() -> (reading: RecentReading, coverURL: String?) {
        let reading = AppGroup.recentReading()
        let coverURL = AppGroup.coverURL(forBook: reading.bookUrl)
        return (reading, coverURL)
    }

    /// 取最近阅读并异步加载封面图（失败/无 URL 时 coverImage 为 nil）。
    private static func loadWithCover() async -> BookshelfEntry {
        let (reading, coverURL) = load()
        var image: UIImage?
        if let coverURL, !coverURL.isEmpty, let url = URL(string: coverURL) {
            image = await loadImage(from: url)
        }
        return BookshelfEntry(date: Date(), reading: reading, coverImage: image)
    }

    /// URLSession 异步拉取封面 → UIImage；带轻量内存缓存避免 timeline 重建重复下载。
    private static func loadImage(from url: URL) async -> UIImage? {
        if let cached = imageCache[url.absoluteString] { return cached }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let image = UIImage(data: data) else {
            return nil
        }
        imageCache[url.absoluteString] = image
        return image
    }

    private static var imageCache: [String: UIImage] = [:]
}

struct LegadoWidgetEntryView: View {
    var entry: BookshelfEntry
    @Environment(\.widgetFamily) var family

    private var destination: URL {
        if let bookUrl = entry.reading.bookUrl,
           let encoded = bookUrl.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let url = URL(string: "legado://read?url=\(encoded)") {
            return url
        }
        return URL(string: "legado://bookshelf")!
    }

    var body: some View {
        Link(destination: destination) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "books.vertical.fill")
                            .font(.caption)
                        Text("最近阅读")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if let bookName = entry.reading.bookName, !bookName.isEmpty {
                        Text(bookName)
                            .font(.headline)
                            .lineLimit(2)
                        if let chapter = entry.reading.chapterTitle, !chapter.isEmpty {
                            Text(chapter)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let progress = entry.reading.progressText {
                            Text(progress)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    } else {
                        Text("打开 Legado 继续阅读")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)

                if let coverImage = entry.coverImage {
                    Image(uiImage: coverImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 52, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding()
        }
    }
}

struct LegadoWidget: Widget {
    let kind = "LegadoWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            LegadoWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("书架")
        .description("显示最近阅读，点击直接打开")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct LegadoWidgetBundle: WidgetBundle {
    var body: some Widget {
        LegadoWidget()
    }
}
