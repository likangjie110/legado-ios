import Testing
import Foundation
import ZIPFoundation
@testable import LegadoCore

/// 书籍 TXT 导出（BookExporter）
struct BookExporterTests {

    private func makeBook() -> Book {
        var b = Book()
        b.name = "测试书"
        b.author = "作者"
        b.intro = "简介内容"
        b.bookUrl = "https://a/book"
        b.origin = "https://a"
        return b
    }

    private func makeChapters() -> [Chapter] {
        [
            Chapter(url: "https://a/c1", title: "第一章", baseUrl: "https://a", bookUrl: "https://a/book", index: 0),
            Chapter(url: "https://a/c2", title: "第二章", baseUrl: "https://a", bookUrl: "https://a/book", index: 1)
        ]
    }

    @Test func headerAndChapters() {
        let chapters = makeChapters()
        let text = BookExporter.exportTxt(book: makeBook(), chapters: chapters) { c in
            c.index == 0 ? "第一段正文" : "第二段正文"
        }
        #expect(text.contains("测试书"))
        #expect(text.contains("作者"))
        #expect(text.contains("简介内容"))
        #expect(text.contains("第一章"))
        #expect(text.contains("第一段正文"))
        #expect(text.contains("第二章"))
        #expect(text.contains("第二段正文"))
        // 章节顺序
        let firstIndex = text.range(of: "第一章")!.lowerBound
        let secondIndex = text.range(of: "第二章")!.lowerBound
        #expect(firstIndex < secondIndex)
    }

    @Test func skipEmptyContent() {
        let chapters = makeChapters()
        let text = BookExporter.exportTxt(book: makeBook(), chapters: chapters) { c in
            c.index == 0 ? "有内容" : nil
        }
        #expect(text.contains("有内容"))
        #expect(!text.contains("第二章"))
    }

    @Test func omitChapterNames() {
        let text = BookExporter.exportTxt(book: makeBook(), chapters: makeChapters(),
                                          contentProvider: { _ in "正文" },
                                          includeChapterNames: false)
        #expect(!text.contains("第一章"))
        #expect(text.contains("正文"))
    }

    @Test func replaceRulesApplied() {
        var rule = ReplaceRule()
        rule.pattern = "广告"
        rule.replacement = ""
        rule.isRegex = false
        let text = BookExporter.exportTxt(book: makeBook(), chapters: makeChapters(),
                                          contentProvider: { _ in "这里是广告区域" },
                                          replaceRules: [rule], useReplaceRule: true)
        #expect(!text.contains("广告"))
        #expect(text.contains("这里是区域"))
    }

    @Test func replaceDisabledKeepsText() {
        var rule = ReplaceRule()
        rule.pattern = "广告"
        rule.replacement = ""
        rule.isRegex = false
        let text = BookExporter.exportTxt(book: makeBook(), chapters: makeChapters(),
                                          contentProvider: { _ in "这里是广告区域" },
                                          replaceRules: [rule], useReplaceRule: false)
        #expect(text.contains("这里是广告区域"))
    }

    @Test func chapterSortByIndex() {
        let chapters = [
            Chapter(url: "https://a/c2", title: "第二", baseUrl: "https://a", bookUrl: "https://a/book", index: 1),
            Chapter(url: "https://a/c1", title: "第一", baseUrl: "https://a", bookUrl: "https://a/book", index: 0)
        ]
        let text = BookExporter.exportTxt(book: makeBook(), chapters: chapters,
                                          contentProvider: { _ in "正文" })
        let firstIndex = text.range(of: "第一")!.lowerBound
        let secondIndex = text.range(of: "第二")!.lowerBound
        #expect(firstIndex < secondIndex)
    }

    // MARK: - EPUB（P2）

    private func entryText(_ archive: Archive, _ name: String) throws -> String {
        guard let entry = archive[name] else { return "" }
        var text = ""
        _ = try archive.extract(entry, consumer: { text.append(String(decoding: $0, as: UTF8.self)) })
        return text
    }

    @Test func epubStructureValid() throws {
        let data = try BookExporter.exportEpub(
            book: makeBook(), chapters: makeChapters(),
            contentProvider: { c in c.index == 0 ? "第一段正文" : "第二段正文" })
        #expect(!data.isEmpty)

        guard let archive = Archive(data: data, accessMode: .read) else {
            Issue.record("无法解压 EPUB")
            return
        }
        let names = archive.map(\.path)
        // 标准容器结构
        #expect(names.contains("mimetype"))
        #expect(names.contains("META-INF/container.xml"))
        #expect(names.contains("OEBPS/content.opf"))
        #expect(names.contains("OEBPS/Text/chapter-0.xhtml"))
        #expect(names.contains("OEBPS/Text/chapter-1.xhtml"))

        // mimetype 内容（EPUB 规范：首项）
        #expect(try entryText(archive, "mimetype") == "application/epub+zip")
        // 首项确为 mimetype（顺序校验）
        #expect(names.first == "mimetype")

        // OPF 含标题与 spine
        let opf = try entryText(archive, "OEBPS/content.opf")
        #expect(opf.contains("测试书"))
        #expect(opf.contains("chapter-0"))
        #expect(opf.contains("itemref"))

        // 章节内容
        let chapter = try entryText(archive, "OEBPS/Text/chapter-0.xhtml")
        #expect(chapter.contains("第一段正文"))
        #expect(chapter.contains("第一章"))
    }

    @Test func epubSkipsEmptyContent() throws {
        let data = try BookExporter.exportEpub(
            book: makeBook(), chapters: makeChapters(),
            contentProvider: { c in c.index == 0 ? "有内容" : nil })
        guard let archive = Archive(data: data, accessMode: .read) else {
            Issue.record("无法解压 EPUB")
            return
        }
        #expect(archive.contains { $0.path == "OEBPS/Text/chapter-1.xhtml" } == false)
        #expect(archive.contains { $0.path == "OEBPS/Text/chapter-0.xhtml" })
        // OPF spine 只有一章
        let opf = try entryText(archive, "OEBPS/content.opf")
        #expect(!opf.contains("chapter-1"))
    }

    @Test func epubEscapesXml() throws {
        let data = try BookExporter.exportEpub(
            book: makeBook(), chapters: makeChapters(),
            contentProvider: { _ in "含有 <标签> 与 & 符号" })
        guard let archive = Archive(data: data, accessMode: .read) else {
            Issue.record("EPUB 结构异常")
            return
        }
        let chapter = try entryText(archive, "OEBPS/Text/chapter-0.xhtml")
        #expect(chapter.contains("&lt;标签&gt;"))
        #expect(chapter.contains("&amp;"))
    }
}

/// 书签导出（BookmarkExporter）
struct BookmarkExporterTests {

    private func bookmark(_ name: String, chapter: String, index: Int64, content: String) -> Bookmark {
        var b = Bookmark()
        b.bookName = name
        b.chapterName = chapter
        b.chapterIndex = index
        b.content = content
        return b
    }

    @Test func jsonRoundTrip() throws {
        let items = [
            bookmark("书A", chapter: "第一章", index: 0, content: "摘录一"),
            bookmark("书B", chapter: "第二章", index: 1, content: "摘录二")
        ]
        let data = BookmarkExporter.json(items)
        let decoded = try JSONDecoder().decode([Bookmark].self, from: data)
        #expect(decoded.count == 2)
        #expect(decoded[0].bookName == "书A")
        #expect(decoded[1].content == "摘录二")
    }

    @Test func markdownGroupsByBook() {
        let items = [
            bookmark("书B", chapter: "第一章", index: 0, content: "乙摘录"),
            bookmark("书A", chapter: "第二章", index: 1, content: "甲摘录"),
            bookmark("书A", chapter: "第一章", index: 0, content: "甲先摘录")
        ]
        let md = BookmarkExporter.markdown(items)
        #expect(md.contains("## 书A"))
        #expect(md.contains("## 书B"))
        // 书A 按章节排序：第一章在第二章前
        let ch1 = md.range(of: "甲先摘录")!.lowerBound
        let ch2 = md.range(of: "甲摘录")!.lowerBound
        #expect(ch1 < ch2)
    }

    @Test func markdownEmptyBookNameFallback() {
        let md = BookmarkExporter.markdown([bookmark("", chapter: "第一章", index: 0, content: "")])
        #expect(md.contains("未命名"))
    }
}
