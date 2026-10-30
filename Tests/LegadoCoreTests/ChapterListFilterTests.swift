import Foundation
import Testing
@testable import LegadoCore

@Suite("ChapterListFilter")
struct ChapterListFilterTests {

    private func ch(_ title: String, index: Int64 = 0) -> Chapter {
        var c = Chapter()
        c.title = title
        c.url = "u-\(title)"
        c.index = index
        return c
    }

    @Test("空关键字返回全部并保留下标")
    func emptyKeyword() {
        let list = [ch("第一章", index: 0), ch("第二章", index: 1)]
        let r = ChapterListFilter.filter(list, keyword: "")
        #expect(r.count == 2)
        #expect(r[1].index == 1)
        #expect(r[1].chapter.title == "第二章")
    }

    @Test("按标题过滤保留原始下标")
    func filterKeepsIndex() {
        let list = [ch("序章"), ch("第一回 开端"), ch("第二回 转折"), ch("番外")]
        let r = ChapterListFilter.filter(list, keyword: "回")
        #expect(r.map(\.index) == [1, 2])
        #expect(r.map(\.chapter.title) == ["第一回 开端", "第二回 转折"])
    }

    @Test("反转目录")
    func reverse() {
        let list = [ch("A"), ch("B"), ch("C")]
        let items = ChapterListFilter.filter(list, keyword: "")
        let rev = ChapterListFilter.reversed(items)
        #expect(rev.map(\.chapter.title) == ["C", "B", "A"])
        #expect(rev.map(\.index) == [2, 1, 0])
    }

    @Test("书签关键字过滤")
    func bookmarkFilter() {
        var a = Bookmark(time: 1, chapterName: "第1章", content: "精彩摘要")
        var b = Bookmark(time: 2, chapterName: "第2章", content: "普通")
        let r = ChapterListFilter.filterBookmarks([a, b], keyword: "精彩")
        #expect(r.count == 1)
        #expect(r[0].chapterName == "第1章")
    }
}
