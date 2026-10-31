import Testing

@testable import LegadoCore

@Suite("ReaderBookPaginationMap")
struct ReaderBookPaginationMapTests {

    @Test("未知章节使用当前章节页数估算")
    func estimatesUnknownChapterCounts() {
        let map = ReaderBookPaginationMap(
            chapterCount: 5,
            pageCounts: [3, 0, 2],
            currentChapterIndex: 2)

        #expect(map.pageCount(for: 0) == 3)
        #expect(map.pageCount(for: 1) == 2)
        #expect(map.pageCount(for: 3) == 2)
        #expect(map.totalPageCount == 11)
        #expect(map.pageOffset(for: 2) == 5)
    }

    @Test("全书页索引映射到章节与章内页")
    func mapsGlobalPageBoundaries() {
        let map = ReaderBookPaginationMap(
            chapterCount: 3,
            pageCounts: [2, 3, 1],
            currentChapterIndex: 1)

        #expect(map.location(forGlobalPage: 0) == .init(chapterIndex: 0, pageIndex: 0))
        #expect(map.location(forGlobalPage: 2) == .init(chapterIndex: 1, pageIndex: 0))
        #expect(map.location(forGlobalPage: 4) == .init(chapterIndex: 1, pageIndex: 2))
        #expect(map.location(forGlobalPage: 5) == .init(chapterIndex: 2, pageIndex: 0))
    }

    @Test("负数、越界与空目录保持阅读器边界行为")
    func clampsGlobalPageBounds() {
        let map = ReaderBookPaginationMap(
            chapterCount: 2,
            pageCounts: [2, 3],
            currentChapterIndex: 0)
        let emptyMap = ReaderBookPaginationMap(
            chapterCount: 0,
            pageCounts: [],
            currentChapterIndex: 0)

        #expect(map.location(forGlobalPage: -1) == .init(chapterIndex: 0, pageIndex: 0))
        #expect(map.location(forGlobalPage: 99) == .init(chapterIndex: 1, pageIndex: 2))
        #expect(emptyMap.location(forGlobalPage: 0) == nil)
    }
}
