import Testing
import Foundation
@testable import LegadoCore

/// TXT 范围使用 UTF-16 单元；导入切片与原文件字节区间都必须保留完整正文。
struct TxtUTF16OffsetTests {
    private func rule(_ pattern: String = "^第[一二]章[^\\r\\n]*", enabled: Bool = true) -> TxtTocRule {
        TxtTocRule(id: 1, name: "章节", rule: pattern, replacement: "",
                   example: nil, serialNumber: 0, enable: enabled)
    }

    private var chapteredFixture: (text: String, contents: [String]) {
        let preamble = "序😀\r\n"
        let firstBody = "\r\n" + String(repeating: "甲", count: 1100) + "\r\n"
        let lastBody = "\r\n末😀e\u{301}\r\nEND"
        return (preamble + "第一章😀" + firstBody + "第二章e\u{301}" + lastBody,
                [preamble, firstBody, lastBody])
    }

    private var shortLastChapterFixture: (text: String, contents: [String]) {
        let firstBody = "\n" + String(repeating: "😀", count: 1100) + "\n"
        return ("第一章" + firstBody + "第二章\n终", [firstBody, "\n终"])
    }

    @Test(arguments: [
        ("甲\r\n乙\r\nEND", 9), ("甲😀乙终", 5), ("甲e\u{301}乙终", 5),
        ("甲👩‍💻乙终", 8), ("😀", 2), ("\r\n", 2), ("", 0),
    ])
    func wholeTextFallbacksUseUTF16Offsets(_ text: String, _ expectedEnd: Int) {
        let fallbackRules: [[TxtTocRule]] = [
            [], [rule(enabled: false)], [rule("(")], [rule("^不存在的标题")], [rule("^甲")],
        ]
        for rules in fallbackRules {
            let chapters = TxtParser.parse(text: text, rules: rules)
            #expect(chapters == [TxtChapterRange(title: "全文", start: 0, end: expectedEnd)])
        }
    }

    @Test func matchedRulesUseUTF16OffsetsThroughLastChapter() {
        let chapters = TxtParser.parse(text: chapteredFixture.text, rules: [rule()])
        // 前言 5 单元；首标题 5；首正文 1104；末标题 5；末正文 12。
        #expect(chapters == [
            TxtChapterRange(title: "前言", start: 0, end: 5),
            TxtChapterRange(title: "第一章😀", start: 10, end: 1114),
            TxtChapterRange(title: "第二章e\u{301}", start: 1119, end: 1131),
        ])
    }

    @Test func unicodeBeforeShortLastChapterCannotInvertRange() {
        let chapters = TxtParser.parse(text: shortLastChapterFixture.text, rules: [rule()])
        #expect(chapters == [
            TxtChapterRange(title: "第一章", start: 3, end: 2205),
            TxtChapterRange(title: "第二章", start: 2208, end: 2210),
        ])
    }

    private var encodings: [(encoding: String.Encoding, bom: [UInt8], charset: String)] {
        [(.utf8, [], "UTF-8"), (.utf8, [0xEF, 0xBB, 0xBF], "UTF-8"),
         (.utf16LittleEndian, [0xFF, 0xFE], "UTF-16LE"),
         (.utf16BigEndian, [0xFE, 0xFF], "UTF-16BE")]
    }

    /// 期望正文直接来自 fixture，不能仅拿两个可能同样被截断的结果互相比对。
    private func assertImportedText(
        _ text: String, rules: [TxtTocRule], expectedTitles: [String], expectedContents: [String]
    ) throws {
        for fixture in encodings {
            var data = Data(fixture.bom)
            data.append(try #require(text.data(using: fixture.encoding)))
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("txt-utf16-offset-\(UUID().uuidString).txt")
            try data.write(to: url)
            defer { try? FileManager.default.removeItem(at: url) }

            let imported = try LocalBookImporter.importFile(url: url, tocRules: rules)
            #expect(imported.book.charset == fixture.charset)
            #expect(imported.chapters.map(\.title) == expectedTitles)
            #expect(imported.contents == expectedContents, "\(fixture.charset) 正文必须完整")
            #expect(imported.chapters.last?.end == Int64(data.count), "末章必须读到原文件末尾")
            let firstTitle = expectedTitles.first == "全文" || expectedTitles.first == "前言" ? "" : "第一章"
            let titleBytes = try #require(firstTitle.data(using: fixture.encoding)).count
            #expect(imported.chapters.first?.start == Int64(fixture.bom.count + titleBytes))
            try #require(imported.chapters.count == expectedContents.count)
            for (chapter, expected) in zip(imported.chapters, expectedContents) {
                let start = try #require(chapter.start)
                let end = try #require(chapter.end)
                #expect(start <= end)
                let read = TextFileReader.read(url: url, charset: imported.book.charset,
                                               startByte: start, endByte: end)
                #expect(read == expected, "\(fixture.charset) 原文件回读必须匹配完整 fixture")
            }
        }
    }

    @Test(arguments: ["甲\r\n乙\r\nEND", "甲😀乙终", "甲e\u{301}乙终", "甲👩‍💻乙终", "😀"])
    func importWithoutTocPreservesEntireUnicodeText(_ text: String) throws {
        try assertImportedText(text, rules: [], expectedTitles: ["全文"], expectedContents: [text])
    }

    @Test func importWithTocPreservesPreambleAndCompleteLastChapter() throws {
        let fixture = chapteredFixture
        try assertImportedText(fixture.text, rules: [rule()],
                               expectedTitles: ["前言", "第一章😀", "第二章e\u{301}"],
                               expectedContents: fixture.contents)
    }

    @Test func importWithTocPreservesShortLastChapterAfterEmoji() throws {
        let fixture = shortLastChapterFixture
        try assertImportedText(fixture.text, rules: [rule()],
                               expectedTitles: ["第一章", "第二章"], expectedContents: fixture.contents)
    }
}
