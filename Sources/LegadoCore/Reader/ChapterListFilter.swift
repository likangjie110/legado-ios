import Foundation

/// 目录列表过滤/排序（纯函数，可单测）。
public enum ChapterListFilter {
    /// 按标题关键字过滤，保留原始下标（用于跳转章节索引）。
    public static func filter(
        _ chapters: [Chapter],
        keyword: String
    ) -> [(index: Int, chapter: Chapter)] {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let enumerated = Array(chapters.enumerated())
        guard !key.isEmpty else {
            return enumerated.map { (index: $0.offset, chapter: $0.element) }
        }
        return enumerated.compactMap { pair in
            pair.element.title.localizedCaseInsensitiveContains(key)
                ? (index: pair.offset, chapter: pair.element)
                : nil
        }
    }

    /// 反转目录顺序（仍保留原始下标）。
    public static func reversed(
        _ items: [(index: Int, chapter: Chapter)]
    ) -> [(index: Int, chapter: Chapter)] {
        items.reversed()
    }

    /// 书签按关键字过滤（章节名/摘要/正文片段）。
    public static func filterBookmarks(
        _ bookmarks: [Bookmark],
        keyword: String
    ) -> [Bookmark] {
        let key = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return bookmarks }
        return bookmarks.filter {
            $0.chapterName.localizedCaseInsensitiveContains(key)
                || $0.content.localizedCaseInsensitiveContains(key)
                || $0.bookText.localizedCaseInsensitiveContains(key)
        }
    }
}
