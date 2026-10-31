import Foundation

/// RSS 文章列表布局（对齐 Android `articleStyle` 的 0/1/2/3/4 五种样式）。
///
/// 纯映射，不碰 UI：样式值 → 布局 / 列数，越界值一律回退到列表（样式 0）。
public enum RssArticleLayout: Int64, CaseIterable {
    /// 0：列表（单列，标题 + 日期）
    case list = 0
    /// 1：单列大图卡片（封面 + 标题 + 摘要）
    case singleLargeCard = 1
    /// 2：双列网格
    case doubleColumn = 2
    /// 3：自适应瀑布流（按宽度分列，卡片高度随内容不等）
    case waterfall = 3
    /// 4：三列网格
    case tripleColumn = 4

    /// 样式值 → 布局；未知值（含负数、超大值）安全回退到 `.list`。
    public init(styleValue: Int64) {
        self = RssArticleLayout(rawValue: styleValue) ?? .list
    }

    /// 写回 `RssSource.articleStyle` 用的样式值。
    public var styleValue: Int64 { rawValue }

    /// 固定列数：列表与瀑布流由宽度决定（见 `waterfallColumns(forWidth:)`），返回 `nil`。
    public var fixedColumnCount: Int? {
        switch self {
        case .list, .waterfall:
            return nil
        case .singleLargeCard:
            return 1
        case .doubleColumn:
            return 2
        case .tripleColumn:
            return 3
        }
    }

    /// 瀑布流列数：按可用宽度（pt）自适应，1…4 列。
    public static func waterfallColumns(forWidth width: Double) -> Int {
        if width < 340 { return 1 }
        if width < 600 { return 2 }
        if width < 900 { return 3 }
        return 4
    }

    /// 瀑布流列分配：按权重（预估卡片高度）把条目依次放进当前最矮的一列，返回每列的条目下标。
    public static func distribute(weights: [Int], columnCount: Int) -> [[Int]] {
        guard columnCount > 0 else { return [] }
        var columns = Array(repeating: [Int](), count: columnCount)
        var heights = Array(repeating: 0, count: columnCount)
        for (index, weight) in weights.enumerated() {
            let shortest = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            columns[shortest].append(index)
            heights[shortest] += max(weight, 0)
        }
        return columns
    }
}
