import Testing
@testable import LegadoCore

/// RSS 文章布局映射（RssArticleLayout）
@Suite("RssArticleLayout")
struct RssArticleLayoutTests {

    @Test("五种样式值映射到布局")
    func styleMapping() {
        #expect(RssArticleLayout(styleValue: 0) == .list)
        #expect(RssArticleLayout(styleValue: 1) == .singleLargeCard)
        #expect(RssArticleLayout(styleValue: 2) == .doubleColumn)
        #expect(RssArticleLayout(styleValue: 3) == .waterfall)
        #expect(RssArticleLayout(styleValue: 4) == .tripleColumn)
    }

    @Test("越界样式值安全回退到列表")
    func outOfRangeFallsBackToList() {
        for value in [Int64(5), 6, 99, -1, Int64.min, Int64.max] {
            #expect(RssArticleLayout(styleValue: value) == .list)
        }
    }

    @Test("样式值写回后仍可还原布局")
    func styleValueRoundTrip() {
        for layout in RssArticleLayout.allCases {
            #expect(RssArticleLayout(styleValue: layout.styleValue) == layout)
        }
    }

    @Test("固定列数")
    func fixedColumnCount() {
        #expect(RssArticleLayout.list.fixedColumnCount == nil)
        #expect(RssArticleLayout.singleLargeCard.fixedColumnCount == 1)
        #expect(RssArticleLayout.doubleColumn.fixedColumnCount == 2)
        #expect(RssArticleLayout.waterfall.fixedColumnCount == nil)
        #expect(RssArticleLayout.tripleColumn.fixedColumnCount == 3)
    }

    @Test("瀑布流按宽度自适应列数")
    func waterfallColumnsFollowWidth() {
        #expect(RssArticleLayout.waterfallColumns(forWidth: 320) == 1)
        #expect(RssArticleLayout.waterfallColumns(forWidth: 339) == 1)
        #expect(RssArticleLayout.waterfallColumns(forWidth: 340) == 2)
        #expect(RssArticleLayout.waterfallColumns(forWidth: 599) == 2)
        #expect(RssArticleLayout.waterfallColumns(forWidth: 600) == 3)
        #expect(RssArticleLayout.waterfallColumns(forWidth: 899) == 3)
        #expect(RssArticleLayout.waterfallColumns(forWidth: 900) == 4)
        #expect(RssArticleLayout.waterfallColumns(forWidth: 1366) == 4)
    }

    @Test("瀑布流把条目分到当前最矮的列")
    func distributeFillsShortestColumn() {
        #expect(RssArticleLayout.distribute(weights: [10, 10, 10, 10], columnCount: 2) == [[0, 2], [1, 3]])
        // 首条很重，后续条目都落到另一列
        #expect(RssArticleLayout.distribute(weights: [100, 10, 10, 10], columnCount: 2) == [[0], [1, 2, 3]])
    }

    @Test("瀑布流边界：单列、空列表、非法列数")
    func distributeEdgeCases() {
        #expect(RssArticleLayout.distribute(weights: [1, 2, 3], columnCount: 1) == [[0, 1, 2]])
        #expect(RssArticleLayout.distribute(weights: [], columnCount: 2) == [[], []])
        #expect(RssArticleLayout.distribute(weights: [1, 2], columnCount: 0).isEmpty)
    }
}
