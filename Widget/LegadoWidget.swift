import WidgetKit
import SwiftUI

/// 书架 Widget（v1：打开 App 的入口；App Group 共享数据库后展示最近阅读）
struct BookshelfEntry: TimelineEntry {
    let date: Date
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> BookshelfEntry { BookshelfEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (BookshelfEntry) -> Void) {
        completion(BookshelfEntry(date: Date()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BookshelfEntry>) -> Void) {
        completion(Timeline(entries: [BookshelfEntry(date: Date())], policy: .never))
    }
}

struct LegadoWidgetEntryView: View {
    var entry: BookshelfEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        Link(destination: URL(string: "legado://bookshelf")!) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "books.vertical.fill")
                        .font(.title2)
                    Text("书架")
                        .font(.headline)
                }
                Text("打开 Legado 继续阅读")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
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
        .description("打开 Legado 继续阅读")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct LegadoWidgetBundle: WidgetBundle {
    var body: some Widget {
        LegadoWidget()
    }
}
