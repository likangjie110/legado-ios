import Foundation

/// 预下载章数策略（纯逻辑）：阅读时向前预取多少章。
public enum PreDownloadPolicy {
    public static let defaultCount = 1
    public static let maxCount = 10

    /// 夹紧数量（0..10；0 = 关闭预取）。
    public static func clampCount(_ count: Int) -> Int {
        min(max(count, 0), maxCount)
    }

    /// 当前章之后要预下载的章节索引（最多 `count` 章，越界忽略）。
    public static func nextIndices(currentIndex: Int, chapterCount: Int, count: Int) -> [Int] {
        let c = clampCount(count)
        guard c > 0, chapterCount > 0 else { return [] }
        let start = currentIndex + 1
        let end = min(currentIndex + c, chapterCount - 1)
        guard start <= end else { return [] }
        return Array(start...end)
    }
}
