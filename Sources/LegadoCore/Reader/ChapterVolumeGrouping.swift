import Foundation

/// 目录条目（保留原始章节下标，跳转不依赖过滤后的位置）。
public struct ChapterListEntry: Equatable, Identifiable {
    public var index: Int
    public var chapter: Chapter

    public var id: Int { index }

    public init(index: Int, chapter: Chapter) {
        self.index = index
        self.chapter = chapter
    }
}

/// 一卷目录（`title == nil` 表示卷前/无卷章节）。
public struct ChapterVolumeGroup: Equatable, Identifiable {
    public var id: String
    public var title: String?
    public var entries: [ChapterListEntry]

    public init(id: String, title: String?, entries: [ChapterListEntry]) {
        self.id = id
        self.title = title
        self.entries = entries
    }
}

/// 目录按卷分组（对齐 Android 目录里的卷标题分隔）。
///
/// 规则：`isVolume` 章节作为其后章节的卷标题，自身不进入条目列表；
/// 卷标题之前的章节归入 `title == nil` 的前置组；没有任何卷时只返回一个无标题组，
/// 调用方据此决定是否渲染分组标题。空输入返回空数组。
public enum ChapterVolumeGrouping {
    public static func groups(from entries: [ChapterListEntry]) -> [ChapterVolumeGroup] {
        guard !entries.isEmpty else { return [] }
        var result: [ChapterVolumeGroup] = []
        var currentTitle: String?
        var currentEntries: [ChapterListEntry] = []
        var currentID = "volume-0"

        func flush() {
            guard !currentEntries.isEmpty || currentTitle != nil else { return }
            result.append(
                ChapterVolumeGroup(id: currentID, title: currentTitle, entries: currentEntries))
            currentEntries = []
        }

        for entry in entries {
            if entry.chapter.isVolume {
                flush()
                currentTitle = entry.chapter.title
                currentID = "volume-\(entry.index)"
            } else {
                currentEntries.append(entry)
            }
        }
        flush()
        return result
    }
}

/// 目录字数文案（纯函数，便于快照/单测）。
public enum ChapterWordCountText {
    /// 优先使用章节自带 `wordCount`；缺失时用 UTF-16 偏移差近似本地 TXT 章节字数。
    /// 两者都不可用时返回 nil（调用方不显示）。
    public static func display(_ chapter: Chapter) -> String? {
        if let count = parse(wordCount: chapter.wordCount), count > 0 {
            return format(count, approximate: false)
        }
        if let start = chapter.start, let end = chapter.end, end > start {
            return format(Int(end - start), approximate: true)
        }
        return nil
    }

    /// 解析 `wordCount`：支持纯数字与「1.2万 / 3千 / 12,345」。非法返回 nil。
    public static func parse(wordCount: String?) -> Int? {
        guard let raw = wordCount?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let cleaned = raw.replacingOccurrences(of: ",", with: "")
        if let value = Int(cleaned) { return value }
        if cleaned.hasSuffix("万") {
            let number = Double(cleaned.dropLast())
            return number.map { Int($0 * 10_000) }
        }
        if cleaned.hasSuffix("千") {
            let number = Double(cleaned.dropLast())
            return number.map { Int($0 * 1_000) }
        }
        return nil
    }

    /// 格式化字数：≥1 万显示「x.x 万字」，否则「N 字」；近似值加「约」前缀。
    public static func format(_ count: Int, approximate: Bool) -> String {
        let body: String
        if count >= 10_000 {
            let value = Double(count) / 10_000
            body = String(format: "%.1f 万字", value)
        } else {
            body = "\(count) 字"
        }
        return approximate ? "约 \(body)" : body
    }
}
