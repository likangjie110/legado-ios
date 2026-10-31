import Foundation
import Testing

@testable import LegadoCore

@Suite("ChapterVolumeGrouping")
struct ChapterVolumeGroupingTests {

    private func entry(_ index: Int, title: String, isVolume: Bool = false) -> ChapterListEntry {
        ChapterListEntry(
            index: index,
            chapter: Chapter(url: "u\(index)", title: title, isVolume: isVolume, bookUrl: "b", index: Int64(index))
        )
    }

    @Test func groupsByVolumeChapters() {
        let entries = [
            entry(0, title: "前言"),
            entry(1, title: "第一卷 风起", isVolume: true),
            entry(2, title: "第一章"),
            entry(3, title: "第二章"),
            entry(4, title: "第二卷 云涌", isVolume: true),
            entry(5, title: "第三章"),
        ]
        let groups = ChapterVolumeGrouping.groups(from: entries)
        #expect(groups.count == 3)
        #expect(groups[0].title == nil)
        #expect(groups[0].entries.map(\.index) == [0])
        #expect(groups[1].title == "第一卷 风起")
        #expect(groups[1].entries.map(\.index) == [2, 3])
        #expect(groups[2].title == "第二卷 云涌")
        #expect(groups[2].entries.map(\.index) == [5])
    }

    @Test func noVolumeKeepsSingleUntitledGroup() {
        let entries = [entry(0, title: "第一章"), entry(1, title: "第二章")]
        let groups = ChapterVolumeGrouping.groups(from: entries)
        #expect(groups.count == 1)
        #expect(groups[0].title == nil)
        #expect(groups[0].entries.count == 2)
    }

    @Test func emptyInputProducesNoGroups() {
        #expect(ChapterVolumeGrouping.groups(from: []).isEmpty)
    }

    @Test func trailingVolumeWithoutChaptersKeepsHeader() {
        let entries = [
            entry(0, title: "第一章"),
            entry(1, title: "第一卷", isVolume: true),
        ]
        let groups = ChapterVolumeGrouping.groups(from: entries)
        #expect(groups.count == 2)
        #expect(groups[1].title == "第一卷")
        #expect(groups[1].entries.isEmpty)
    }
}

@Suite("ChapterWordCountText")
struct ChapterWordCountTextTests {

    @Test func parsesPlainAndChineseUnits() {
        #expect(ChapterWordCountText.parse(wordCount: "12345") == 12345)
        #expect(ChapterWordCountText.parse(wordCount: "12,345") == 12345)
        #expect(ChapterWordCountText.parse(wordCount: "1.2万") == 12000)
        #expect(ChapterWordCountText.parse(wordCount: "3千") == 3000)
        #expect(ChapterWordCountText.parse(wordCount: "abc") == nil)
        #expect(ChapterWordCountText.parse(wordCount: nil) == nil)
    }

    @Test func formatsCounts() {
        #expect(ChapterWordCountText.format(3500, approximate: false) == "3500 字")
        #expect(ChapterWordCountText.format(12000, approximate: false) == "1.2 万字")
        #expect(ChapterWordCountText.format(12000, approximate: true) == "约 1.2 万字")
    }

    @Test func displayPrefersWordCountThenOffsets() {
        let withWordCount = Chapter(title: "a", wordCount: "2500")
        #expect(ChapterWordCountText.display(withWordCount) == "2500 字")

        let withOffsets = Chapter(title: "b", start: 0, end: 3600)
        #expect(ChapterWordCountText.display(withOffsets) == "约 3600 字")

        let unknown = Chapter(title: "c")
        #expect(ChapterWordCountText.display(unknown) == nil)
    }
}

@Suite("TxtChapterSplitter")
struct TxtChapterSplitterTests {

    @Test func disabledWhenMaxCharsNotPositive() {
        let ranges = [TxtChapterRange(title: "第一章", start: 0, end: 100)]
        #expect(TxtChapterSplitter.split(ranges, maxChars: 0, text: String(repeating: "a", count: 100)) == ranges)
        #expect(TxtChapterSplitter.split(ranges, maxChars: -5, text: String(repeating: "a", count: 100)) == ranges)
    }

    @Test func splitsLongChapterContiguously() {
        let text = String(repeating: "a", count: 100)
        let ranges = [TxtChapterRange(title: "第一章", start: 0, end: 100)]
        let split = TxtChapterSplitter.split(ranges, maxChars: 30, text: text)
        #expect(split.count == 4)
        #expect(split.map(\.title) == ["第一章", "第一章 (2)", "第一章 (3)", "第一章 (4)"])
        #expect(split.first?.start == 0)
        #expect(split.last?.end == 100)
        for pair in zip(split, split.dropFirst()) {
            #expect(pair.0.end == pair.1.start)
            #expect(pair.1.start > pair.0.start)
        }
    }

    @Test func keepsShortChapterUnchanged() {
        let text = String(repeating: "a", count: 10)
        let ranges = [TxtChapterRange(title: "短章", start: 0, end: 10)]
        #expect(TxtChapterSplitter.split(ranges, maxChars: 30, text: text) == ranges)
    }

    @Test func neverSplitsSurrogatePairs() {
        // 三个 emoji（各 2 个 UTF-16 单元）+ 普通字符
        let text = "😀😀😀abc"
        let ranges = [TxtChapterRange(title: "图", start: 0, end: 9)]
        let split = TxtChapterSplitter.split(ranges, maxChars: 1, text: text)
        #expect(split.count >= 2)
        for r in split {
            let piece = (text as NSString).substring(with: NSRange(location: r.start, length: r.end - r.start))
            #expect(!piece.isEmpty)
            // 每段必须能独立解码（不残留半个代理对）
            #expect(
                !piece.unicodeScalars.contains { $0.properties.isDefaultIgnorableCodePoint && $0.value >= 0xD800 && $0.value <= 0xDFFF })
        }
        #expect(split.first?.start == 0)
        #expect(split.last?.end == 9)
    }
}
