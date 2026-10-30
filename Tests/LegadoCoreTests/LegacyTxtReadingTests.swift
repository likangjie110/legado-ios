import Foundation
import Testing
@testable import LegadoCore

struct LegacyTxtReadingTests {
    @Test(arguments: ["甲\r\n乙\r\nEND", "甲😀乙终", "标题\ne\u{301}和结尾"])
    func finalChapterCanReadToEOFWithoutLegacyEnd(_ text: String) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("legacy-tail-\(UUID()).txt")
        try Data(text.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(TextFileReader.read(url: url, charset: "UTF-8", startByte: 0, endByte: nil) == text)
    }

    @Test func explicitRangeKeepsChapterBoundaryAndRejectsInvalidStart() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("chapter-range-\(UUID()).txt")
        try Data("前章后章".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(TextFileReader.read(url: url, charset: "UTF-8", startByte: 0, endByte: 6) == "前章")
        #expect(TextFileReader.read(url: url, charset: "UTF-8", startByte: 6, endByte: nil) == "后章")
        #expect(TextFileReader.read(url: url, charset: "UTF-8", startByte: -1, endByte: nil).isEmpty)
        #expect(TextFileReader.read(url: url, charset: "UTF-8", startByte: 100, endByte: nil).isEmpty)
    }
}
