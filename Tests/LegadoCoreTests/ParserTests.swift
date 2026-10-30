import Testing
import Foundation
import ZIPFoundation
@testable import LegadoCore

// MARK: - TextDecoder

struct TextDecoderTests {
    @Test func utf8WithBom() throws {
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data("中文内容".utf8))
        let text = TextDecoder.decode(data)
        #expect(text == "中文内容")
        #expect(text.hasPrefix("\u{FEFF}") == false)
    }

    @Test func utf16LEWithBom() throws {
        var data = Data([0xFF, 0xFE])
        data.append("中文".data(using: .utf16LittleEndian)!)
        let text = TextDecoder.decode(data)
        #expect(text == "中文")
    }

    @Test func gbkDecode() throws {
        // "中文" GBK = D6D0 CEC4
        let data = Data([0xD6, 0xD0, 0xCE, 0xC4])
        let text = TextDecoder.decode(data)
        #expect(text == "中文")
    }

    @Test func plainUtf8() throws {
        let text = TextDecoder.decode(Data("hello".utf8))
        #expect(text == "hello")
    }
}

// MARK: - TxtParser

struct TxtParserTests {
    /// 章节间内容 >1000 字（对齐 Android 评分启发式假设）
    private let longBody = String(repeating: "这是章节正文，内容很长，讲述故事的发展与人物命运的起伏。", count: 50)

    private var content: String {
        """
        第一章 起点
        \(longBody)

        第二章 转折
        \(longBody)

        第三章 结局
        \(longBody)
        """
    }

    private func tocRule(_ rule: String, serial: Int64, enabled: Bool = true) -> TxtTocRule {
        TxtTocRule(id: serial, name: "规则\(serial)", rule: rule, replacement: "",
                   example: nil, serialNumber: serial, enable: enabled)
    }

    @Test func parseWithChapterRule() {
        let rules = [tocRule("^(第[一二三四五六七八九十百千0-9]+章)", serial: 0)]
        let chapters = TxtParser.parse(text: content, rules: rules)
        guard chapters.count == 3 else {
            #expect(chapters.count == 3)
            return
        }
        #expect(chapters[0].title == "第一章")
        #expect(chapters[0].start == "第一章".count) // Android 语义：标题后开始
        #expect(chapters[1].title == "第二章")
        #expect(chapters[1].start > chapters[0].end)
        #expect(chapters[2].end == content.count) // 末章延伸到文末
    }

    @Test func disabledRuleIgnored() {
        let rules = [tocRule("^(第[一二三四五六七八九十百千0-9]+章)", serial: 0, enabled: false)]
        let chapters = TxtParser.parse(text: content, rules: rules)
        #expect(chapters.count == 1)
        #expect(chapters[0].title == "全文")
    }

    @Test func bestRuleSelected() {
        // 规则0 只匹配 1 个（弱），规则1 匹配 3 个（强）→ 选规则1
        let weak = tocRule("^第一章", serial: 0)
        let strong = tocRule("^(第[一二三四五六七八九十百千0-9]+章)", serial: 1)
        let chapters = TxtParser.parse(text: content, rules: [weak, strong])
        guard chapters.count == 3 else {
            #expect(chapters.count == 3)
            return
        }
        #expect(chapters[0].title == "第一章")
        #expect(chapters[1].title == "第二章")
    }

    @Test func replacementJsFormatsTitle() {
        let bridge = DefaultJavaSourceBridge()
        let engine = LegadoScriptEngine(bridge: bridge)
        let rules = [TxtTocRule(id: 1, name: "章节", rule: "^(第[一二三四五六七八九十百千0-9]+章)\\s*(.*)$",
                                replacement: "result + ' 第' + index + '节'", example: nil, serialNumber: 0, enable: true)]
        let chapters = TxtParser.parse(text: content, rules: rules, engine: engine)
        guard chapters.count == 3 else {
            #expect(chapters.count == 3)
            return
        }
        #expect(chapters[0].title == "第一章 起点 第1节") // result = 完整匹配（含副标题）
    }
}

// MARK: - EpubParser

struct EpubParserTests {
    private func makeSampleEpub() throws -> Data {
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-\(UUID().uuidString).epub")
        let archive = try Archive(url: temp, accessMode: .create)
        try add("mimetype", "application/epub+zip", to: archive)
        try add("META-INF/container.xml", """
        <?xml version="1.0"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
        </container>
        """, to: archive)
        try add("OEBPS/content.opf", """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:title>测试书</dc:title><dc:creator>作者甲</dc:creator>
          </metadata>
          <manifest>
            <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
            <item id="c1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
            <item id="c2" href="ch2.xhtml" media-type="application/xhtml+xml"/>
          </manifest>
          <spine><itemref idref="c1"/><itemref idref="c2"/></spine>
        </package>
        """, to: archive)
        try add("OEBPS/nav.xhtml", """
        <?xml version="1.0" encoding="UTF-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
        <head><title>目录</title></head>
        <body><nav epub:type="toc"><ol>
          <li><a href="ch1.xhtml">第一章 测试</a></li>
          <li><a href="ch2.xhtml">第二章 测试</a></li>
        </ol></nav></body></html>
        """, to: archive)
        try add("OEBPS/ch1.xhtml", """
        <?xml version="1.0" encoding="UTF-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml"><head><title>第一章</title></head>
        <body><h1>第一章 测试</h1><p>正文一。</p></body></html>
        """, to: archive)
        try add("OEBPS/ch2.xhtml", """
        <?xml version="1.0" encoding="UTF-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml"><head><title>第二章</title></head>
        <body><h1>第二章 测试</h1><p>正文二。</p></body></html>
        """, to: archive)
        let data = try Data(contentsOf: temp)
        try? FileManager.default.removeItem(at: temp)
        return data
    }

    private func add(_ path: String, _ content: String, to archive: Archive) throws {
        let data = Data(content.utf8)
        try archive.addEntry(with: path, type: .file, uncompressedSize: UInt32(data.count)) { position, size in
            let start = Int(position)
            return data.subdata(in: start..<(start + size))
        }
    }

    @Test func parseSampleEpub() throws {
        let book = try EpubParser.parse(data: makeSampleEpub())
        #expect(book.title == "测试书")
        #expect(book.author == "作者甲")
        #expect(book.chapters.count == 2)
        #expect(book.chapters[0].title == "第一章 测试")
        #expect(book.chapters[0].content.contains("正文一"))
        #expect(book.chapters[1].title == "第二章 测试")
        #expect(book.chapters[1].content.contains("正文二"))
    }

    @Test func flattenNamespaces() {
        let xml = #"<package xmlns="http://x" xmlns:dc="http://dc"><dc:title xml:lang="zh">T</dc:title></package>"#
        let flat = EpubParser.flattenNamespaces(xml)
        #expect(flat.contains("package"))
        #expect(flat.contains("title") && !flat.contains("dc:title"))
        #expect(flat.contains("lang=") && !flat.contains("xml:lang"))
    }
}

// MARK: - PageLayoutEngine

struct PageLayoutEngineTests {
    /// 每页 2 行、共 5 行 → 3 页
    @Test func packLinesIntoPages() {
        let text = "第一行\n第二行\n第三行\n第四行\n第五行"
        let settings = ReaderPageSettings(
            fontSize: 16, lineHeight: 2.0,
            pageWidth: 400, pageHeight: 100, // 行高 32，可用高 52 → 1 行/页
            horizontalInset: 10, verticalInset: 24
        )
        let pages = PageLayoutEngine.paginate(text: text, settings: settings)
        #expect(pages.count >= 5)
    }

    @Test func sliceRoundTrip() {
        let text = "一二三四五六七八九十"
        let settings = ReaderPageSettings(fontSize: 16, lineHeight: 1.5, pageWidth: 60, pageHeight: 100, horizontalInset: 5, verticalInset: 10)
        let pages = PageLayoutEngine.paginate(text: text, settings: settings)
        #expect(!pages.isEmpty)
        var joined = ""
        for p in pages {
            joined += PageLayoutEngine.slice(text, page: p)
        }
        #expect(joined == text)
    }

    @Test func emptyText() {
        let pages = PageLayoutEngine.paginate(text: "", settings: ReaderPageSettings())
        #expect(pages.isEmpty)
    }

    @Test func preservesParagraphNewlines() {
        // 修复：分页切分必须保留段落换行（正文无分段问题的根因）
        let text = "第一段\n第二段\n第三段"
        let settings = ReaderPageSettings(fontSize: 16, lineHeight: 1.5, pageWidth: 500, pageHeight: 500)
        let pages = PageLayoutEngine.paginate(text: text, settings: settings)
        let sliced = pages.map { PageLayoutEngine.slice(text, page: $0) }.joined()
        #expect(sliced == text)
        #expect(sliced.contains("\n"))
        #expect(sliced.contains("第一段\n"))
    }

    @Test func newlineIncludedAtLineEnd() {
        // 每页一行（pageHeight 使 linesPerPage=1），断言行尾换行符被保留
        let text = "abc\ndef"
        let settings = ReaderPageSettings(fontSize: 16, lineHeight: 1.5, pageWidth: 500,
                                          pageHeight: 60, horizontalInset: 5, verticalInset: 24)
        let pages = PageLayoutEngine.paginate(text: text, settings: settings)
        #expect(PageLayoutEngine.slice(text, page: pages[0]) == "abc\n")
    }

    @Test func consecutiveNewlinesRoundTrip() {
        let text = "a\n\nb"
        let settings = ReaderPageSettings(fontSize: 16, lineHeight: 1.5, pageWidth: 500, pageHeight: 500)
        let pages = PageLayoutEngine.paginate(text: text, settings: settings)
        let sliced = pages.map { PageLayoutEngine.slice(text, page: $0) }.joined()
        #expect(sliced == text)
    }
}
