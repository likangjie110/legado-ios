import Testing
import GRDB
@testable import LegadoCore

struct BookRepositoryTests {
    let app: AppDatabase
    let repo: BookRepository

    init() throws {
        app = try AppDatabase.inMemory()
        repo = BookRepository(db: app.dbQueue)
    }

    @Test func bookUpsertRoundTrip() throws {
        var book = Book(bookUrl: "https://a/book", name: "测试书", author: "作者")
        book.readConfig = #"{"fontSize":18}"#
        book.variable = #"{"tag":"x"}"#
        book.group = 1 | 4
        try repo.saveBook(book)

        let loaded = try repo.getBook("https://a/book")
        #expect(loaded?.name == "测试书")
        #expect(loaded?.readConfig == #"{"fontSize":18}"#)
        #expect(loaded?.variable == #"{"tag":"x"}"#)
        #expect(loaded?.group == Int64(5))
        #expect(loaded?.origin == "loc_book")

        // 再次保存（update 路径）不应抛错
        var updated = book
        updated.durChapterIndex = 5
        try repo.saveBook(updated)
        #expect(try repo.getBook("https://a/book")?.durChapterIndex == 5)
    }

    @Test func chapterBatchSaveAndOrder() throws {
        let bookUrl = "https://a/book"
        try repo.saveBook(Book(bookUrl: bookUrl, name: "书"))
        let chapters = (0..<5).map { i in
            Chapter(url: "\(bookUrl)/c\(i)", title: "第\(i)章", baseUrl: bookUrl,
                    bookUrl: bookUrl, index: Int64(i))
        }
        try repo.saveChapters(chapters)

        let loaded = try repo.chapters(bookUrl: bookUrl)
        #expect(loaded.count == 5)
        #expect(loaded.first?.title == "第0章")
        #expect(loaded.last?.index == 4)
    }

    @Test func chapterCompositeKeyReplace() throws {
        let bookUrl = "https://a/book"
        try repo.saveBook(Book(bookUrl: bookUrl, name: "书"))
        let c1 = Chapter(url: "\(bookUrl)/c1", title: "旧标题", baseUrl: bookUrl, bookUrl: bookUrl, index: 0)
        try repo.saveChapter(c1)
        let c2 = Chapter(url: "\(bookUrl)/c1", title: "新标题", baseUrl: bookUrl, bookUrl: bookUrl, index: 0)
        try repo.saveChapter(c2)

        let loaded = try repo.chapters(bookUrl: bookUrl)
        #expect(loaded.count == 1, "复合主键替换后不应新增行")
        #expect(loaded.first?.title == "新标题")
    }

    @Test func deleteBookCascadesChapters() throws {
        let bookUrl = "https://a/book"
        try repo.saveBook(Book(bookUrl: bookUrl, name: "书"))
        try repo.saveChapters([
            Chapter(url: "c1", title: "1", baseUrl: bookUrl, bookUrl: bookUrl, index: 0),
            Chapter(url: "c2", title: "2", baseUrl: bookUrl, bookUrl: bookUrl, index: 1),
        ])

        try repo.deleteBook(bookUrl)

        #expect(try repo.getBook(bookUrl) == nil)
        #expect(try repo.chapters(bookUrl: bookUrl).isEmpty, "外键级联应清除章节")
    }

    @Test func groupBitmaskQuery() throws {
        // group = 位 0 与 位 2 → 属于分组 1 和 4
        try repo.saveBook(Book(bookUrl: "u1", name: "A", group: 1 | 4))
        try repo.saveBook(Book(bookUrl: "u2", name: "B", group: 2))
        try repo.saveBook(Book(bookUrl: "u3", name: "C", group: 1))

        let inGroup1 = try app.dbQueue.read { db in
            try Book.filter(sql: "(`group` & ?) != 0", arguments: [1]).fetchAll(db)
        }
        #expect(Set(inGroup1.map(\.bookUrl)) == ["u1", "u3"])

        let inGroup4 = try app.dbQueue.read { db in
            try Book.filter(sql: "(`group` & ?) != 0", arguments: [4]).fetchAll(db)
        }
        #expect(Set(inGroup4.map(\.bookUrl)) == ["u1"])
    }

    @Test func flowBooksEmitsInitialValue() async throws {
        try repo.saveBook(Book(bookUrl: "u1", name: "书"))
        var iterator = repo.flowBooks().makeAsyncIterator()
        let first = await iterator.next()
        #expect(first?.map(\.bookUrl) == ["u1"])
    }
}
