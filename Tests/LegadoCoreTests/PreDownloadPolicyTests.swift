import Foundation
import Testing
@testable import LegadoCore

@Suite("PreDownloadPolicy")
struct PreDownloadPolicyTests {

    @Test("默认预取 1 章")
    func defaultOne() {
        #expect(PreDownloadPolicy.nextIndices(currentIndex: 0, chapterCount: 5, count: 1) == [1])
    }

    @Test("预取多章到越界为止")
    func multiUpToBoundary() {
        #expect(PreDownloadPolicy.nextIndices(currentIndex: 0, chapterCount: 10, count: 3) == [1, 2, 3])
        #expect(PreDownloadPolicy.nextIndices(currentIndex: 7, chapterCount: 10, count: 3) == [8, 9])
    }

    @Test("末章无下一章")
    func lastChapter() {
        #expect(PreDownloadPolicy.nextIndices(currentIndex: 4, chapterCount: 5, count: 1) == [])
    }

    @Test("count 为 0 或负数关闭")
    func disabled() {
        #expect(PreDownloadPolicy.nextIndices(currentIndex: 0, chapterCount: 5, count: 0) == [])
        #expect(PreDownloadPolicy.nextIndices(currentIndex: 0, chapterCount: 5, count: -1) == [])
    }

    @Test("夹紧到上限")
    func clampMax() {
        #expect(PreDownloadPolicy.clampCount(99) == PreDownloadPolicy.maxCount)
        #expect(PreDownloadPolicy.clampCount(-3) == 0)
    }
}
