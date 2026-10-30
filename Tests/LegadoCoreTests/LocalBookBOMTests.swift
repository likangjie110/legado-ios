import Testing
import Foundation
@testable import LegadoCore

/// TXT 导入的「BOM 字节偏移补偿」：解码会剥离 BOM，但 chapter.start/end 是原文件字节偏移，
/// 必须把 BOM 长度补回，否则按偏移读回的章节会整体错位（UTF-8 差 3 字节 / UTF-16 差 2 字节）。
struct LocalBookBOMTests {
    private let rule = TxtTocRule(
        id: 1, name: "章节", rule: "^(第[一二三四五六七八九十百千0-9]+章)",
        replacement: "", example: nil, serialNumber: 0, enable: true)

    private func makeText() -> String {
        let body = String(repeating: "这是正文内容，讲述故事的发展。", count: 90) // >1000 字
        return "第一章 开局\n\(body)\n\n第二章 发展\n\(body)"
    }

    private func writeTemp(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("bom-\(UUID().uuidString).txt")
        try data.write(to: url)
        return url
    }

    /// 逐章按字节偏移从原文件读回，必须与导入时切片的内容一致（覆盖整章正文，不只首字）
    private func assertChaptersReadBack(imported: ImportedLocalBook, url: URL, expectedFirstStart: Int64) throws {
        #expect(imported.chapters.count == 2)
        #expect(imported.chapters[0].start == expectedFirstStart)
        for (i, chapter) in imported.chapters.enumerated() {
            let read = TextFileReader.read(
                url: url, charset: imported.book.charset,
                startByte: chapter.start ?? 0, endByte: chapter.end ?? 0)
            #expect(read == imported.contents[i], "第 \(i) 章按字节偏移读回与导入内容不一致")
            #expect(read.contains("这是正文内容"))
        }
    }

    @Test func utf8BOMOffsetsIncludeBOMBytes() throws {
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data(makeText().utf8))
        let url = try writeTemp(data)
        defer { try? FileManager.default.removeItem(at: url) }

        let imported = try LocalBookImporter.importFile(url: url, tocRules: [rule])
        #expect(imported.book.charset == "UTF-8")
        // 章节 start 是标题匹配（"第一章"）之后的偏移；必须包含 3 字节 BOM
        try assertChaptersReadBack(imported: imported, url: url,
                                   expectedFirstStart: 3 + Int64("第一章".utf8.count))
    }

    @Test func utf16LittleEndianBOMOffsetsIncludeBOMBytes() throws {
        var data = Data([0xFF, 0xFE])
        data.append(makeText().data(using: .utf16LittleEndian)!)
        let url = try writeTemp(data)
        defer { try? FileManager.default.removeItem(at: url) }

        let imported = try LocalBookImporter.importFile(url: url, tocRules: [rule])
        #expect(imported.book.charset == "UTF-16LE")
        let titleBytes = Int64("第一章".utf16.count * 2)
        try assertChaptersReadBack(imported: imported, url: url,
                                   expectedFirstStart: 2 + titleBytes)
    }

    @Test func utf16BigEndianBOMOffsetsIncludeBOMBytes() throws {
        var data = Data([0xFE, 0xFF])
        data.append(makeText().data(using: .utf16BigEndian)!)
        let url = try writeTemp(data)
        defer { try? FileManager.default.removeItem(at: url) }

        let imported = try LocalBookImporter.importFile(url: url, tocRules: [rule])
        #expect(imported.book.charset == "UTF-16BE")
        let titleBytes = Int64("第一章".utf16.count * 2)
        try assertChaptersReadBack(imported: imported, url: url,
                                   expectedFirstStart: 2 + titleBytes)
    }

    @Test func utf8WithoutBOMUnchanged() throws {
        let data = Data(makeText().utf8)
        let url = try writeTemp(data)
        defer { try? FileManager.default.removeItem(at: url) }

        let imported = try LocalBookImporter.importFile(url: url, tocRules: [rule])
        try assertChaptersReadBack(imported: imported, url: url,
                                   expectedFirstStart: Int64("第一章".utf8.count))
    }

    @Test func bomLengthDetection() {
        #expect(TextDecoder.bomLength(Data([0xEF, 0xBB, 0xBF, 0x41])) == 3)
        #expect(TextDecoder.bomLength(Data([0xFF, 0xFE, 0x41, 0x00])) == 2)
        #expect(TextDecoder.bomLength(Data([0xFE, 0xFF, 0x00, 0x41])) == 2)
        #expect(TextDecoder.bomLength(Data("abc".utf8)) == 0)
        #expect(TextDecoder.bomLength(Data()) == 0)
    }
}
