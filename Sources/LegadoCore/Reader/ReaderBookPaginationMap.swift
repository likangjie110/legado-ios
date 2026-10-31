/// Maps whole-book page indices to chapter-local page indices.
public struct ReaderBookPaginationMap: Equatable, Sendable {
    public struct PageLocation: Equatable, Sendable {
        public let chapterIndex: Int
        public let pageIndex: Int
    }

    private let resolvedPageCounts: [Int]

    /// Unknown chapter counts use the current chapter's known count, or one page as a fallback.
    public init(chapterCount: Int, pageCounts: [Int], currentChapterIndex: Int) {
        let count = max(chapterCount, 0)
        let currentPageCount =
            pageCounts.indices.contains(currentChapterIndex)
            ? pageCounts[currentChapterIndex]
            : 0
        let estimate = max(currentPageCount, 1)

        resolvedPageCounts = (0..<count).map { index in
            guard pageCounts.indices.contains(index), pageCounts[index] > 0 else { return estimate }
            return pageCounts[index]
        }
    }

    public var totalPageCount: Int {
        resolvedPageCounts.reduce(0, +)
    }

    /// Returns the number of pages in a chapter, or nil when the chapter index is out of range.
    public func pageCount(for chapterIndex: Int) -> Int? {
        guard resolvedPageCounts.indices.contains(chapterIndex) else { return nil }
        return resolvedPageCounts[chapterIndex]
    }

    /// Returns the cumulative page count before the requested chapter.
    public func pageOffset(for chapterIndex: Int) -> Int {
        let precedingChapterCount = min(max(chapterIndex, 0), resolvedPageCounts.count)
        return resolvedPageCounts.prefix(precedingChapterCount).reduce(0, +)
    }

    /// Maps negative indices to the first page and indices past the book to its final page.
    public func location(forGlobalPage globalPage: Int) -> PageLocation? {
        guard !resolvedPageCounts.isEmpty else { return nil }

        var offset = 0
        for (chapterIndex, pageCount) in resolvedPageCounts.enumerated() {
            if globalPage < offset + pageCount {
                return PageLocation(
                    chapterIndex: chapterIndex,
                    pageIndex: max(globalPage - offset, 0))
            }
            offset += pageCount
        }

        let lastChapterIndex = resolvedPageCounts.count - 1
        return PageLocation(
            chapterIndex: lastChapterIndex,
            pageIndex: resolvedPageCounts[lastChapterIndex] - 1)
    }
}
