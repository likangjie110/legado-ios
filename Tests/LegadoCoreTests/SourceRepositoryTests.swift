import Testing
import GRDB
@testable import LegadoCore

struct SourceRepositoryTests {
    let app: AppDatabase
    let repo: BookSourceRepository

    init() throws {
        app = try AppDatabase.inMemory()
        repo = BookSourceRepository(db: app.dbQueue)
    }

    @Test func bookSourceSaveAndGet() throws {
        var source = BookSource(bookSourceUrl: "https://src.example.com/catalog.json",
                                bookSourceName: "测试源")
        source.ruleSearch = #"{"bookList":"...","name":"...","author":"..."}"#
        source.enabled = true
        try repo.saveSource(source)

        let loaded = try repo.getSource("https://src.example.com/catalog.json")
        #expect(loaded?.bookSourceName == "测试源")
        #expect(loaded?.ruleSearch == #"{"bookList":"...","name":"...","author":"..."}"#)
    }

    @Test func sourcePartViewComputedColumns() throws {
        var withLogin = BookSource(bookSourceUrl: "u1", bookSourceName: "A")
        withLogin.loginUrl = "https://login"
        var noLogin = BookSource(bookSourceUrl: "u2", bookSourceName: "B")
        noLogin.loginUrl = "   "
        try repo.saveSource(withLogin)
        try repo.saveSource(noLogin)

        let parts = try app.dbQueue.read { db in
            try BookSourcePart.fetchAll(db)
        }
        let byUrl = Dictionary(uniqueKeysWithValues: parts.map { ($0.bookSourceUrl, $0) })
        #expect(byUrl["u1"]?.hasLoginUrl == true, "有 loginUrl 应为 true")
        #expect(byUrl["u2"]?.hasLoginUrl == false, "空白 loginUrl 应为 false")
    }

    @Test func bookGroupCRUD() throws {
        try repo.saveGroup(BookGroup(groupId: 1, groupName: "玄幻", order: 0))
        try repo.saveGroup(BookGroup(groupId: 2, groupName: "完本", order: 1))

        let groups = try repo.allGroups()
        #expect(groups.map(\.groupName) == ["玄幻", "完本"])
        #expect(groups.first?.bookSort == -1, "默认 bookSort 应为 -1")
    }

    @Test func deleteSource() throws {
        try repo.saveSource(BookSource(bookSourceUrl: "u1", bookSourceName: "A"))
        try repo.deleteSource("u1")
        #expect(try repo.getSource("u1") == nil)
    }
}
