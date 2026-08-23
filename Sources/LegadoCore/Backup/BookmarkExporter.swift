import Foundation

/// 书签导出（移植 Android AllBookmarkActivity 的「导出书签」JSON 与 Markdown 分支）。
public enum BookmarkExporter {

    /// JSON 导出（Codable 数组，可被 `JSONDecoder` 还原）。
    public static func json(_ bookmarks: [Bookmark]) -> Data {
        (try? JSONEncoder().encode(bookmarks)) ?? Data("[]".utf8)
    }

    /// Markdown 导出：按书名分组，每章一行（章节名 + 摘录）。
    public static func markdown(_ bookmarks: [Bookmark]) -> String {
        let grouped = Dictionary(grouping: bookmarks) { $0.bookName }
        var lines: [String] = []
        for (name, items) in grouped.sorted(by: { $0.key < $1.key }) {
            lines.append("## \(name.isEmpty ? "未命名" : name)")
            for b in items.sorted(by: { ($0.chapterIndex, $0.time) < ($1.chapterIndex, $1.time) }) {
                let chapter = b.chapterName.isEmpty ? "第\(b.chapterIndex + 1)章" : b.chapterName
                let content = b.content.isEmpty ? "" : "：\(b.content)"
                lines.append("- \(chapter)\(content)")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
