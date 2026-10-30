import Testing
import GRDB
@testable import LegadoCore

struct ProgressSyncTests {
    let app: AppDatabase
    let repo: BookRepository

    init() throws {
        app = try AppDatabase.inMemory()
        repo = BookRepository(db: app.dbQueue)
    }

    // MARK: - entries

    @Test func entriesGeneratesFields() throws {
        var book = Book(bookUrl: "https://a/book", name: "测试书", author: "作者")
        book.durChapterIndex = 7
        book.durChapterTitle = "第7章"
        book.durChapterPos = 123
        book.lastCheckTime = 1000
        book.latestChapterTime = 2000
        book.durChapterTime = 1500

        let entries = ProgressSync.entries(from: [book])
        #expect(entries.count == 1)
        let e = try #require(entries.first)
        #expect(e.bookUrl == "https://a/book")
        #expect(e.name == "测试书")
        #expect(e.durChapterIndex == 7)
        #expect(e.durChapterTitle == "第7章")
        #expect(e.durChapterPos == 123)
        #expect(e.lastReadMs == 1500, "lastReadMs 应取真实阅读时间 durChapterTime")
    }

    @Test func entriesUseReadingTimeNotCheckTime() throws {
        var book = Book(bookUrl: "https://a/book", name: "书")
        book.lastCheckTime = 9_000   // 查更时间
        book.latestChapterTime = 8_000
        book.durChapterTime = 100    // 真实阅读时间

        let e = try #require(ProgressSync.entries(from: [book]).first)
        #expect(e.lastReadMs == 100, "查更时间/newest chapter 时间不得冒充阅读时间")
    }

    @Test func entriesSkipsEmptyBookUrlAndNilTitle() {
        let emptyUrl = Book(bookUrl: "", name: "空")
        var nilTitle = Book(bookUrl: "https://b/book", name: "无标题")
        nilTitle.durChapterTitle = nil
        nilTitle.lastCheckTime = 500
        nilTitle.latestChapterTime = 0
        nilTitle.durChapterTime = 500

        let entries = ProgressSync.entries(from: [emptyUrl, nilTitle])
        #expect(entries.count == 1)
        #expect(entries.first?.bookUrl == "https://b/book")
        #expect(entries.first?.durChapterTitle == "")
        #expect(entries.first?.lastReadMs == 500)
    }

    // MARK: - merge

    @Test func mergeKeepsNewerLocal() {
        let local = ProgressEntry(bookUrl: "u1", name: "L", durChapterIndex: 1, durChapterTitle: "L1", durChapterPos: 10, lastReadMs: 200)
        let remote = ProgressEntry(bookUrl: "u1", name: "R", durChapterIndex: 2, durChapterTitle: "R2", durChapterPos: 20, lastReadMs: 100)

        let merged = ProgressSync.merge(local: [local], remote: [remote])
        #expect(merged.count == 1)
        #expect(merged.first?.lastReadMs == 200)
        #expect(merged.first?.durChapterTitle == "L1")
    }

    @Test func mergeKeepsNewerRemote() {
        let local = ProgressEntry(bookUrl: "u1", name: "L", durChapterIndex: 1, durChapterTitle: "L1", durChapterPos: 10, lastReadMs: 100)
        let remote = ProgressEntry(bookUrl: "u1", name: "R", durChapterIndex: 3, durChapterTitle: "R3", durChapterPos: 30, lastReadMs: 300)

        let merged = ProgressSync.merge(local: [local], remote: [remote])
        #expect(merged.count == 1)
        #expect(merged.first?.lastReadMs == 300)
        #expect(merged.first?.durChapterTitle == "R3")
    }

    @Test func mergeRetainsSingleSideOnly() {
        let onlyLocal = ProgressEntry(bookUrl: "loc", name: "LocalOnly", durChapterIndex: 1, durChapterTitle: "t", durChapterPos: 0, lastReadMs: 50)
        let onlyRemote = ProgressEntry(bookUrl: "rem", name: "RemoteOnly", durChapterIndex: 2, durChapterTitle: "t2", durChapterPos: 5, lastReadMs: 60)

        let merged = ProgressSync.merge(local: [onlyLocal], remote: [onlyRemote])
        #expect(merged.count == 2)
        #expect(Set(merged.map(\.bookUrl)) == ["loc", "rem"])
    }

    @Test func mergeDedupesByBookUrl() throws {
        let local = ProgressEntry(bookUrl: "u1", name: "L", durChapterIndex: 1, durChapterTitle: "L1", durChapterPos: 10, lastReadMs: 100)
        let remote = ProgressEntry(bookUrl: "u1", name: "R", durChapterIndex: 3, durChapterTitle: "R3", durChapterPos: 30, lastReadMs: 300)
        let remote2 = ProgressEntry(bookUrl: "rem", name: "R2", durChapterIndex: 2, durChapterTitle: "R2", durChapterPos: 20, lastReadMs: 200)

        let merged = ProgressSync.merge(local: [local], remote: [remote, remote2])
        #expect(merged.count == 2)
        let byUrl = Dictionary(uniqueKeysWithValues: merged.map { ($0.bookUrl, $0) })
        #expect(byUrl["u1"]?.lastReadMs == 300)
        #expect(byUrl["rem"]?.lastReadMs == 200)
    }

    @Test func mergeTieKeepsLocalEntry() {
        let local = ProgressEntry(bookUrl: "u1", name: "L", durChapterIndex: 1, durChapterTitle: "L1", durChapterPos: 10, lastReadMs: 100)
        let remote = ProgressEntry(bookUrl: "u1", name: "R", durChapterIndex: 9, durChapterTitle: "R9", durChapterPos: 90, lastReadMs: 100)

        let merged = ProgressSync.merge(local: [local], remote: [remote])
        #expect(merged.first?.durChapterTitle == "L1", "时间相同时保留本地条目（稳定、不自伤）")
    }

    // MARK: - apply

    @Test func applyWritesMatchedBook() throws {
        try repo.saveBook(Book(bookUrl: "https://a/book", name: "书", durChapterTitle: "序", durChapterIndex: 0, durChapterPos: 0))
        let entry = ProgressEntry(bookUrl: "https://a/book", name: "书", durChapterIndex: 5, durChapterTitle: "第5章", durChapterPos: 99, lastReadMs: 123)

        try ProgressSync.apply([entry], into: repo)

        let loaded = try repo.getBook("https://a/book")
        #expect(loaded?.durChapterIndex == 5)
        #expect(loaded?.durChapterTitle == "第5章")
        #expect(loaded?.durChapterPos == 99)
        #expect(loaded?.durChapterTime == 123, "应用远端进度须同步真实阅读时间，否则下一次合并会反复来回")
    }

    @Test func newerRemoteProgressSticksAfterApply() throws {
        // 设备 A 本地进度较旧（durChapterTime=100）
        try repo.saveBook(Book(bookUrl: "https://a/book", name: "书",
                               durChapterTitle: "旧章", durChapterIndex: 1, durChapterPos: 1,
                               durChapterTime: 100))
        // 设备 B 远端进度较新（lastReadMs=300）
        let remote = ProgressEntry(bookUrl: "https://a/book", name: "书",
                                   durChapterIndex: 3, durChapterTitle: "新章", durChapterPos: 30,
                                   lastReadMs: 300)

        let local = ProgressSync.entries(from: try repo.allBooks())
        let merged = ProgressSync.merge(local: local, remote: [remote])
        try ProgressSync.apply(merged, into: repo)

        let afterApply = try repo.getBook("https://a/book")
        #expect(afterApply?.durChapterIndex == 3)
        #expect(afterApply?.durChapterTime == 300)
        // 再次生成条目仍是 300（下一轮同步不会回退到旧进度）
        let nextEntries = ProgressSync.entries(from: try repo.allBooks())
        #expect(nextEntries.first?.lastReadMs == 300)
    }

    @Test func olderRemoteDoesNotOverwriteNewerLocal() throws {
        try repo.saveBook(Book(bookUrl: "https://a/book", name: "书",
                               durChapterTitle: "新章", durChapterIndex: 9, durChapterPos: 90,
                               durChapterTime: 900))
        let oldRemote = ProgressEntry(bookUrl: "https://a/book", name: "书",
                                      durChapterIndex: 1, durChapterTitle: "旧章", durChapterPos: 1,
                                      lastReadMs: 100)

        let local = ProgressSync.entries(from: try repo.allBooks())
        let merged = ProgressSync.merge(local: local, remote: [oldRemote])
        try ProgressSync.apply(merged, into: repo)

        let afterApply = try repo.getBook("https://a/book")
        #expect(afterApply?.durChapterIndex == 9)
        #expect(afterApply?.durChapterTime == 900)
    }

    @Test func applySkipsMissingBook() throws {
        try repo.saveBook(Book(bookUrl: "https://a/book", name: "书"))
        let entry = ProgressEntry(bookUrl: "https://missing/book", name: "缺失", durChapterIndex: 9, durChapterTitle: "x", durChapterPos: 1, lastReadMs: 1)

        // 未命中：不抛错、不新增行
        try ProgressSync.apply([entry], into: repo)

        #expect(try repo.getBook("https://missing/book") == nil)
        #expect(try repo.allBooks().count == 1)
    }
}
